///|
/// Reuse an existing full-length output array. If the two arrays are
/// identical, follow permutation cycles without overwriting unread input.
pub fn[T] Plan::apply_into(
  self : Plan,
  data : Array[T],
  target : Array[T],
) -> Unit raise AxisError {
  if physical_equal(data, target) {
    return self.apply_in_place(data)
  }
  self.check_length(data.length())
  self.check_length(target.length())
  let block = self.block_size()
  if block == 1 {
    for i in 0..<self.count {
      target[i] = data[self.source(i)]
    }
    return
  }
  for i = 0; i < self.count; i = i + block {
    let start = self.source(i)
    data[start:start + block].blit_to(target, dst_offset=i)
  }
}

///|
/// Permute an array in place. Each block is an aligned contiguous run
/// preserved by all stages. The bitmap uses one bit per block, rounded
/// up to a whole word. No second element buffer is needed.
pub fn[T] Plan::apply_in_place(
  self : Plan,
  data : Array[T],
) -> Unit raise AxisError {
  self.check_length(data.length())
  let block = self.block_size()
  let blocks = self.count / block
  if blocks == 1 {
    return
  }
  let visited = FixedArray::make(1 + (blocks - 1) / 32, 0U)
  for first in 0..<blocks {
    if (visited[first / 32] & (1U << (first % 32))) != 0U {
      continue
    }
    // Pull from the next block in the cycle. Each swap puts the current
    // block in its final position and carries the original first block
    // forward. At the last block that carried value is already correct.
    let mut current = first
    while true {
      let word = current / 32
      visited[word] = visited[word] | (1U << (current % 32))
      let dst = current * block
      let src = self.source(dst)
      if src == first * block {
        break
      }
      for k in 0..<block {
        data.swap(dst + k, src + k)
      }
      current = src / block
    }
  }
}
