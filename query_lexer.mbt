///|
/// 1-based source location in a query string.
#derive(Eq, Debug)
pub struct QuerySpan {
  line : Int32
  col : Int32
}

///|
/// Structured lexical, parse, or validation error with 1-based line and column.
#derive(Eq, Debug)
pub struct QueryError {
  line : Int32
  col : Int32
  message : String
}

///|
/// Format a `QueryError` as `line <L>:<C>: <message>`.
pub fn format_query_error(err : QueryError) -> String {
  "line \{err.line}:\{err.col}: \{err.message}"
}

///|
/// Token kinds produced by `lex_query`.
#derive(Eq, Debug)
pub enum QueryTokenKind {
  Ident(String)
  IntLit(Int64)
  StringLit(String)
  Pipe
  Comma
  LParen
  RParen
  Eq
  Ne
  Lt
  Le
  Gt
  Ge
  Match
  NotMatch
  KwAnd
  KwOr
  KwNot
  KwGroup
  KwBy
  KwTop
  KwLimit
  KwSort
  KwAsc
  KwDesc
  KwWhere
  KwIn
  KwFilter
  Eof
}

///|
/// A token paired with its starting `QuerySpan`.
#derive(Eq, Debug)
pub struct QueryToken {
  kind : QueryTokenKind
  span : QuerySpan
}

