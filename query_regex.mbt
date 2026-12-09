///|
priv enum CharMatcher {
  Any
  Exact(Char)
  Class(Bool, Array[(Char, Char)])
}

///|
priv enum RegexAst {
  Empty
  Atom(CharMatcher)
  AnchorStart
  AnchorEnd
  Seq(Array[RegexAst])
  Alt(RegexAst, RegexAst)
  Repeat(RegexAst, Bool, Bool) // (inner, can_zero, can_many)
}

///|
priv enum NfaState {
  MatchChar(CharMatcher, Int32)
  AnchorStartState(Int32)
  AnchorEndState(Int32)
  Split(Int32, Int32)
  Accept
}

///|
/// Compiled linear-time Thompson NFA regular expression.
pub struct CompiledRegex {
  priv states : Array[NfaState]
  priv start : Int32
  priv pattern : String
}

///|
pub impl Eq for CompiledRegex with fn equal(self, other) {
  self.pattern == other.pattern
}

///|
pub impl Debug for CompiledRegex with fn to_repr(self) {
  Repr::string("CompiledRegex(\{self.pattern})")
}

///|
fn escape_matcher(esc : Char) -> CharMatcher {
  match esc {
    'd' => Class(false, [('0', '9')])
    'D' => Class(true, [('0', '9')])
    'w' => Class(false, [('0', '9'), ('A', 'Z'), ('a', 'z'), ('_', '_')])
    'W' => Class(true, [('0', '9'), ('A', 'Z'), ('a', 'z'), ('_', '_')])
    's' => Class(false, [(' ', ' '), ('\t', '\t'), ('\r', '\r'), ('\n', '\n')])
    'S' => Class(true, [(' ', ' '), ('\t', '\t'), ('\r', '\r'), ('\n', '\n')])
    'n' => Exact('\n')
    't' => Exact('\t')
    'r' => Exact('\r')
    _ => Exact(esc)
  }
}

///|
fn append_escape_ranges(esc : Char, ranges : Array[(Char, Char)]) -> Unit {
  match esc {
    'd' => ranges.push(('0', '9'))
    'w' => {
      ranges.push(('0', '9'))
      ranges.push(('A', 'Z'))
      ranges.push(('a', 'z'))
      ranges.push(('_', '_'))
    }
    's' => {
      ranges.push((' ', ' '))
      ranges.push(('\t', '\t'))
      ranges.push(('\r', '\r'))
      ranges.push(('\n', '\n'))
    }
    'n' => ranges.push(('\n', '\n'))
    't' => ranges.push(('\t', '\t'))
    'r' => ranges.push(('\r', '\r'))
    _ => ranges.push((esc, esc))
  }
}

///|
fn char_matches(m : CharMatcher, c : Char) -> Bool {
  match m {
    Any => c != '\n'
    Exact(target) => c == target
    Class(negated, ranges) => {
      let mut hit = false
      for r in ranges {
        if c >= r.0 && c <= r.1 {
          hit = true
          break
        }
      }
      if negated {
        !hit
      } else {
        hit
      }
    }
  }
}

///|
priv struct RegexParser {
  chars : Array[Char]
  mut pos : Int32
}

///|
fn RegexParser::parse_class(self : RegexParser) -> Result[RegexAst, String] {
  self.pos += 1 // consume '['
  let len = self.chars.length()
  let mut negated = false
  if self.pos < len && self.chars[self.pos] == '^' {
    negated = true
    self.pos += 1
  }
  let ranges : Array[(Char, Char)] = []
  let mut first = true
  while self.pos < len {
    let ch = self.chars[self.pos]
    if ch == ']' && !first {
      self.pos += 1
      return Ok(Atom(Class(negated, ranges)))
    }
    first = false
    if ch == '\\' {
      self.pos += 1
      if self.pos >= len {
        return Err("dangling backslash in character class")
      }
      let esc = self.chars[self.pos]
      self.pos += 1
      append_escape_ranges(esc, ranges)
    } else if self.pos + 2 < len &&
      self.chars[self.pos + 1] == '-' &&
      self.chars[self.pos + 2] != ']' {
      let start_ch = ch
      let end_ch = self.chars[self.pos + 2]
      if end_ch == '\\' {
        return Err("invalid escaped range end in character class")
      }
      if start_ch > end_ch {
        return Err("invalid character range '\{start_ch}-\{end_ch}' in regex")
      }
      ranges.push((start_ch, end_ch))
      self.pos += 3
    } else {
      ranges.push((ch, ch))
      self.pos += 1
    }
  }
  Err("unclosed '[' in regex")
}

