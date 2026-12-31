# MoonAxis

Rearrange a flat MoonBit `Array[T]` with named axes. One expression gives you
both directions, even if you only know the shape. Plans store axis sizes and
strides and never allocate a per-element lookup table. The only dependency is
the MoonBit standard library.

[Mooncakes package and API](https://mooncakes.io/docs/tc-adventureking/moonaxis) · [CI results](https://github.com/tc-adventureking/moonaxis/actions/workflows/ci.yml) · [Run the source example](#build-and-test-from-source)

## Start with stereo audio

Install the [MoonBit toolchain](https://www.moonbitlang.com/download/).
To use the published library, run this in your MoonBit module.

```sh
moon add tc-adventureking/moonaxis@0.2.1
```

Use the following files in an executable package.

`moon.pkg`

```moonbit
import {
  "tc-adventureking/moonaxis",
}

pkgtype(kind: "executable")
```

`main.mbt`

```moonbit
///|
fn main raise {
  let plan = @moonaxis.compile("(t c) -> c t", [4], sizes={ "c": 2 })
  let samples = ["L0", "R0", "L1", "R1"]
  let channels = plan.apply(samples)
  println(channels.join(" ")) // L0 L1 R0 R1
  println(plan.inverse().apply(channels).join(" ")) // L0 R0 L1 R1
  println(plan.backward_index(1)) // 2
}
```

Run `moon run .` from that package. The plan infers two frames, moves the
channel axis first and returns a new array. Reuse it for other four-element
buffers. The same rule works for longer clips by binding a new shape.

## Pattern rules

Each side of `->` lists dimensions from slowest to fastest. The rightmost
axis changes first. A parenthesized group combines adjacent axes in that
order. Axis names are case sensitive and match `[A-Za-z][A-Za-z0-9_]*`.
Separate adjacent names and groups with ASCII whitespace.

| Pattern | Input and sizes | Output |
| --- | --- | --- |
| `b t (h d) -> b h t d` | `[2,128,512]`, h=8 | `[2,8,128,64]` |
| `(h p) (w q) c -> (h w) (p q c)` | `[224,224,3]`, p=q=16 | `[196,768]` |
| `(t c) -> c t` | `[4]`, c=2 | `[2,2]` |

For the RGB rule, output coordinate `[15,51]` reads input `[17,17,0]`.
This lookup works without loading the image. A flattened offset is zero-based.

## Trace an offset without an array

Replace `main.mbt` above with this example. The two stages group the same
billion logical elements differently. Only the shapes are passed in.

```moonbit
///|
fn main raise {
  let a = @moonaxis.compile("x y z -> z (x y)", [1000, 1000, 1000])
  let b = @moonaxis.compile("z xy -> (xy z)", a.output_shape())
  let j = a.forward_index(123456789)
  println(j) // 789123456
  println(a.backward_index(j)) // 123456789
  println(a.then(b).forward_index(123456789)) // 123456789
}
```

## Fetch just one image patch

Use the same `moon.pkg` as above. Here a flat array of source offsets stands
in for image storage. The callback can instead fetch a slice from a file
or a cache. The window never asks for pixels outside the selected patch.

```moonbit
///|
fn main raise {
  let plan = @moonaxis.compile(
    "(h p) (w q) c -> (h w) (p q c)",
    [224, 224, 3],
    sizes={ "p": 16, "q": 16 },
  )
  let grid = plan.tiles([1, 768])
  let patch = grid.tile(15)
  let mut requests = 0
  let pixels = patch.read((start, length) => {
    requests += 1
    Array::makei(length, i => start + i)
  })
  println(requests) // 16 rows, each containing 48 elements
  println(pixels[51]) // 11475
  let (tile, offset) = grid.locate(11475)
  println("\{tile} \{offset}") // 15 51
}
```

At zero-based patch 15 the first pixel is at row 16, column 16.
Offset 51 is the red channel of the pixel one row down and one column
across. Its input offset is `(17 * 224 + 17) * 3 = 11475`.

## Select and edit an output window

A window selects **output** coordinates. Each axis starts at `origin`
and takes `shape` entries with an optional signed, nonzero step. Entries
are packed in row-major order. To reverse just the left channel, read it
backwards and write it forwards. The right samples stay in place.

```moonbit
///|
fn main raise {
  let p = @moonaxis.compile("(t c) -> c t", [4], sizes={ "c": 2 })
  let samples = [10, 20, 30, 40]
  let left = p.window([0, 1], [1, 2], steps=[1, -1])
  let values = left.apply(samples)
  println("\{values[0]} \{values[1]}") // 30 10
  p.window([0, 0], [1, 2]).write_back(samples, values)
  println("\{samples[0]} \{samples[1]} \{samples[2]} \{samples[3]}") // 30 20 10 40
}
```

## Validation

* Each side must be nonempty. Each name occurs once on each side. Groups
  cannot nest. No ellipsis, anonymous axes, padding, broadcasting or reduction.
* Dimensions are positive. At most one name in each input dimension may
  have an unknown size. Products must match exactly. The total element count
  must fit a positive signed 32-bit integer. Actual arrays are also subject to
  backend memory limits.
* Errors raise `AxisError`. Cases are `Syntax` (offset and reason),
  `InvalidAxis`, `InvalidShape` and `OutOfBounds`.
* Window arguments have the output rank. Each nonempty axis must stay in
  bounds. A zero extent makes the window empty and allows that axis to start
  one past its end. All other axes are still checked. Empty windows make
  no reads. Tile dimensions must be positive and can exceed the output.

## API

| Operation | Result |
| --- | --- |
| `parse(rule)` | A reusable pattern with `input_rank()` and `output_rank()` |
| `pattern.infer_shape(shape, sizes~)` | Output dimensions without building a plan |
| `pattern.bind(shape, sizes~)` or `compile(rule, shape, sizes~)` | A reusable plan. The size map is optional |
| `plan.input_shape()`, `output_shape()`, `size()` | Shape copies and total element count |
| `plan.forward_index(i)`, `backward_index(j)` | Destination of input i, or source of output j |
| `plan.forward_coords(xs)`, `backward_coords(ys)` | The same queries using multidimensional coordinates |
| `plan.inverse()`, `plan.then(next)` | Reverse a plan or run this one first and next second. Shapes must match dimension by dimension |
| `plan.apply(data)`, `apply_range(data, start, stop)` | A new array containing all output or just `[start, stop)`. Both require a complete input |
| `plan.apply_into(data, target)`, `plan.apply_in_place(data)` | Write to an existing full-length array. Aliased buffers use the in-place algorithm |
| `rearrange(data, rule, shape, sizes~)` | Compile and apply once |
| `plan.window(origin, shape, steps~)` | A selection with optional steps, defaulting to one per axis |
| `window.origin()`, `shape()`, `size()` | Start coordinates, packed shape and element count |
| `window.source_index(i)`, `offset_of(source)` | Packed index to original input index and back. A valid source outside the selection returns `None` |
| `window.spans(max_length~)` | Lazy contiguous input runs in packed order. Each `ReadSpan` has `source`, `offset` in the packed result, and `length` |
| `window.read(fetch, max_length~)` | Collect a packed array by calling `fetch(source, length)` once per span |
| `window.apply(data)`, `write_back(data, values)` | Gather or update selected positions in a full input. Write-back checks both lengths before mutation and snapshots aliased values |
| `plan.tiles(tile_shape)` | A lazy grid over the output, clipping the last tile on each axis |
| `grid.shape()`, `size()`, `tile(i)`, `iter()` | Tile counts per axis, total count, random access and row-major traversal |
| `grid.locate(source)` | Tile index and packed offset for an original input index, using actual edge dimensions |

All lengths are in elements. The optional `max_length` defaults to 65,536
and must be positive. A reader must return exactly the requested length.
Reader errors propagate. A wrong length raises `InvalidShape`. To process
an output larger than memory, iterate over spans or tiles instead of
collecting the entire window with `read`.

## How the mapping works

An axis of length n and input stride s contributes `((i / s) % n) * t`
to the output offset, where t is the output stride and division is integer.
Swapping strides and reversing stage order inverts a plan. Adjacent axes
that stay adjacent in the same order are combined. Each unchanged inner
run can be copied together. A chain uses the greatest common divisor of
the stages' run lengths so copies never cross a stage boundary.

For A named axes across all stages, plan storage and single-point lookup
are O(A). Gathering K outputs costs O((K+1) A) in the worst case and uses
O(K) output space. No intermediate data arrays are created between stages.
Array elements are copied by value or reference according to their type.

Window and grid metadata require O(output rank) space. The span iterator
intersects a window's contiguous rows with the plan's aligned runs, joining
adjacent source ranges until it reaches the read limit or a discontinuity.
Producing one span may inspect several runs. In-place execution follows permutation
cycles of preserved blocks. For B blocks it uses a bitmap of ceil(B / 32)
32-bit words and swaps values directly. A single block requires no bitmap.

## Build and test from source

Use **moonc 1.0.0-rc3 or later**. CI pins the compiler and core to
`1.0.0-rc3+59b6157b9` and checks the compiler version before building.
The repository includes the rc3 fixes for strict warning checks.
To reproduce CI, start from a fresh checkout.

```sh
git clone https://github.com/tc-adventureking/moonaxis.git
cd moonaxis
moon version --all
moon fmt --check
moon check --target wasm-gc --deny-warn
moon build --target wasm-gc
moon test --target wasm-gc --deny-warn
moon test --release --target wasm-gc --deny-warn
moon run example --target wasm-gc
```

Substitute `wasm`, `js` or `native` for `wasm-gc`. JS requires Node.js.
Native CI uses Linux with GCC. The [example](example/main.mbt) prints results
for all three layouts above. Look for the shape `[2, 8, 128, 64]`, a patch
of 768 elements fetched in 16 reads, and the audio result `[30, 20, 10, 40]`.

The [workflow](.github/workflows/ci.yml) runs debug and release tests on all
four targets and compares the example with the [expected output](example/expected.txt).
Tests use the public API and require no external datasets.

* [Plans](plan_test.mbt) check parser diagnostics, dimension inference,
  large logical shapes, coordinate mapping and incompatible compositions.
* [Execution](execution_test.mbt) compares buffer reuse and in-place cycles
  with a direct transpose and checks composition, ranges and attention heads.
  A separate coordinate calculation checks all six axis orders on 36 input shapes.
* [Windows](window_test.mbt) verify signed strides, reader errors, RGB row
  requests, stereo write-back, aliasing, clipped tiles and edits through composed plans.

For a local report of executable lines in the library, run

```sh
moon coverage clean
moon coverage analyze -p tc-adventureking/moonaxis
moon coverage report -f full_summary -p tc-adventureking/moonaxis
```

## Origin

Independent MoonBit implementation under [MIT](LICENSE). Named groups take
inspiration from [einops.rearrange](https://einops.rocks/api/rearrange/)
([MIT](https://github.com/arogozhnikov/einops/blob/main/LICENSE)).
MoonAxis implements a reversible subset with bidirectional queries. No external implementation is bundled.
