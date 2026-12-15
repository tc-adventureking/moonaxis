///|
priv struct Digit {
  radix : Int32
  src : Int32
  dst : Int32
}

///|
/// A reusable permutation. All arrays are private and never mutated after compilation.
pub struct Plan {
  priv input : Array[Int32]
  priv output : Array[Int32]
  priv count : Int32
  priv stages : Array[Array[Digit]]
}

///|
pub fn Plan::input_shape(self : Plan) -> Array[Int32] {
  self.input.copy()
}

///|
pub fn Plan::output_shape(self : Plan) -> Array[Int32] {
  self.output.copy()
}

///|
pub fn Plan::size(self : Plan) -> Int32 {
  self.count
}

///|
/// Bind a parsed pattern to one shape. All strides divide the checked total.
pub fn Pattern::bind(
  self : Pattern,
  shape : Array[Int32],
  sizes~ : Map[String, Int32] = Map([]),
) -> Plan raise AxisError {
  let (lengths, output, count) = self.solve(shape, sizes)
  let targets : Map[String, Int32] = Map([])
  let mut stride = count
  for group in self.right {
    for name in group {
      stride = stride / lengths[name]
      targets[name] = stride
    }
  }
  let digits : Array[Digit] = []
  stride = count
  for group in self.left {
    for name in group {
      let radix = lengths[name]
      stride = stride / radix
      digits.push({ radix, src: stride, dst: targets[name], })
    }
  }
  { input: shape.copy(), output, count, stages: [digits], }
}

///|
/// Parse and bind a named-axis expression. The last axis varies fastest.
pub fn compile(
  pattern : String,
  shape : Array[Int32],
  sizes~ : Map[String, Int32] = Map([]),
) -> Plan raise AxisError {
  parse(pattern).bind(shape, sizes~)
}

///|
fn Plan::check_index(self : Plan, i : Int32) -> Unit raise AxisError {
  guard i >= 0 && i < self.count else {
    raise OutOfBounds("offset \{i} outside [0, \{self.count})")
  }
}

///|
/// Map an input offset to its output offset without touching array data.
pub fn Plan::forward_index(self : Plan, index : Int32) -> Int32 raise AxisError {
  self.check_index(index)
  let mut i = index
  for digits in self.stages {
    let mut j = 0
    for d in digits {
      j += i / d.src % d.radix * d.dst
    }
    i = j
  }
  i
}
