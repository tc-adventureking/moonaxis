///|
fn main raise {
  // Reuse the same feature layout for Q, K and V projections.
  let heads = @moonaxis.compile("b t (h d) -> b h t d", [2, 128, 512], sizes={
    "h": 8,
  })
  let features = Array::makei(heads.size(), i => i.to_double())
  let separated = heads.apply(features)
  let merged = heads.inverse().apply(separated)
  println("Attention heads " + @debug.to_string(heads.output_shape()))
  println("Merged feature at [0,1,67] = " + merged[512 + 67].to_string())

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

  // Read just the left channel. Put the channels back in interleaved order.
  let stereo = @moonaxis.compile("(t c) -> c t", [4], sizes={ "c": 2 })
  let samples = ["L0", "R0", "L1", "R1"]
  println("Left channel " + stereo.apply_range(samples, 0, 2).join(" "))
  let planar = stereo.apply(samples)
  println("Planar " + planar.join(" "))
  println("Interleaved " + stereo.inverse().apply(planar).join(" "))
}
