///|
fn Plan::check_length(self : Plan, length : Int32) -> Unit raise AxisError {
  guard length == self.count else {
    raise InvalidShape("expected \{self.count} elements, got \{length}")
  }
}

///|
/// Build a new array, preserving element identity and leaving the input untouched.
pub fn[T] Plan::apply(self : Plan, data : Array[T]) -> Array[T] raise AxisError {
  self.check_length(data.length())
  Array::makei(self.count, j => data[self.source(j)])
}

///|
/// One-shot convenience for callers that don't need to reuse the plan.
pub fn[T] rearrange(
  data : Array[T],
  pattern : String,
  shape : Array[Int32],
  sizes~ : Map[String, Int32] = Map([]),
) -> Array[T] raise AxisError {
  compile(pattern, shape, sizes~).apply(data)
}
