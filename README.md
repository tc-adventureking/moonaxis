# MoonAxis

Rearrange a flat MoonBit `Array[T]` with named axes. One expression gives you
both directions, even if you only know the shape. Plans store axis sizes and
strides and never allocate a per-element lookup table. The only dependency is
the MoonBit standard library.

## Start with stereo audio

In a MoonBit module, run `moon add tc-adventureking/moonaxis@0.1.0`.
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

## Validation

* Each side must be nonempty. Each name occurs once on each side. Groups
  cannot nest. No ellipsis, anonymous axes, padding, broadcasting or reduction.
* Dimensions are positive. At most one name in each input dimension may
  have an unknown size. Products must match exactly. The total element count
  must fit a positive signed 32-bit integer. Actual arrays are also subject to
  backend memory limits.
* Errors raise `AxisError`. Cases are `Syntax` (offset and reason),
  `InvalidAxis`, `InvalidShape` and `OutOfBounds`.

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
| `rearrange(data, rule, shape, sizes~)` | Compile and apply once |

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

## Build from source

CI uses MoonBit 1.0.0-rc1 (`3c0520448`). From the repository root run

```sh
moon fmt --check
moon check --target wasm-gc --deny-warn
moon build --target wasm-gc
moon run example --target wasm-gc
```

Substitute `wasm`, `js` or `native` for `wasm-gc`. JS requires Node.js.
Native CI uses Linux with GCC. The [example](example/main.mbt) prints results
for all three layouts above.

## Origin

Independent MoonBit implementation under [MIT](LICENSE). Named groups take
inspiration from [einops.rearrange](https://einops.rocks/api/rearrange/)
([MIT](https://github.com/arogozhnikov/einops/blob/main/LICENSE)).
MoonAxis implements a reversible subset with bidirectional queries. No external implementation is bundled.
