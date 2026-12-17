///|
test "parse once and infer grouped dimensions for different batches" {
  let pattern = @moonaxis.parse(" b  t (Heads_2 d) -> b Heads_2 t d ")
  assert_eq(pattern.input_rank(), 3)
  assert_eq(pattern.output_rank(), 4)
  assert_eq(pattern.infer_shape([2, 128, 512], sizes={ "Heads_2": 8 }), [
    2, 8, 128, 64,
  ])
  let shape = [1, 3, 12]
  let sizes = { "Heads_2": 3, "d": 4 }
  let plan = pattern.bind(shape, sizes~)
  shape[0] = 99
  sizes["d"] = 1
  plan.output_shape()[0] = 0
  assert_eq(plan.input_shape(), [1, 3, 12])
  assert_eq(plan.output_shape(), [1, 3, 3, 4])
  assert_eq(plan.size(), 36)
}

///|
test "syntax errors include offsets and axis names must form a bijection" {
  for
    (rule, offset) in [
      ("x ->", 4),
      ("x->x->x", 0),
      ("(x -> x", 3),
      ("() -> x", 1),
      ("x(y) -> x y", 1),
      ("( (x) ) -> x", 2),
      ("x -> 1", 5),
    ] {
    let pos = try {
      ignore(@moonaxis.parse(rule))
      -1
    } catch {
      @moonaxis.Syntax(at, _) => at
      _ => -2
    }
    assert_eq(pos, offset)
  }
  for rule in ["a a -> a", "a -> a a", "a -> b", "a b -> b"] {
    assert_true(
      try {
        ignore(@moonaxis.parse(rule))
        false
      } catch {
        @moonaxis.InvalidAxis(_) => true
        _ => false
      },
    )
  }
}

///|
test "reject ambiguous, inconsistent, unused and overflowing sizes" {
  let pair = @moonaxis.parse("(a b) -> b a")
  let bad : Array[(Array[Int32], Map[String, Int32])] = [
    ([6], Map([])),
    ([3], { "a": 2 }),
    ([1], { "a": 0 }),
    ([1], { "a": 1, "b": 2 }),
    ([1], { "a": 50000, "b": 50000 }),
    ([0], { "a": 1 }),
    ([-1], { "a": 1 }),
    ([1, 2], { "a": 1 }),
  ]
  for (shape, sizes) in bad {
    assert_true(
      try {
        ignore(pair.bind(shape, sizes~))
        false
      } catch {
        @moonaxis.InvalidShape(_) => true
        _ => false
      },
    )
  }
  assert_true(
    try {
      ignore(pair.bind([6], sizes={ "a": 2, "extra": 1 }))
      false
    } catch {
      @moonaxis.InvalidAxis(_) => true
      _ => false
    },
  )
  assert_true(
    try {
      ignore(@moonaxis.compile("a b -> b a", [65536, 65536]))
      false
    } catch {
      @moonaxis.InvalidShape(_) => true
      _ => false
    },
  )
}

///|
test "trace a billion-element axis cycle without allocating data" {
  let plan = @moonaxis.compile("a b c -> b c a", [1000, 1000, 1000])
  for i in [0, 1, 999, 1000, 123456789, 999999999] {
    let expected = i % 1000000 * 1000 + i / 1000000
    assert_eq(plan.forward_index(i), expected)
    assert_eq(plan.backward_index(expected), i)
  }
  for i in [-1, 1000000000] {
    assert_true(
      try {
        ignore(plan.backward_index(i))
        false
      } catch {
        @moonaxis.OutOfBounds(_) => true
        _ => false
      },
    )
  }
}

///|
test "equal shapes can encode different RGB layouts" {
  let sizes = { "p": 2, "q": 3 }
  let rgb = @moonaxis.compile(
    "(h p) (w q) c -> (h w) (p q c)",
    [4, 6, 3],
    sizes~,
  )
  let planar = @moonaxis.compile(
    "(h p) (w q) c -> (h w) (c p q)",
    [4, 6, 3],
    sizes~,
  )
  assert_eq(rgb.output_shape(), planar.output_shape())
  assert_eq(rgb.backward_coords([0, 1]), [0, 0, 1])
  assert_eq(planar.backward_coords([0, 1]), [0, 1, 0])
  for y in 0..<4 {
    for x in 0..<6 {
      for c in 0..<3 {
        let dst = [y / 2 * 2 + x / 3, (y % 2 * 3 + x % 3) * 3 + c]
        assert_eq(rgb.forward_coords([y, x, c]), dst)
        assert_eq(rgb.backward_coords(dst), [y, x, c])
      }
    }
  }
  assert_true(
    try {
      ignore(rgb.backward_coords([0]))
      false
    } catch {
      @moonaxis.InvalidShape(_) => true
      _ => false
    },
  )
  for point in [[0, 18], [-1, 0], [4, 0]] {
    assert_true(
      try {
        ignore(rgb.backward_coords(point))
        false
      } catch {
        @moonaxis.OutOfBounds(_) => true
        _ => false
      },
    )
  }
}

///|
test "composition requires matching ranks and dimensions" {
  let first = @moonaxis.compile("x y -> y x", [2, 3])
  let flat = @moonaxis.compile("x -> x", [6])
  for next in [first, flat] {
    assert_true(
      try {
        ignore(first.then(next))
        false
      } catch {
        @moonaxis.InvalidShape(_) => true
        _ => false
      },
    )
  }
}
