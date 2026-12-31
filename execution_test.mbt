///|
test "generic rearrangement preserves input and every half-open slice" {
  let p = @moonaxis.compile("(t c) -> c t", [4], sizes={ "c": 2 })
  let samples = ["L0", "R0", "L1", "R1"]
  let channels = ["L0", "L1", "R0", "R1"]
  assert_eq(p.apply(samples), channels)
  assert_eq(p.inverse().apply(channels), samples)
  for start in 0..<=4 {
    for stop in start..<=4 {
      assert_eq(
        p.apply_range(samples, start, stop),
        channels[start:stop].to_owned(),
      )
    }
  }
  for (start, stop) in [(-1, 0), (1, 0), (0, 5)] {
    assert_true(
      error_of(() => p.apply_range(samples, start, stop))
      is Some(@moonaxis.OutOfBounds(_)),
    )
  }
  assert_eq(
    @moonaxis.rearrange([b'a', b'b', b'c', b'd'], "x y -> y x", [2, 2]),
    [b'a', b'c', b'b', b'd'],
  )
}

///|
test "composed plans copy partial blocks and preserve element identity" {
  let a = @moonaxis.compile("a b z -> (b a z)", [2, 2, 6])
  let b = @moonaxis.compile("(x y z) -> y x z", [24], sizes={ "x": 2, "y": 3 })
  let p = a.then(b)
  let data = Array::makei(24, i => [i])
  let expected = b.apply(a.apply(data))
  for start in 0..<=24 {
    for stop in start..<=24 {
      assert_eq(
        p.apply_range(data, start, stop),
        expected[start:stop].to_owned(),
      )
    }
  }
  let result = data.copy()
  p.apply_into(result, result)
  for i, item in result {
    assert_true(physical_equal(item, expected[i]))
    assert_eq(p.forward_index(item[0]), i)
    assert_eq(p.backward_index(i), item[0])
  }
  p.inverse().apply_in_place(result)
  for i, item in result {
    assert_true(physical_equal(item, data[i]))
  }
}

///|
test "cycle rotation across bitmap boundaries agrees with a direct transpose" {
  for rows in [1, 2, 3, 31, 32, 33, 65] {
    for cols in [1, 2, 5] {
      for width in [1, 7] {
        let p = @moonaxis.compile("x y c -> y x c", [rows, cols, width])
        let src = Array::makei(p.size(), i => i)
        let expected = Array::makei(p.size(), i => {
          (i / width % rows * cols + i / width / rows) * width + i % width
        })
        let target = Array::make(p.size(), -1)
        p.apply_into(src, target)
        assert_eq(target, expected)
        let copy = src.copy()
        p.apply_in_place(copy)
        assert_eq(copy, expected)
        p.inverse().apply_into(copy, copy)
        assert_eq(copy, src)
      }
    }
  }
}

///|
test "validate source and destination before moving any elements" {
  let p = @moonaxis.compile("x y -> y x", [2, 2])
  let short = [3, 2, 1]
  let full = [0, 1, 2, 3]
  for (src, dst) in [(short, full), (full, short), (short, short)] {
    assert_true(
      error_of(() => p.apply_into(src, dst)) is Some(@moonaxis.InvalidShape(_)),
    )
  }
  assert_eq(short, [3, 2, 1])
  assert_eq(full, [0, 1, 2, 3])
}

///|
test "split attention heads, transform values and merge into the original layout" {
  let p = @moonaxis.compile("b t (h d) -> b h t d", [2, 3, 8], sizes={ "h": 2 })
  let data = Array::makei(p.size(), i => i)
  p.apply_in_place(data)
  for i, x in data {
    let batch = i / 24
    let head = i / 12 % 2
    let token = i / 4 % 3
    assert_eq(x, batch * 24 + token * 8 + head * 4 + i % 4)
    data[i] = x + head
  }
  p.inverse().apply_in_place(data)
  for i, x in data {
    assert_eq(x, i + i / 4 % 2)
  }
}

///|
test "all six axis orders agree with a direct three-dimensional scatter" {
  // Construct the expected array from input coordinates only. This also
  // exercises layouts where one or more axes collapse to length one.
  let orders = [
    ("a b c", 0, 1, 2),
    ("a c b", 0, 2, 1),
    ("b a c", 1, 0, 2),
    ("b c a", 1, 2, 0),
    ("c a b", 2, 0, 1),
    ("c b a", 2, 1, 0),
  ]
  for (rhs, x, y, z) in orders {
    let rule = @moonaxis.parse("a b c -> " + rhs)
    for a in 1..<=3 {
      for b in 1..<=3 {
        for c in 1..<=4 {
          let shape = [a, b, c]
          let p = rule.bind(shape)
          let input = Array::makei(a * b * c, i => i)
          let expected = Array::make(input.length(), -1)
          for i in input {
            let xyz = [i / (b * c), i / c % b, i % c]
            let j = (xyz[x] * shape[y] + xyz[y]) * shape[z] + xyz[z]
            expected[j] = i
            assert_eq(p.forward_index(i), j)
            assert_eq(p.backward_index(j), i)
          }
          assert_eq(p.apply(input), expected)
          p.apply_in_place(input)
          assert_eq(input, expected)
        }
      }
    }
  }
}
