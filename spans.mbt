///|
/// Copy length elements from input[source..] into the packed window at offset.
/// Both offsets and length are measured in elements.
pub struct ReadSpan {
  source : Int32
  offset : Int32
  length : Int32
}

///|
/// Consecutive local positions inside an aligned row map to consecutive
/// full output positions. A cropped axis can end the row but cannot extend it.
fn Window::row_length(self : Window) -> Int32 {
  let mut width = 1
  for k = self.extent.length() - 1; k >= 0; k = k - 1 {
    if self.plan.output[k] == 1 {
      continue
    }
    if self.steps[k] != 1 {
      break
    }
    width *= self.extent[k]
    if self.extent[k] < self.plan.output[k] {
      break
    }
  }
  width
}

///|
/// Lazily emit contiguous input reads in window order. Split long reads
/// at max_length, even if an entire row could be fetched as one request.
pub fn Window::spans(
  self : Window,
  max_length~ : Int32 = 65536,
) -> Iter[ReadSpan] raise AxisError {
  guard max_length > 0 else {
    raise InvalidShape("read limit must be positive, got \{max_length}")
  }
  let row = self.row_length()
  let block = self.plan.block_size()
  let mut pos = 0
  Iter(fn() {
    guard pos < self.count else { return None }
    let offset = pos
    let limit = pos + max_length.min(self.count - pos)
    let mut output = self.output_offset(pos)
    let source = self.plan.source(output)
    while pos < limit {
      // Neither the rectangular selection nor the plan can introduce a
      // discontinuity before the next row or aligned copy boundary.
      let width = (row - pos % row).min(block - output % block)
      pos += width.min(limit - pos)
      if pos == limit {
        break
      }
      output = self.output_offset(pos)
      if self.plan.source(output) != source + (pos - offset) {
        break
      }
    }
    Some({ source, offset, length: pos - offset, })
  })
}

///|
/// Fetch just the selected elements. Propagate reader errors unchanged and
/// reject short or oversized replies before consuming another span.
pub fn[T] Window::read(
  self : Window,
  fetch : (Int32, Int32) -> Array[T] raise,
  max_length~ : Int32 = 65536,
) -> Array[T] raise {
  let out : Array[T] = []
  for span in self.spans(max_length~) {
    let part = fetch(span.source, span.length)
    guard part.length() == span.length else {
      raise InvalidShape(
        "read at \{span.source}: expected \{span.length} elements, got \{part.length()}",
      )
    }
    out.append(part)
  }
  out
}

///|
/// Gather a packed window from an in-memory input without a full output.
pub fn[T] Window::apply(
  self : Window,
  data : Array[T],
) -> Array[T] raise AxisError {
  self.plan.check_length(data.length())
  let out : Array[T] = Array(capacity=self.count)
  for span in self.spans() {
    out.append(data[span.source:span.source + span.length])
  }
  out
}

///|
/// Update only selected source positions. Validate both lengths before
/// writing. Aliased values are read as a snapshot of the original array.
pub fn[T] Window::write_back(
  self : Window,
  data : Array[T],
  values : Array[T],
) -> Unit raise AxisError {
  self.plan.check_length(data.length())
  guard values.length() == self.count else {
    raise InvalidShape(
      "window needs \{self.count} elements, got \{values.length()}",
    )
  }
  if self.count == 0 {
    return
  }
  let packed = if physical_equal(data, values) { values.copy() } else { values }
  for span in self.spans() {
    packed[span.offset:span.offset + span.length].blit_to(
      data,
      dst_offset=span.source,
    )
  }
}