///|
fn RegexParser::parse_atom(self : RegexParser) -> Result[RegexAst, String] {
  let len = self.chars.length()
  if self.pos >= len {
    return Err("unexpected end of regex")
  }
  let ch = self.chars[self.pos]
  if ch == '(' {
    self.pos += 1
    let inner = match self.parse_alt() {
      Ok(ast) => ast
      Err(e) => return Err(e)
    }
    if self.pos >= len || self.chars[self.pos] != ')' {
      return Err("unclosed '(' in regex")
    }
    self.pos += 1
    Ok(inner)
  } else if ch == '[' {
    self.parse_class()
  } else if ch == '^' {
    self.pos += 1
    Ok(AnchorStart)
  } else if ch == '$' {
    self.pos += 1
    Ok(AnchorEnd)
  } else if ch == '.' {
    self.pos += 1
    Ok(Atom(Any))
  } else if ch == '\\' {
    self.pos += 1
    if self.pos >= len {
      return Err("dangling backslash in regex")
    }
    let esc = self.chars[self.pos]
    self.pos += 1
    Ok(Atom(escape_matcher(esc)))
  } else if ch == '*' || ch == '+' || ch == '?' {
    Err("nothing to repeat before '\{ch}' in regex")
  } else {
    self.pos += 1
    Ok(Atom(Exact(ch)))
  }
}

///|
fn RegexParser::parse_piece(self : RegexParser) -> Result[RegexAst, String] {
  let base = match self.parse_atom() {
    Ok(ast) => ast
    Err(e) => return Err(e)
  }
  let len = self.chars.length()
  if self.pos < len {
    let q = self.chars[self.pos]
    if q == '*' || q == '+' || q == '?' {
      self.pos += 1
      if self.pos < len {
        let next = self.chars[self.pos]
        if next == '*' || next == '+' || next == '?' {
          return Err("nested quantifier '\{next}' in regex")
        }
      }
      return match q {
        '*' => Ok(Repeat(base, true, true))
        '+' => Ok(Repeat(base, false, true))
        _ => Ok(Repeat(base, true, false))
      }
    }
  }
  Ok(base)
}

///|
fn RegexParser::parse_seq(self : RegexParser) -> Result[RegexAst, String] {
  let parts : Array[RegexAst] = []
  let len = self.chars.length()
  while self.pos < len {
    let ch = self.chars[self.pos]
    if ch == ')' || ch == '|' {
      break
    }
    match self.parse_piece() {
      Ok(piece) => parts.push(piece)
      Err(e) => return Err(e)
    }
  }
  if parts.is_empty() {
    Ok(Empty)
  } else if parts.length() == 1 {
    Ok(parts[0])
  } else {
    Ok(Seq(parts))
  }
}

///|
fn RegexParser::parse_alt(self : RegexParser) -> Result[RegexAst, String] {
  let mut left = match self.parse_seq() {
    Ok(ast) => ast
    Err(e) => return Err(e)
  }
  while self.pos < self.chars.length() && self.chars[self.pos] == '|' {
    self.pos += 1
    let right = match self.parse_seq() {
      Ok(ast) => ast
      Err(e) => return Err(e)
    }
    left = Alt(left, right)
  }
  Ok(left)
}

