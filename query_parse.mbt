///|
priv struct TokenStream {
  tokens : Array[QueryToken]
  mut pos : Int32
}

///|
fn TokenStream::peek(self : TokenStream) -> QueryToken {
  if self.pos < self.tokens.length() {
    self.tokens[self.pos]
  } else {
    self.tokens[self.tokens.length() - 1]
  }
}

///|
fn TokenStream::advance(self : TokenStream) -> QueryToken {
  let tok = self.peek()
  if self.pos + 1 < self.tokens.length() {
    self.pos += 1
  }
  tok
}

///|
fn token_kind_label(kind : QueryTokenKind) -> String {
  match kind {
    Ident(s) => "identifier '\{s}'"
    IntLit(v) => "integer '\{v}'"
    StringLit(s) => "string \"\{s}\""
    Pipe => "'|'"
    Comma => "','"
    LParen => "'('"
    RParen => "')'"
    Eq => "'=='"
    Ne => "'!='"
    Lt => "'<'"
    Le => "'<='"
    Gt => "'>'"
    Ge => "'>='"
    Match => "'~'"
    NotMatch => "'!~'"
    KwAnd => "keyword 'and'"
    KwOr => "keyword 'or'"
    KwNot => "keyword 'not'"
    KwGroup => "keyword 'group'"
    KwBy => "keyword 'by'"
    KwTop => "keyword 'top'"
    KwLimit => "keyword 'limit'"
    KwSort => "keyword 'sort'"
    KwAsc => "keyword 'asc'"
    KwDesc => "keyword 'desc'"
    KwWhere => "keyword 'where'"
    KwIn => "keyword 'in'"
    KwFilter => "keyword 'filter'"
    Eof => "end of input"
  }
}

///|
fn[T] parse_err(span : QuerySpan, msg : String) -> Result[T, QueryError] {
  Err({ line: span.line, col: span.col, message: msg, })
}

///|
fn TokenStream::expect_field(
  self : TokenStream,
) -> Result[(QueryField, QuerySpan), QueryError] {
  let tok = self.peek()
  match tok.kind {
    Ident(name) =>
      match query_field_of_label(name) {
        Some(field) => {
          ignore(self.advance())
          Ok((field, tok.span))
        }
        None =>
          parse_err(
            tok.span,
            "unknown field '\{name}' (expected status, host, path, method, protocol, hour, or bytes)",
          )
      }
    _ =>
      parse_err(
        tok.span,
        "expected field name, got \{token_kind_label(tok.kind)}",
      )
  }
}

///|
fn TokenStream::expect_value(
  self : TokenStream,
) -> Result[(QueryValue, QuerySpan), QueryError] {
  let tok = self.peek()
  match tok.kind {
    IntLit(v) => {
      ignore(self.advance())
      Ok((IntVal(v), tok.span))
    }
    StringLit(s) => {
      ignore(self.advance())
      Ok((StrVal(s), tok.span))
    }
    Ident(s) => {
      ignore(self.advance())
      Ok((StrVal(s), tok.span))
    }
    _ =>
      parse_err(
        tok.span,
        "expected literal value, got \{token_kind_label(tok.kind)}",
      )
  }
}

///|
fn validate_comparison(
  field : QueryField,
  op : CompareOp,
  value : QueryValue,
  val_span : QuerySpan,
) -> Result[Unit, QueryError] {
  match op {
    Match | NotMatch =>
      match value {
        StrVal(pattern) => {
          if is_numeric_field(field) {
            return parse_err(
              val_span,
              "regex operator '\{compare_op_label(op)}' cannot be used on numeric field '\{query_field_label(field)}'",
            )
          }
          match compile_regex(pattern) {
            Ok(_) => Ok(())
            Err(reason) =>
              parse_err(val_span, "invalid regex '\{pattern}': \{reason}")
          }
        }
        IntVal(_) =>
          parse_err(
            val_span,
            "expected string regex pattern for '\{compare_op_label(op)}', got integer",
          )
      }
    Lt | Le | Gt | Ge => {
      if !is_numeric_field(field) {
        return parse_err(
          val_span,
          "ordering operator '\{compare_op_label(op)}' requires a numeric field (status, hour, or bytes)",
        )
      }
      match value {
        IntVal(_) => Ok(())
        StrVal(s) =>
          parse_err(
            val_span,
            "expected integer value for numeric field '\{query_field_label(field)}', got string \"\{s}\"",
          )
      }
    }
    Eq | Ne =>
      if is_numeric_field(field) {
        match value {
          IntVal(_) => Ok(())
          StrVal(s) =>
            parse_err(
              val_span,
              "expected integer value for numeric field '\{query_field_label(field)}', got string \"\{s}\"",
            )
        }
      } else {
        match value {
          StrVal(_) => Ok(())
          IntVal(v) =>
            parse_err(
              val_span,
              "expected string value for field '\{query_field_label(field)}', got integer \{v}",
            )
        }
      }
  }
}

