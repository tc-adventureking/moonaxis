///|
test "reverse only the left channel using opposite read and write directions" {
  let plan = @moonaxis.compile("(t c) -> c t", [4], sizes={ "c": 2 })
  let data = [10, 20, 30, 40]
  let reversed = plan.window([0, 1], [1, 2], steps=[1, -1]).apply(data)
  assert_eq(reversed, [30, 10])
  plan.window([0, 0], [1, 2]).write_back(data, reversed)
  assert_eq(data, [30, 20, 10, 40])
}

///|
test "negative and decimated window maps in both directions" {
  let p = @moonaxis.compile("x y c -> y x c", [4, 5, 3])
  let start = [4, 1, 2]
  let shape = [3, 2, 2]
  let steps = [-2, 2, -1]
  let w = p.window(start, shape, steps~)
  start[0] = 1
  shape[1] = 1
  steps[0] = 0
  w.shape()[0] = 0
  w.origin()[0] = 0
  assert_eq(w.origin(), [4, 1, 2])
  assert_eq(w.shape(), [3, 2, 2])
  assert_eq(w.size(), 12)
  for s in 0..<60 {
    let x = s / 15
    let y = s / 3 % 5
    let c = s % 3
    let expected = if y % 2 == 0 && x % 2 == 1 && c > 0 {
      Some(((4 - y) / 2 * 2 + x / 2) * 2 + 2 - c)
    } else {
      None
    }
    assert_eq(w.offset_of(s), expected)
    if expected is Some(j) {
      assert_eq(w.source_index(j), s)
    }
  }
  for s in [-1, 60] {
    assert_true(
      error_of(() => w.offset_of(s)) is Some(@moonaxis.OutOfBounds(_)),
    )
  }
  for j in [-1, 12] {
    assert_true(
      error_of(() => w.source_index(j)) is Some(@moonaxis.OutOfBounds(_)),
    )
  }
}

///|
test "empty dimensions and invalid windows" {
  let p = @moonaxis.compile("x y -> x y", [5, 4])
  let w = p.window([5, 1], [0, 2])
  assert_eq(w.size(), 0)
  assert_eq(w.offset_of(19), None)
  assert_true(
    error_of(() => w.source_index(0)) is Some(@moonaxis.OutOfBounds(_)),
  )
  for
    (start, shape, steps) in [
      ([0], [1, 1], [1, 1]),
      ([0, 0], [1], [1, 1]),
      ([0, 0], [1, 1], [1]),
      ([0, 0], [1, 1], [1, 0]),
      ([0, 0], [-1, 1], [1, 1]),
    ] {
    assert_true(
      error_of(() => p.window(start, shape, steps~))
      is Some(@moonaxis.InvalidShape(_)),
    )
  }
  for
    (start, shape, steps) in [
      ([5, 0], [1, 1], [-1, 1]),
      ([-1, 0], [0, 0], [1, 1]),
      ([0, 0], [0, 6], [1, 1]),
      ([3, 1], [3, 1], [1, 1]),
      ([0, 1], [1, 3], [1, -1]),
    ] {
    assert_true(
      error_of(() => p.window(start, shape, steps~))
      is Some(@moonaxis.OutOfBounds(_)),
    )
  }
}

///|
test "minimum signed steps and large shape without storage" {
  let p = @moonaxis.compile("a -> a", [2147483647])
  let w = p.window([2147483646], [2], steps=[-2147483646])
  assert_eq(w.source_index(1), 0)
  assert_eq(w.offset_of(0), Some(1))
  assert_eq(w.offset_of(1), None)
  let single = p.window([2147483646], [1], steps=[-2147483648])
  assert_eq(single.offset_of(0), None)
  assert_eq(single.offset_of(2147483646), Some(0))
  assert_eq(single.source_index(0), 2147483646)
  let full = p.window([0], [2147483647])
  assert_eq(full.source_index(2147483646), 2147483646)
  for step in [-2147483648, 2147483647, 2] {
    assert_true(
      error_of(() => p.window([1], [2147483647], steps=[step]))
      is Some(@moonaxis.OutOfBounds(_)),
    )
  }
}

