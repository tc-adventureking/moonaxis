///|
fn Plan::check_length(self : Plan, length : Int32) -> Unit raise AxisError {
  guard length == self.count else {
    raise InvalidShape("expected \{self.count} elements, got \{length}")
  }
}

///|
/// Build a new array, preserving element identity and leaving the input untouched.
pub fn[T] Plan::apply(self : Plan, data : Array[T]) -> Array[T] raise AxisError {
  self.apply_range(data, 0, self.count)
}

///|
/// Materialize only the half-open output range [start, stop) from a full input.
/// Empty ranges, including [size, size), are valid.
pub fn[T] Plan::apply_range(
  self : Plan,
  data : Array[T],
  start : Int32,
  stop : Int32,
) -> Array[T] raise AxisError {
  self.check_length(data.length())
  guard 0 <= start && start <= stop && stop <= self.count else {
    raise OutOfBounds(
      "output range [\{start}, \{stop}) outside [0, \{self.count})",
    )
  }
  let block = self.block_size()
  if block == 1 {
    return Array::makei(stop - start, j => data[self.source(start + j)])
  }
  let out : Array[T] = Array(capacity=stop - start)
  let mut pos = start
  while pos < stop {
    let n = (stop - pos).min(block - pos % block)
    let from = self.source(pos)
    out.append(data[from:from + n])
    pos += n
  }
  out
}

///|
/// A common divisor of all unchanged suffixes is a safe copy granularity:
/// each aligned block stays contiguous through every stage, in either direction.
fn Plan::block_size(self : Plan) -> Int32 {
  let mut block = self.count
  for ds in self.stages {
    guard !ds.is_empty() else { return 1 }
    let tail = ds[ds.length() - 1]
    guard tail.src == 1 && tail.dst == 1 else { return 1 }
    let mut n = tail.radix
    while n > 0 {
      let r = block % n
      block = n
      n = r
    }
  }
  block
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
