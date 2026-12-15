///|
/// A rectangular selection in a plan's output, packed in row-major order.
/// Each axis visits origin + i * step for i in [0, shape).
pub struct Window {
  priv plan : Plan
  priv start : Array[Int32]
  priv extent : Array[Int32]
  priv steps : Array[Int32]
  priv count : Int32
}

///|
/// Omit steps for unit strides. A zero extent may begin at the one-past endpoint.
pub fn Plan::window(
  self : Plan,
  origin : Array[Int32],
  shape : Array[Int32],
  steps? : Array[Int32],
) -> Window raise AxisError {
  let rank = self.output.length()
  let strides = match steps {
    Some(xs) => xs.copy()
    None => Array::make(rank, 1)
  }
  guard origin.length() == rank &&
    shape.length() == rank &&
    strides.length() == rank else {
    raise InvalidShape(
      "window origin, shape and steps must all have rank \{rank}",
    )
  }
  let mut count = 1
  for k, limit in self.output {
    let x = origin[k]
    let n = shape[k]
    let step = strides[k]
    guard n >= 0 && step != 0 else {
      raise InvalidShape(
        "window axis \{k}: invalid extent \{n} or step \{step}",
      )
    }
    guard x >= 0 && (x < limit || (x == limit && n == 0)) else {
      raise OutOfBounds(
        "window axis \{k}: origin \{x} outside dimension \{limit}",
      )
    }
    // Divide before multiplying. Never negate a potentially minimum Int32 step.
    if n > 1 {
      let smallest = -(x / (n - 1))
      let largest = (limit - 1 - x) / (n - 1)
      guard step >= smallest && step <= largest else {
        raise OutOfBounds(
          "window axis \{k}: \{n} entries from \{x} by \{step} exceed dimension \{limit}",
        )
      }
    }
    // Nonzero steps and validated endpoints imply n <= limit.
    count *= n
  }
  {
    plan: self,
    start: origin.copy(),
    extent: shape.copy(),
    steps: strides,
    count,
  }
}

///|
pub fn Window::origin(self : Window) -> Array[Int32] {
  self.start.copy()
}

///|
pub fn Window::shape(self : Window) -> Array[Int32] {
  self.extent.copy()
}

///|
pub fn Window::size(self : Window) -> Int32 {
  self.count
}

///|
/// Expand a valid local offset directly into the full output layout.
fn Window::output_offset(self : Window, index : Int32) -> Int32 {
  let mut pos = index
  let mut offset = 0
  let mut stride = 1
  for k = self.extent.length() - 1; k >= 0; k = k - 1 {
    let digit = pos % self.extent[k]
    pos /= self.extent[k]
    offset += (self.start[k] + digit * self.steps[k]) * stride
    stride *= self.plan.output[k]
  }
  offset
}

///|
/// Trace a packed window offset to an element of the original input.
pub fn Window::source_index(
  self : Window,
  index : Int32,
) -> Int32 raise AxisError {
  guard index >= 0 && index < self.count else {
    raise OutOfBounds("window offset \{index} outside [0, \{self.count})")
  }
  self.plan.source(self.output_offset(index))
}

///|
/// Return None for a valid source element outside this window, including stride gaps.
pub fn Window::offset_of(
  self : Window,
  source : Int32,
) -> Int32? raise AxisError {
  let point = unflatten(self.plan.output, self.plan.forward_index(source))
  let mut offset = 0
  for k, x in point {
    let delta = x - self.start[k]
    let step = self.steps[k]
    guard delta % step == 0 else { return None }
    let digit = delta / step
    guard digit >= 0 && digit < self.extent[k] else { return None }
    offset = offset * self.extent[k] + digit
  }
  Some(offset)
}
