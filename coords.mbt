///|
fn flatten(shape : Array[Int32], point : Array[Int32]) -> Int32 raise AxisError {
  guard point.length() == shape.length() else {
    raise InvalidShape(
      "expected \{shape.length()} coordinates, got \{point.length()}",
    )
  }
  let mut offset = 0
  for k, n in shape {
    let x = point[k]
    guard x >= 0 && x < n else {
      raise OutOfBounds("coordinate \{k}: \{x} outside [0, \{n})")
    }
    offset = offset * n + x
  }
  offset
}

///|
fn unflatten(shape : Array[Int32], offset : Int32) -> Array[Int32] {
  let mut rest = offset
  let point = Array::make(shape.length(), 0)
  for k = shape.length() - 1; k >= 0; k = k - 1 {
    point[k] = rest % shape[k]
    rest = rest / shape[k]
  }
  point
}

///|
/// Locate one input coordinate in the output shape.
pub fn Plan::forward_coords(
  self : Plan,
  point : Array[Int32],
) -> Array[Int32] raise AxisError {
  unflatten(self.output, self.forward_index(flatten(self.input, point)))
}

///|
/// Locate one output coordinate in the original input.
pub fn Plan::backward_coords(
  self : Plan,
  point : Array[Int32],
) -> Array[Int32] raise AxisError {
  unflatten(self.input, self.source(flatten(self.output, point)))
}
