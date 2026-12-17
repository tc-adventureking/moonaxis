///|
fn main raise {
  // Reuse the same feature layout for Q, K and V projections.
  let heads = @moonaxis.compile("b t (h d) -> b h t d", [2, 128, 512], sizes={
    "h": 8,
  })
  let features = Array::makei(heads.size(), i => i.to_double())
  heads.apply_in_place(features)
  println("Attention heads " + @debug.to_string(heads.output_shape()))
  heads.inverse().apply_in_place(features)
  println("Merged feature at [0,1,67] = " + features[512 + 67].to_string())

  // Locate one channel inside a 16x16 RGB patch without reading pixels.
  let patches = @moonaxis.compile(
    "(h p) (w q) c -> (h w) (p q c)",
    [224, 224, 3],
    sizes={ "p": 16, "q": 16 },
  )
  println("RGB patches " + @debug.to_string(patches.output_shape()))
  println(
    "Patch 15, offset 51 comes from " +
    @debug.to_string(patches.backward_coords([15, 51])),
  )
  // A storage adapter can read just these runs from an image file.
  let patch = patches.tiles([1, 768]).tile(15)
  let mut reads = 0
  let pixels = patch.read((start, count) => {
    reads += 1
    Array::makei(count, i => start + i)
  })
  println("Fetched \{pixels.length()} elements in \{reads} reads")

  // Read just the left channel. Put the channels back in interleaved order.
  let stereo = @moonaxis.compile("(t c) -> c t", [4], sizes={ "c": 2 })
  let samples = ["L0", "R0", "L1", "R1"]
  println("Left channel " + stereo.apply_range(samples, 0, 2).join(" "))
  let planar = stereo.apply(samples)
  println("Planar " + planar.join(" "))
  println("Interleaved " + stereo.inverse().apply(planar).join(" "))
  // Read backwards and write forwards so only the left channel reverses.
  let audio = [10, 20, 30, 40]
  let reversed = stereo.window([0, 1], [1, 2], steps=[1, -1]).apply(audio)
  stereo.window([0, 0], [1, 2]).write_back(audio, reversed)
  println("Reversed left channel " + @debug.to_string(audio))
}
