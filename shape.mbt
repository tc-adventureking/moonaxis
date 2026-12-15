///|
fn product(a : Int32, b : Int32, axis : String) -> Int32 raise AxisError {
  guard b > 0 && a <= 2147483647 / b else {
    raise InvalidShape("invalid or overflowing dimension at \{axis}")
  }
  a * b
}

///|
/// Solve each input group independently. A name occurs exactly once,
/// so a size from one group cannot constrain an unrelated group.
fn Pattern::solve(
  self : Pattern,
  shape : Array[Int32],
  sizes : Map[String, Int32],
) -> (Map[String, Int32], Array[Int32], Int32) raise AxisError {
  guard shape.length() == self.input_rank() else {
    raise InvalidShape(
      "expected \{self.input_rank()} dimensions, got \{shape.length()}",
    )
  }
  let lengths : Map[String, Int32] = Map([])
  let mut count = 1
  for i, group in self.left {
    let dim = shape[i]
    count = product(count, dim, group[0])
    let mut known = 1
    let mut missing = None
    for name in group {
      match sizes.get(name) {
        Some(n) => {
          known = product(known, n, name)
          lengths[name] = n
        }
        None => {
          if missing is Some(first) {
            raise InvalidShape(
              "input \{i}: both \{first} and \{name} are unknown",
            )
          }
          missing = Some(name)
        }
      }
    }
    match missing {
      Some(name) => {
        guard dim % known == 0 else {
          raise InvalidShape(
            "input \{i}: \{dim} is not divisible by \{known} for \{name}",
          )
        }
        lengths[name] = dim / known
      }
      None =>
        if dim != known {
          raise InvalidShape("input \{i}: expected \{known}, got \{dim}")
        }
    }
  }
  for name, _ in sizes {
    if !lengths.contains(name) {
      raise InvalidAxis("unused size: " + name)
    }
  }
  // A subset product cannot exceed the checked positive total.
  let output = self.right.map(group => {
    group.fold(init=1, (n, name) => n * lengths[name])
  })
  (lengths, output, count)
}

///|
/// Infer the output shape without building an index plan.
pub fn Pattern::infer_shape(
  self : Pattern,
  shape : Array[Int32],
  sizes~ : Map[String, Int32] = Map([]),
) -> Array[Int32] raise AxisError {
  let (_, out, _) = self.solve(shape, sizes)
  out
}
