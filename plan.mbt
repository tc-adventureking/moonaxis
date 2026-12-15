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
      if radix == 1 {
        continue
      }
      let dst = targets[name]
      // Adjacent axes with the same order in both layouts form one digit.
      // They need not share an input or output parenthesis.
      let last = digits.length() - 1
      if last >= 0 && digits[last].dst == radix * dst {
        digits[last] = { radix: digits[last].radix * radix, src: stride, dst, }
      } else {
        digits.push({ radix, src: stride, dst, })
      }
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

///|
/// Invert by reversing the stages and swapping the roles of their strides.
pub fn Plan::inverse(self : Plan) -> Plan {
  let stages = self.stages
    .rev()
    .map(ds => ds.map(d => Digit::{ radix: d.radix, src: d.dst, dst: d.src, }))
  { input: self.output, output: self.input, count: self.count, stages, }
}

///|
fn Plan::source(self : Plan, index : Int32) -> Int32 {
  let mut j = index
  for k = self.stages.length() - 1; k >= 0; k = k - 1 {
    let mut i = 0
    for d in self.stages[k] {
      i += j / d.dst % d.radix * d.src
    }
    j = i
  }
  j
}

///|
/// Trace an output offset to its original input, without an inverse table.
pub fn Plan::backward_index(
  self : Plan,
  index : Int32,
) -> Int32 raise AxisError {
  self.check_index(index)
  self.source(index)
}

///|
/// Apply this plan first, then the next. Coordinates between stages are
/// row-major and their shapes must agree, even if axis names change.
pub fn Plan::then(self : Plan, next : Plan) -> Plan raise AxisError {
  guard self.output.length() == next.input.length() else {
    raise InvalidShape(
      "cannot compose ranks \{self.output.length()} and \{next.input.length()}",
    )
  }
  for k, n in self.output {
    if n != next.input[k] {
      raise InvalidShape(
        "composition axis \{k}: expected \{n}, got \{next.input[k]}",
      )
    }
  }
  let stages = self.stages.copy()
  stages.append(next.stages)
  { input: self.input, output: next.output, count: self.count, stages, }
}
