///|
/// A row-major grid of output windows. Boundary tiles are clipped, never padded.
pub struct TileGrid {
  priv plan : Plan
  priv widths : Array[Int32]
  priv dimensions : Array[Int32]
  priv count : Int32
}

///|
/// Describe all tiles in O(rank) space, including when each element is a tile.
pub fn Plan::tiles(
  self : Plan,
  tile_shape : Array[Int32],
) -> TileGrid raise AxisError {
  guard tile_shape.length() == self.output.length() else {
    raise InvalidShape(
      "expected \{self.output.length()} tile dimensions, got \{tile_shape.length()}",
    )
  }
  let dimensions = []
  let mut count = 1
  for k, width in tile_shape {
    guard width > 0 else {
      raise InvalidShape("tile axis \{k}: nonpositive width \{width}")
    }
    // Ceiling division without overflowing when width is very large.
    let tiles = 1 + (self.output[k] - 1) / width
    dimensions.push(tiles)
    count *= tiles
  }
  { plan: self, widths: tile_shape.copy(), dimensions, count, }
}

///|
/// Number of tiles on each axis.
pub fn TileGrid::shape(self : TileGrid) -> Array[Int32] {
  self.dimensions.copy()
}

///|
pub fn TileGrid::size(self : TileGrid) -> Int32 {
  self.count
}

///|
/// Internal indices are always within the grid. The final tile on an axis
/// contains exactly the remaining elements, including an exact fit.
fn TileGrid::make_tile(self : TileGrid, index : Int32) -> Window {
  let start = unflatten(self.dimensions, index)
  let extent = []
  let mut count = 1
  for k, width in self.widths {
    start[k] *= width
    let n = width.min(self.plan.output[k] - start[k])
    extent.push(n)
    count *= n
  }
  {
    plan: self.plan,
    start,
    extent,
    steps: Array::make(start.length(), 1),
    count,
  }
}

///|
pub fn TileGrid::tile(self : TileGrid, index : Int32) -> Window raise AxisError {
  guard index >= 0 && index < self.count else {
    raise OutOfBounds("tile index \{index} outside [0, \{self.count})")
  }
  self.make_tile(index)
}

///|
/// Visit tiles in the same order as tile(0), tile(1), ...
pub fn TileGrid::iter(self : TileGrid) -> Iter[Window] {
  let mut i = 0
  Iter(
    fn() {
      guard i < self.count else { return None }
      let w = self.make_tile(i)
      i += 1
      Some(w)
    },
    size_hint=self.count,
  )
}

///|
/// Map one source offset to (tile index, packed offset within that tile).
/// The inner offset uses the clipped shape, not the nominal tile widths.
pub fn TileGrid::locate(
  self : TileGrid,
  source : Int32,
) -> (Int32, Int32) raise AxisError {
  let point = unflatten(self.plan.output, self.plan.forward_index(source))
  let mut tile = 0
  let mut offset = 0
  for k, x in point {
    let width = self.widths[k]
    let cell = x / width
    let actual = width.min(self.plan.output[k] - cell * width)
    tile = tile * self.dimensions[k] + cell
    offset = offset * actual + x % width
  }
  (tile, offset)
}