///|
fn TokenStream::parse_primary(
  self : TokenStream,
) -> Result[FilterExpr, QueryError] {
  let tok = self.peek()
  if tok.kind is LParen {
    ignore(self.advance())
    let inner = match self.parse_or() {
      Ok(expr) => expr
      Err(err) => return Err(err)
    }
    let close = self.peek()
    if !(close.kind is RParen) {
      return parse_err(
        close.span,
        "expected ')', got \{token_kind_label(close.kind)}",
      )
    }
    ignore(self.advance())
    return Ok(inner)
  }
  let (field, _) = match self.expect_field() {
    Ok(pair) => pair
    Err(err) => return Err(err)
  }
  let op_tok = self.peek()
  if op_tok.kind is KwIn {
    ignore(self.advance())
    let open = self.peek()
    if !(open.kind is LParen) {
      return parse_err(
        open.span,
        "expected '(' after 'in', got \{token_kind_label(open.kind)}",
      )
    }
    ignore(self.advance())
    let values : Array[QueryValue] = []
    while true {
      let (v, vspan) = match self.expect_value() {
        Ok(pair) => pair
        Err(err) => return Err(err)
      }
      match validate_comparison(field, Eq, v, vspan) {
        Ok(_) => ()
        Err(err) => return Err(err)
      }
      values.push(v)
      let next = self.peek()
      if next.kind is Comma {
        ignore(self.advance())
      } else if next.kind is RParen {
        ignore(self.advance())
        break
      } else {
        return parse_err(
          next.span,
          "expected ',' or ')', got \{token_kind_label(next.kind)}",
        )
      }
    }
    return Ok(InList(field, values))
  }
  let op = match op_tok.kind {
    Eq => CompareOp::Eq
    Ne => CompareOp::Ne
    Lt => CompareOp::Lt
    Le => CompareOp::Le
    Gt => CompareOp::Gt
    Ge => CompareOp::Ge
    Match => CompareOp::Match
    NotMatch => CompareOp::NotMatch
    _ =>
      return parse_err(
        op_tok.span,
        "expected comparison operator (==, !=, <, <=, >, >=, ~, !~, in), got \{token_kind_label(op_tok.kind)}",
      )
  }
  ignore(self.advance())
  let (val, val_span) = match self.expect_value() {
    Ok(pair) => pair
    Err(err) => return Err(err)
  }
  match validate_comparison(field, op, val, val_span) {
    Ok(_) => Ok(Compare(field, op, val))
    Err(err) => Err(err)
  }
}

///|
fn TokenStream::parse_not(self : TokenStream) -> Result[FilterExpr, QueryError] {
  if self.peek().kind is KwNot {
    ignore(self.advance())
    match self.parse_not() {
      Ok(expr) => Ok(Not(expr))
      Err(err) => Err(err)
    }
  } else {
    self.parse_primary()
  }
}

///|
fn TokenStream::parse_and(self : TokenStream) -> Result[FilterExpr, QueryError] {
  let mut left = match self.parse_not() {
    Ok(expr) => expr
    Err(err) => return Err(err)
  }
  while self.peek().kind is KwAnd {
    ignore(self.advance())
    let right = match self.parse_not() {
      Ok(expr) => expr
      Err(err) => return Err(err)
    }
    left = And(left, right)
  }
  Ok(left)
}

///|
fn TokenStream::parse_or(self : TokenStream) -> Result[FilterExpr, QueryError] {
  let mut left = match self.parse_and() {
    Ok(expr) => expr
    Err(err) => return Err(err)
  }
  while self.peek().kind is KwOr {
    ignore(self.advance())
    let right = match self.parse_and() {
      Ok(expr) => expr
      Err(err) => return Err(err)
    }
    left = Or(left, right)
  }
  Ok(left)
}

///|
fn TokenStream::expect_non_negative_i32(
  self : TokenStream,
  context : String,
) -> Result[Int32, QueryError] {
  let tok = self.peek()
  match tok.kind {
    IntLit(v) =>
      if v < 0L || v > 2147483647L {
        parse_err(tok.span, "\{context} count out of range: \{v}")
      } else {
        ignore(self.advance())
        Ok(v.to_int())
      }
    _ =>
      parse_err(
        tok.span,
        "expected non-negative integer after '\{context}', got \{token_kind_label(tok.kind)}",
      )
  }
}

