///|
/// Syntax positions are zero-based offsets in the ASCII pattern.
#derive(Debug)
pub(all) suberror AxisError {
  Syntax(Int32, String)
  InvalidAxis(String)
  InvalidShape(String)
  OutOfBounds(String)
}

///|
/// Parsed names and groups, independent of any concrete array.
pub struct Pattern {
  priv left : Array[Array[String]]
  priv right : Array[Array[String]]
}

///|
pub fn Pattern::input_rank(self : Pattern) -> Int32 {
  self.left.length()
}

///|
pub fn Pattern::output_rank(self : Pattern) -> Int32 {
  self.right.length()
}

///|
fn side(
  chars : Array[Char],
  base : Int32,
) -> Array[Array[String]] raise AxisError {
  let axes : Array[Array[String]] = []
  let mut group : Array[String]? = None
  let mut i = 0
  let mut separated = true
  while i < chars.length() {
    let c = chars[i]
    if c.is_ascii_whitespace() {
      separated = true
      i += 1
    } else if c == ')' {
      guard group is Some(g) && !g.is_empty() else {
        raise Syntax(base + i, "empty group or unexpected ')'")
      }
      axes.push(g)
      group = None
      separated = false
      i += 1
    } else if !separated {
      raise Syntax(base + i, "expected whitespace between axes")
    } else if c == '(' {
      guard group is None else { raise Syntax(base + i, "nested group") }
      group = Some([])
      i += 1
    } else if c.is_ascii_alphabetic() {
      let start = i
      i += 1
      while i < chars.length() &&
            (
              chars[i].is_ascii_alphabetic() ||
              chars[i].is_ascii_digit() ||
              chars[i] == '_'
            ) {
        i += 1
      }
      let name = String::from_array(chars[start:i])
      match group {
        Some(g) => g.push(name)
        None => axes.push([name])
      }
      separated = false
    } else {
      raise Syntax(base + i, "expected axis name or '('")
    }
  }
  guard group is None else { raise Syntax(base + i, "unclosed group") }
  guard !axes.is_empty() else { raise Syntax(base, "empty side") }
  axes
}

///|
/// Parse one rule such as "t (h d) -> h t d". Only bijections are accepted.
pub fn parse(pattern : String) -> Pattern raise AxisError {
  guard pattern.split("->").to_array() is [lhs, rhs] else {
    raise Syntax(0, "expected exactly one '->'")
  }
  let left = side(lhs.to_array(), 0)
  let right = side(rhs.to_array(), lhs.length() + 2)
  let seen : Map[String, Bool] = Map([])
  for group in left {
    for name in group {
      if seen.contains(name) {
        raise InvalidAxis("duplicate input axis: " + name)
      }
      seen[name] = false
    }
  }
  for group in right {
    for name in group {
      match seen.get(name) {
        None => raise InvalidAxis("unknown output axis: " + name)
        Some(true) => raise InvalidAxis("duplicate output axis: " + name)
        Some(false) => seen[name] = true
      }
    }
  }
  for name, matched in seen {
    if !matched {
      raise InvalidAxis("missing output axis: " + name)
    }
  }
  { left, right, }
}