///|
test "one RGB patch requests exactly sixteen 48-element rows" {
  let p = @moonaxis.compile("(h p) (w q) c -> (h w) (p q c)", [224, 224, 3], sizes={
    "p": 16,
    "q": 16,
  })
  let w = p.tiles([1, 768]).tile(15)
  let mut calls = 0
  let patch = w.read((at, n) => {
    assert_eq(at, (16 + calls) * 672 + 48)
    assert_eq(n, 48)
    calls += 1
    Array::makei(n, i => i + at)
  })
  assert_eq(calls, 16)
  assert_eq(patch.length(), 768)
  assert_eq(patch[51], (17 * 224 + 17) * 3)
  let src = Array::makei(p.size(), i => i)
  assert_eq(patch, w.apply(src))
  w.write_back(src, Array::make(768, -1))
  for i, v in src {
    let expected = if i / 672 >= 16 &&
      i / 672 < 32 &&
      i % 672 >= 48 &&
      i % 672 < 96 {
      -1
    } else {
      i
    }
    assert_eq(v, expected)
  }
}

///|
test "lazy size limits near Int32 maximum" {
  let p = @moonaxis.compile("x -> x", [2147483647])
  let w = p.window([0], [2147483647])
  let spans = w.spans(max_length=2147483646)
  let xs = spans.map(s => (s.source, s.offset, s.length)).to_array()
  assert_eq(xs, [(0, 0, 2147483646), (2147483646, 2147483646, 1)])
  let first = w.spans().next().unwrap()
  assert_eq(first.length, 65536)
  let last = p
    .window([2147483645], [2])
    .read((s, n) => Array::makei(n, i => s + i))
  assert_eq(last, [2147483645, 2147483646])
  for limit in [0, -1] {
    assert_true(
      error_of(() => w.spans(max_length=limit))
      is Some(@moonaxis.InvalidShape(_)),
    )
  }
}

///|
test "write back snapshots aliases and validates first" {
  let p = @moonaxis.compile("a b -> b a", [2, 3])
  let w = p.window([0, 0], [3, 2])
  let data = ["a", "b", "c", "d", "e", "f"]
  let exp = ["a", "c", "e", "b", "d", "f"]
  w.write_back(data, data)
  assert_eq(data, exp)
  assert_true(
    error_of(() => w.write_back(data, ["a"])) is Some(@moonaxis.InvalidShape(_)),
  )
  assert_true(
    error_of(() => w.write_back(["b"], data)) is Some(@moonaxis.InvalidShape(_)),
  )
  assert_eq(data, exp)
  assert_true(error_of(() => w.apply(["a"])) is Some(@moonaxis.InvalidShape(_)))
}

///|
test "empty reads, invalid replies and reader errors" {
  let p = @moonaxis.compile("a -> a", [20])
  let empty = p.window([20], [0])
  let mut calls = 0
  assert_eq(
    empty.read((_, _) => {
      calls += 1
      [2]
    }),
    [],
  )
  assert_eq(calls, 0)
  let values = Array::make(20, 7)
  empty.write_back(values, [])
  assert_eq(values, Array::make(20, 7))
  let w = p.window([3], [7])
  for got in [1, 4] {
    assert_true(
      try {
        ignore(
          w.read(
            (_, _) => {
              calls += 1
              Array::make(got, 0)
            },
            max_length=3,
          ),
        )
        false
      } catch {
        @moonaxis.InvalidShape(_) => true
        _ => false
      },
    )
  }
  assert_eq(calls, 2)
  assert_true(
    try {
      let _ : Array[Int32] = w.read((_, _) => {
        calls += 1
        raise @moonaxis.InvalidAxis("upstream")
      })
      false
    } catch {
      @moonaxis.InvalidAxis(msg) => msg == "upstream"
      _ => false
    },
  )
  assert_eq(calls, 3)
}

///|
test "nondivisible tiles clip and cover each source exactly once" {
  let p = @moonaxis.compile("y x c -> x y c", [5, 7, 3])
  let sizes = [4, 3, 2]
  let grid = p.tiles(sizes)
  sizes[0] = 0
  grid.shape()[0] = 0
  assert_eq(grid.shape(), [2, 2, 2])
  assert_eq(grid.size(), 8)
  assert_eq(grid.tile(7).origin(), [4, 3, 2])
  assert_eq(grid.tile(7).shape(), [3, 2, 1])
  let data = Array::makei(p.size(), i => i)
  let seen = Array::make(p.size(), 0)
  let mut id = 0
  for w in grid.iter() {
    assert_eq(w.shape(), grid.tile(id).shape())
    assert_eq(w.origin(), grid.tile(id).origin())
    for i, s in w.apply(data) {
      let x = s / 3 % 7
      let y = s / 21
      let c = s % 3
      assert_eq(id, (x / 4 * 2 + y / 3) * 2 + c / 2)
      let tile_height = if y < 3 { 3 } else { 2 }
      let tile_depth = if c < 2 { 2 } else { 1 }
      assert_eq(i, (x % 4 * tile_height + y % 3) * tile_depth + c % 2)
      assert_eq(grid.locate(s), (id, i))
      assert_eq(w.source_index(i), s)
      seen[s] += 1
    }
    id += 1
  }
  assert_eq(id, 8)
  assert_eq(seen, Array::make(p.size(), 1))
}