///|
fn TokenStream::expect_metric(
  self : TokenStream,
) -> Result[QueryMetric, QueryError] {
  let tok = self.peek()
  match tok.kind {
    Ident(name) =>
      match query_metric_of_label(name) {
        Some(metric) => {
          ignore(self.advance())
          Ok(metric)
        }
        None =>
          parse_err(
            tok.span,
            "unknown metric '\{name}' (expected requests, bytes, errors, error_rate_bps, avg_bytes, or not_found)",
          )
      }
    _ =>
      parse_err(
        tok.span,
        "expected metric name, got \{token_kind_label(tok.kind)}",
      )
  }
}

///|
fn TokenStream::parse_optional_order(
  self : TokenStream,
  default_order : SortOrder,
) -> SortOrder {
  match self.peek().kind {
    KwAsc => {
      ignore(self.advance())
      Asc
    }
    KwDesc => {
      ignore(self.advance())
      Desc
    }
    _ => default_order
  }
}

///|
fn combine_filter(existing : FilterExpr?, next : FilterExpr) -> FilterExpr {
  match existing {
    Some(prev) => And(prev, next)
    None => next
  }
}

///|
/// Parse a LogLens query pipeline:
/// `[where] <filter> [| group by f1, f2] [| top N [by metric [asc|desc]]] [| sort by metric [asc|desc]] [| limit N]`
pub fn parse_query(input : String) -> Result[QueryPlan, QueryError] {
  let tokens = match lex_query(input) {
    Ok(t) => t
    Err(err) => return Err(err)
  }
  let stream : TokenStream = { tokens, pos: 0, }
  let first = stream.peek()
  if first.kind is Eof {
    return parse_err(first.span, "expected query expression, got end of input")
  }
  let mut filter : FilterExpr? = None
  let group_by : Array[QueryField] = []
  let mut top_n : Int32? = None
  let mut sort_metric : QueryMetric = Requests
  let mut sort_order : SortOrder = Desc
  let mut stage_idx = 0
  while true {
    let tok = stream.peek()
    match tok.kind {
      KwGroup => {
        ignore(stream.advance())
        let by_tok = stream.peek()
        if !(by_tok.kind is KwBy) {
          return parse_err(
            by_tok.span,
            "expected 'by' after 'group', got \{token_kind_label(by_tok.kind)}",
          )
        }
        ignore(stream.advance())
        while true {
          let (field, fspan) = match stream.expect_field() {
            Ok(pair) => pair
            Err(err) => return Err(err)
          }
          if group_by.contains(field) {
            return parse_err(
              fspan,
              "duplicate group-by field '\{query_field_label(field)}'",
            )
          }
          group_by.push(field)
          if stream.peek().kind is Comma {
            ignore(stream.advance())
          } else {
            break
          }
        }
      }
      KwTop => {
        ignore(stream.advance())
        let count = match stream.expect_non_negative_i32("top") {
          Ok(n) => n
          Err(err) => return Err(err)
        }
        top_n = Some(count)
        if stream.peek().kind is KwBy {
          ignore(stream.advance())
          sort_metric = match stream.expect_metric() {
            Ok(m) => m
            Err(err) => return Err(err)
          }
          sort_order = stream.parse_optional_order(Desc)
        }
      }
      KwLimit => {
        ignore(stream.advance())
        let count = match stream.expect_non_negative_i32("limit") {
          Ok(n) => n
          Err(err) => return Err(err)
        }
        top_n = Some(count)
      }
      KwSort => {
        ignore(stream.advance())
        if stream.peek().kind is KwBy {
          ignore(stream.advance())
        }
        sort_metric = match stream.expect_metric() {
          Ok(m) => m
          Err(err) => return Err(err)
        }
        sort_order = stream.parse_optional_order(Desc)
      }
      KwWhere | KwFilter => {
        ignore(stream.advance())
        let expr = match stream.parse_or() {
          Ok(e) => e
          Err(err) => return Err(err)
        }
        filter = Some(combine_filter(filter, expr))
      }
      _ =>
        if stage_idx == 0 {
          let expr = match stream.parse_or() {
            Ok(e) => e
            Err(err) => return Err(err)
          }
          filter = Some(combine_filter(filter, expr))
        } else {
          return parse_err(
            tok.span,
            "expected pipeline stage (group, top, sort, limit, or filter), got \{token_kind_label(tok.kind)}",
          )
        }
    }
    stage_idx += 1
    let sep = stream.peek()
    if sep.kind is Pipe {
      ignore(stream.advance())
      let after_pipe = stream.peek()
      if after_pipe.kind is Eof {
        return parse_err(
          after_pipe.span,
          "expected pipeline stage after '|', got end of input",
        )
      }
    } else if sep.kind is Eof {
      break
    } else {
      return parse_err(
        sep.span,
        "expected '|' or end of input, got \{token_kind_label(sep.kind)}",
      )
    }
  }
  Ok({ filter, group_by, top_n, sort_metric, sort_order, })
}
