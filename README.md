# MoonAxis

Compile named axes into reversible permutations of ordinary MoonBit arrays.
No tensor framework, native extension or element-sized index table is required.

## Design contract

For an image of shape `[4, 6, 2]`, the rule
`(h p) (w q) c -> (h w) (p q c)` with `p=2, q=3` makes four rows
of twelve values. Each row is a rectangular patch in row-major order.
Output offset 6 comes from input offset 12. The reverse query takes 12 back to 6.

Each named axis appears once per side. A group represents a product of axis
lengths. Each input dimension may have at most one unknown factor. Reordering
preserves every element, so a plan can be inverted without another expression.
Repeated or dropped data, implicit padding and reductions fall outside this contract.

The implementation targets MoonBit 1.0.0-rc1 on Wasm GC, Wasm, JS and native.
Pattern notation is inspired by [einops.rearrange](https://einops.rocks/api/rearrange/).
MoonAxis is an independent implementation under the MIT license.