///|
test "extreme grid count supports lazy access and clipping" {
  let p = @moonaxis.compile("t -> t", [2147483647])
  let g = p.tiles([1])
  assert_eq(g.size(), 2147483647)
  assert_eq(g.tile(2147483646).origin(), [2147483646])
  assert_eq(g.iter().next().unwrap().origin(), [0])
  assert_eq(g.locate(2147483646), (2147483646, 0))
  let big = p.tiles([2147483646])
  assert_eq(big.size(), 2)
  assert_eq(big.tile(1).shape(), [1])
  assert_eq(big.locate(2147483646), (1, 0))
  let full = @moonaxis.compile("a b -> b a", [1, 3]).tiles([
    2147483647, 2147483647,
  ])
  assert_eq(full.shape(), [1, 1])
  assert_eq(full.tile(0).shape(), [3, 1])
}

///|
test "tile bounds and malformed widths" {
  let p = @moonaxis.compile("x y -> y x", [2, 3])
  for shape in [[], [1], [2, 3, 4], [0, 1], [3, -2]] {
    assert_true(
      error_of(() => p.tiles(shape)) is Some(@moonaxis.InvalidShape(_)),
    )
  }
  let g = p.tiles([2, 2])
  for i in [-1, 2] {
    assert_true(error_of(() => g.tile(i)) is Some(@moonaxis.OutOfBounds(_)))
  }
  for i in [-1, 6] {
    assert_true(error_of(() => g.locate(i)) is Some(@moonaxis.OutOfBounds(_)))
  }
}

///|
test "read limits split a contiguous row and adjacent rows may coalesce" {
  // The singleton axis never moves, even with a negative step.
  let singleton = @moonaxis.compile("x y -> x y", [4, 1])
  let column = singleton.window([0, 0], [4, 1], steps=[1, -1])
  assert_eq(column.spans().map(s => (s.source, s.length)).to_array(), [(0, 4)])
  let plan = @moonaxis.compile("x y -> x y", [3, 5])
  let full = plan.window([0, 0], [3, 5])
  let spans = full
    .spans(max_length=6)
    .map(s => (s.source, s.offset, s.length))
    .to_array()
  assert_eq(spans, [(0, 0, 6), (6, 6, 6), (12, 12, 3)])
  let cropped = plan.window([0, 1], [3, 3])
  let parts = cropped
    .spans()
    .map(s => (s.source, s.offset, s.length))
    .to_array()
  assert_eq(parts, [(1, 0, 3), (6, 3, 3), (11, 6, 3)])
}

///|
test "strided reads and edits cross a regrouped plan boundary" {
  // Transpose [4, 6], then split the six rows into two groups of three.
  // The final layout is [3, 4, 2]. Read rows 2 and 0, columns 1 and 3.
  let first = @moonaxis.compile("x y -> y x", [4, 6])
  let second = @moonaxis.compile("(g r) x -> r x g", [6, 4], sizes={ "g": 2 })
  let p = first.then(second)
  let w = p.window([2, 1, 0], [2, 2, 2], steps=[-2, 2, 1])
  let expected : Array[Int32] = []
  for r in [2, 0] {
    for x in [1, 3] {
      for g in [0, 1] {
        expected.push(x * 6 + g * 3 + r)
      }
    }
  }
  let input = Array::makei(24, i => i)
  for limit in [1, 3, 8] {
    let values = w.read(
      (start, n) => input[start:start + n].to_owned(),
      max_length=limit,
    )
    assert_eq(values, expected)
  }
  let edited = input.copy()
  w.write_back(edited, expected.map(i => i + 100))
  for i, value in edited {
    let selected = i / 6 % 2 == 1 && i % 3 != 1
    assert_eq(value, if selected { i + 100 } else { i })
  }
}