///|
fn is_ident_start(c : Char) -> Bool {
  (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_'
}

///|
fn is_ident_continue(c : Char) -> Bool {
  is_ident_start(c) || (c >= '0' && c <= '9')
}

///|
fn is_query_digit(c : Char) -> Bool {
  c >= '0' && c <= '9'
}

///|
fn ascii_lower(s : String) -> String {
  let sb = StringBuilder()
  for c in s {
    if c >= 'A' && c <= 'Z' {
      let code = c.to_int() + 32
      sb.write_char(Int32::unsafe_to_char(code))
    } else {
      sb.write_char(c)
    }
  }
  sb.to_string()
}

///|
fn keyword_or_ident(raw : String) -> QueryTokenKind {
  let lower = ascii_lower(raw)
  match lower {
    "and" => KwAnd
    "or" => KwOr
    "not" => KwNot
    "group" => KwGroup
    "by" => KwBy
    "top" => KwTop
    "limit" => KwLimit
    "sort" => KwSort
    "asc" => KwAsc
    "desc" => KwDesc
    "where" => KwWhere
    "in" => KwIn
    "filter" => KwFilter
    _ => Ident(lower)
  }
}

///|
/// Tokenize a LogLens query string into tokens with 1-based `line:col` spans.
pub fn lex_query(input : String) -> Result[Array[QueryToken], QueryError] {
  let chars : Array[Char] = []
  for c in input {
    chars.push(c)
  }
  let len = chars.length()
  let tokens : Array[QueryToken] = []
  let mut i = 0
  let mut line = 1
  let mut col = 1
  while i < len {
    let ch = chars[i]
    if ch == ' ' || ch == '\t' || ch == '\r' {
      i += 1
      col += 1
      continue
    }
    if ch == '\n' {
      i += 1
      line += 1
      col = 1
      continue
    }
    let span : QuerySpan = { line, col, }
    if ch == '|' {
      tokens.push({ kind: Pipe, span, })
      i += 1
      col += 1
    } else if ch == ',' {
      tokens.push({ kind: Comma, span, })
      i += 1
      col += 1
    } else if ch == '(' {
      tokens.push({ kind: LParen, span, })
      i += 1
      col += 1
    } else if ch == ')' {
      tokens.push({ kind: RParen, span, })
      i += 1
      col += 1
    } else if ch == '~' {
      tokens.push({ kind: Match, span, })
      i += 1
      col += 1
    } else if ch == '=' {
      if i + 1 < len && chars[i + 1] == '=' {
        tokens.push({ kind: Eq, span, })
        i += 2
        col += 2
      } else {
        return Err({ line, col, message: "unexpected '=', expected '=='", })
      }
    } else if ch == '!' {
      if i + 1 < len && chars[i + 1] == '=' {
        tokens.push({ kind: Ne, span, })
        i += 2
        col += 2
      } else if i + 1 < len && chars[i + 1] == '~' {
        tokens.push({ kind: NotMatch, span, })
        i += 2
        col += 2
      } else {
        return Err({
          line,
          col,
          message: "unexpected '!', expected '!=' or '!~'",
        })
      }
    } else if ch == '<' {
      if i + 1 < len && chars[i + 1] == '=' {
        tokens.push({ kind: Le, span, })
        i += 2
        col += 2
      } else {
        tokens.push({ kind: Lt, span, })
        i += 1
        col += 1
      }
    } else if ch == '>' {
      if i + 1 < len && chars[i + 1] == '=' {
        tokens.push({ kind: Ge, span, })
        i += 2
        col += 2
      } else {
        tokens.push({ kind: Gt, span, })
        i += 1
        col += 1
      }
    } else if ch == '"' || ch == '\'' {
      let quote = ch
      let start_line = line
      let start_col = col
      i += 1
      col += 1
      let sb = StringBuilder()
      let mut closed = false
      while i < len {
        let c = chars[i]
        if c == quote {
          i += 1
          col += 1
          closed = true
          break
        }
        if c == '\n' {
          return Err({
            line: start_line,
            col: start_col,
            message: "unterminated string literal",
          })
        }
        if c == '\\' {
          i += 1
          col += 1
          if i >= len {
            return Err({
              line: start_line,
              col: start_col,
              message: "unterminated string escape",
            })
          }
          let esc = chars[i]
          match esc {
            '\\' => sb.write_char('\\')
            '"' => sb.write_char('"')
            '\'' => sb.write_char('\'')
            'n' => sb.write_char('\n')
            't' => sb.write_char('\t')
            'r' => sb.write_char('\r')
            _ => {
              // Preserve regex escapes such as `\.`, `\d`, `\/` inside string literals.
              sb.write_char('\\')
              sb.write_char(esc)
            }
          }
          i += 1
          col += 1
        } else {
          sb.write_char(c)
          i += 1
          col += 1
        }
      }
      if !closed {
        return Err({
          line: start_line,
          col: start_col,
          message: "unterminated string literal",
        })
      }
      tokens.push({ kind: StringLit(sb.to_string()), span, })
    } else if is_query_digit(ch) ||
      (ch == '-' && i + 1 < len && is_query_digit(chars[i + 1])) {
      let start_col = col
      let sb = StringBuilder()
      if ch == '-' {
        sb.write_char('-')
        i += 1
        col += 1
      }
      while i < len && is_query_digit(chars[i]) {
        sb.write_char(chars[i])
        i += 1
        col += 1
      }
      let raw = sb.to_string()
      let is_neg = raw.has_prefix("-")
      let digits = if is_neg { raw[1:].to_owned() } else { raw }
      match parse_non_negative_int64(digits) {
        Some(v) =>
          tokens.push({
            kind: IntLit(if is_neg { -v } else { v }),
            span: { line, col: start_col, },
          })
        None =>
          return Err({
            line,
            col: start_col,
            message: "integer literal out of range: \{raw}",
          })
      }
    } else if is_ident_start(ch) {
      let start_col = col
      let sb = StringBuilder()
      while i < len && is_ident_continue(chars[i]) {
        sb.write_char(chars[i])
        i += 1
        col += 1
      }
      let ident = sb.to_string()
      tokens.push({
        kind: keyword_or_ident(ident),
        span: { line, col: start_col, },
      })
    } else {
      return Err({ line, col, message: "unexpected character '\{ch}'", })
    }
  }
  tokens.push({ kind: Eof, span: { line, col, }, })
  Ok(tokens)
}