///|
fn emit_ast(states : Array[NfaState], ast : RegexAst, next : Int32) -> Int32 {
  match ast {
    Empty => next
    Atom(m) => {
      let id = states.length()
      states.push(MatchChar(m, next))
      id
    }
    AnchorStart => {
      let id = states.length()
      states.push(AnchorStartState(next))
      id
    }
    AnchorEnd => {
      let id = states.length()
      states.push(AnchorEndState(next))
      id
    }
    Seq(parts) => {
      let mut target = next
      let mut idx = parts.length() - 1
      while idx >= 0 {
        target = emit_ast(states, parts[idx], target)
        idx -= 1
      }
      target
    }
    Alt(left, right) => {
      let l = emit_ast(states, left, next)
      let r = emit_ast(states, right, next)
      let id = states.length()
      states.push(Split(l, r))
      id
    }
    Repeat(inner, can_zero, can_many) =>
      if can_zero && can_many {
        // Split -> (inner -> split, next)
        let split_id = states.length()
        states.push(Accept) // placeholder
        let body = emit_ast(states, inner, split_id)
        states[split_id] = Split(body, next)
        split_id
      } else if !can_zero && can_many {
        // inner -> split -> (inner_start, next)
        let split_id = states.length()
        states.push(Accept) // placeholder
        let body = emit_ast(states, inner, split_id)
        states[split_id] = Split(body, next)
        body
      } else {
        // '?' : Split(inner -> next, next)
        let body = emit_ast(states, inner, next)
        let split_id = states.length()
        states.push(Split(body, next))
        split_id
      }
  }
}

///|
/// Compile a regular expression pattern into a linear-time NFA matcher.
pub fn compile_regex(pattern : String) -> Result[CompiledRegex, String] {
  let chars : Array[Char] = []
  for c in pattern {
    chars.push(c)
  }
  let parser : RegexParser = { chars, pos: 0, }
  let ast = match parser.parse_alt() {
    Ok(a) => a
    Err(e) => return Err(e)
  }
  if parser.pos < chars.length() {
    return Err("unexpected ')' in regex")
  }
  let states : Array[NfaState] = [Accept]
  let start = emit_ast(states, ast, 0)
  Ok({ states, start, pattern, })
}

///|
fn add_nfa_state(
  states : Array[NfaState],
  visited : FixedArray[Int32],
  step_id : Int32,
  list : Array[Int32],
  state_id : Int32,
  pos : Int32,
  total_len : Int32,
) -> Bool {
  if visited[state_id] == step_id {
    return false
  }
  visited[state_id] = step_id
  match states[state_id] {
    Accept => true
    Split(a, b) => {
      let hit_a = add_nfa_state(
        states, visited, step_id, list, a, pos, total_len,
      )
      let hit_b = add_nfa_state(
        states, visited, step_id, list, b, pos, total_len,
      )
      hit_a || hit_b
    }
    AnchorStartState(next) =>
      if pos == 0 {
        add_nfa_state(states, visited, step_id, list, next, pos, total_len)
      } else {
        false
      }
    AnchorEndState(next) =>
      if pos == total_len {
        add_nfa_state(states, visited, step_id, list, next, pos, total_len)
      } else {
        false
      }
    MatchChar(_, _) => {
      list.push(state_id)
      false
    }
  }
}

///|
/// Test whether `re` matches anywhere inside `text` (unless anchored with `^`/`$`).
pub fn regex_is_match(re : CompiledRegex, text : String) -> Bool {
  let chars : Array[Char] = []
  for c in text {
    chars.push(c)
  }
  let n = chars.length()
  let visited = FixedArray::make(re.states.length(), 0)
  let mut step_id = 1
  for start_pos in 0..<=n {
    let mut current : Array[Int32] = []
    if add_nfa_state(
        re.states,
        visited,
        step_id,
        current,
        re.start,
        start_pos,
        n,
      ) {
      return true
    }
    step_id += 1
    let mut pos = start_pos
    while pos < n && !current.is_empty() {
      let ch = chars[pos]
      let next_list : Array[Int32] = []
      let mut accepted = false
      for sid in current {
        match re.states[sid] {
          MatchChar(m, target) =>
            if char_matches(m, ch) {
              if add_nfa_state(
                  re.states,
                  visited,
                  step_id,
                  next_list,
                  target,
                  pos + 1,
                  n,
                ) {
                accepted = true
              }
            }
          _ => ()
        }
      }
      step_id += 1
      if accepted {
        return true
      }
      current = next_list
      pos += 1
    }
  }
  false
}
