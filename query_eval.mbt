///|
priv enum CompiledFilter {
  CmpNum(QueryField, CompareOp, Int64)
  CmpStr(QueryField, CompareOp, String)
  CmpRegex(QueryField, CompiledRegex, Bool) // (field, regex, negate)
  InNums(QueryField, Array[Int64])
  InStrs(QueryField, Array[String])
  CAnd(CompiledFilter, CompiledFilter)
  COr(CompiledFilter, CompiledFilter)
  CNot(CompiledFilter)
  CTrue
}

///|
fn compile_filter(expr : FilterExpr) -> CompiledFilter {
  match expr {
    And(a, b) => CAnd(compile_filter(a), compile_filter(b))
    Or(a, b) => COr(compile_filter(a), compile_filter(b))
    Not(a) => CNot(compile_filter(a))
    Compare(field, Match, StrVal(pat)) =>
      match compile_regex(pat) {
        Ok(re) => CmpRegex(field, re, false)
        Err(_) => CNot(CTrue)
      }
    Compare(field, NotMatch, StrVal(pat)) =>
      match compile_regex(pat) {
        Ok(re) => CmpRegex(field, re, true)
        Err(_) => CNot(CTrue)
      }
    Compare(field, op, IntVal(v)) => CmpNum(field, op, v)
    Compare(field, op, StrVal(s)) => CmpStr(field, op, s)
    InList(field, values) =>
      if is_numeric_field(field) {
        let nums : Array[Int64] = []
        for val in values {
          match val {
            IntVal(v) => nums.push(v)
            StrVal(_) => ()
          }
        }
        InNums(field, nums)
      } else {
        let strs : Array[String] = []
        for val in values {
          match val {
            StrVal(s) => strs.push(s)
            IntVal(_) => ()
          }
        }
        InStrs(field, strs)
      }
  }
}

///|
fn entry_numeric_field(entry : LogEntry, field : QueryField) -> Int64? {
  match field {
    Status => Some(entry.status.to_int64())
    Bytes => Some(entry.bytes)
    Hour =>
      match entry.hour {
        Some(h) => Some(h.to_int64())
        None => None
      }
    _ => None
  }
}

///|
fn entry_string_field(entry : LogEntry, field : QueryField) -> String {
  match field {
    Host => entry.ip
    Path => entry.path
    Method => entry.http_method
    Protocol => entry.protocol
    Status => entry.status.to_string()
    Bytes => entry.bytes.to_string()
    Hour =>
      match entry.hour {
        Some(h) => h.to_string()
        None => "-"
      }
  }
}

///|
fn eval_compiled_filter(cf : CompiledFilter, entry : LogEntry) -> Bool {
  match cf {
    CTrue => true
    CNot(inner) => !eval_compiled_filter(inner, entry)
    CAnd(a, b) =>
      eval_compiled_filter(a, entry) && eval_compiled_filter(b, entry)
    COr(a, b) =>
      eval_compiled_filter(a, entry) || eval_compiled_filter(b, entry)
    CmpNum(field, op, rhs) =>
      match entry_numeric_field(entry, field) {
        Some(lhs) => match_numeric_op(lhs, op, rhs)
        None => false
      }
    CmpStr(field, op, rhs) => {
      let lhs = entry_string_field(entry, field)
      match op {
        Eq => lhs == rhs
        Ne => lhs != rhs
        _ => false
      }
    }
    CmpRegex(field, re, negate) => {
      let lhs = entry_string_field(entry, field)
      let matched = regex_is_match(re, lhs)
      if negate {
        !matched
      } else {
        matched
      }
    }
    InNums(field, nums) =>
      match entry_numeric_field(entry, field) {
        Some(lhs) => nums.contains(lhs)
        None => false
      }
    InStrs(field, strs) => {
      let lhs = entry_string_field(entry, field)
      strs.contains(lhs)
    }
  }
}

///|
priv struct GroupAcc {
  keys : Array[String]
  mut requests : Int32
  mut bytes : Int64
  mut errors : Int32
  mut not_found : Int32
}

///|
fn group_metric_value(acc : GroupAcc, metric : QueryMetric) -> Int64 {
  match metric {
    Requests => acc.requests.to_int64()
    Bytes => acc.bytes
    Errors => acc.errors.to_int64()
    ErrorRateBps =>
      if acc.requests == 0 {
        0L
      } else {
        acc.errors.to_int64() * 10000L / acc.requests.to_int64()
      }
    AvgBytes =>
      if acc.requests == 0 {
        0L
      } else {
        acc.bytes / acc.requests.to_int64()
      }
    NotFound => acc.not_found.to_int64()
  }
}

///|
fn compare_string_arrays(a : Array[String], b : Array[String]) -> Int32 {
  let len = if a.length() < b.length() { a.length() } else { b.length() }
  for i in 0..<len {
    let cmp = a[i].lexical_compare(b[i])
    if cmp != 0 {
      return cmp
    }
  }
  a.length().compare(b.length())
}

///|
fn format_group_key(entry : LogEntry, field : QueryField) -> String {
  match field {
    Hour =>
      match entry.hour {
        Some(h) => if h < 10 { "0\{h}" } else { h.to_string() }
        None => "-"
      }
    _ => entry_string_field(entry, field)
  }
}

///|
fn composite_key(keys : Array[String]) -> String {
  let sb = StringBuilder()
  for i, k in keys {
    if i > 0 {
      sb.write_char('\u0000')
    }
    sb.write_string(k)
  }
  sb.to_string()
}

///|
fn build_grouped_table(
  matched : Array[LogEntry],
  total_entries : Int32,
  malformed : Int32,
  plan : QueryPlan,
) -> QueryTable {
  let groups : Map[String, GroupAcc] = Map([])
  for entry in matched {
    let keys : Array[String] = []
    for field in plan.group_by {
      keys.push(format_group_key(entry, field))
    }
    let map_key = composite_key(keys)
    let err_inc = if entry.status >= 400 { 1 } else { 0 }
    let nf_inc = if entry.status == 404 { 1 } else { 0 }
    match groups.get(map_key) {
      Some(acc) => {
        acc.requests += 1
        acc.bytes = acc.bytes + entry.bytes
        acc.errors += err_inc
        acc.not_found += nf_inc
      }
      None =>
        groups.set(map_key, {
          keys,
          requests: 1,
          bytes: entry.bytes,
          errors: err_inc,
          not_found: nf_inc,
        })
    }
  }
  let list : Array[GroupAcc] = []
  for _, acc in groups {
    list.push(acc)
  }
  list.sort_by(fn(a, b) {
    let va = group_metric_value(a, plan.sort_metric)
    let vb = group_metric_value(b, plan.sort_metric)
    let primary = match plan.sort_order {
      Desc => vb.compare(va)
      Asc => va.compare(vb)
    }
    if primary != 0 {
      primary
    } else {
      compare_string_arrays(a.keys, b.keys)
    }
  })
  let limit = match plan.top_n {
    Some(n) => if n < list.length() { n } else { list.length() }
    None => list.length()
  }
  let columns : Array[String] = []
  for field in plan.group_by {
    columns.push(query_field_label(field))
  }
  columns.push("requests")
  columns.push("bytes")
  columns.push("errors")
  columns.push("error_rate_bps")
  columns.push("avg_bytes")
  columns.push("not_found")
  let rows : Array[Array[String]] = []
  for i in 0..<limit {
    let acc = list[i]
    let row : Array[String] = []
    for k in acc.keys {
      row.push(k)
    }
    row.push(acc.requests.to_string())
    row.push(acc.bytes.to_string())
    row.push(acc.errors.to_string())
    row.push(group_metric_value(acc, ErrorRateBps).to_string())
    row.push(group_metric_value(acc, AvgBytes).to_string())
    row.push(acc.not_found.to_string())
    rows.push(row)
  }
  {
    columns,
    rows,
    matched_entries: matched.length(),
    total_entries,
    malformed,
  }
}

///|
fn entry_metric_value(entry : LogEntry, metric : QueryMetric) -> Int64 {
  match metric {
    Requests => 1L
    Bytes | AvgBytes => entry.bytes
    Errors => if entry.status >= 400 { 1L } else { 0L }
    ErrorRateBps => if entry.status >= 400 { 10000L } else { 0L }
    NotFound => if entry.status == 404 { 1L } else { 0L }
  }
}

///|
fn build_ungrouped_table(
  matched : Array[LogEntry],
  total_entries : Int32,
  malformed : Int32,
  plan : QueryPlan,
) -> QueryTable {
  let ordered : Array[LogEntry] = []
  for e in matched {
    ordered.push(e)
  }
  if !(plan.sort_metric is Requests) || plan.sort_order is Asc {
    ordered.sort_by(fn(a, b) {
      let va = entry_metric_value(a, plan.sort_metric)
      let vb = entry_metric_value(b, plan.sort_metric)
      match plan.sort_order {
        Desc => vb.compare(va)
        Asc => va.compare(vb)
      }
    })
  }
  let limit = match plan.top_n {
    Some(n) => if n < ordered.length() { n } else { ordered.length() }
    None => ordered.length()
  }
  let columns = ["host", "method", "path", "status", "bytes", "hour"]
  let rows : Array[Array[String]] = []
  for i in 0..<limit {
    let e = ordered[i]
    let method_text = if e.http_method == "" { "-" } else { e.http_method }
    let hour_text = match e.hour {
      Some(h) => if h < 10 { "0\{h}" } else { h.to_string() }
      None => "-"
    }
    rows.push([
      e.ip,
      method_text,
      e.path,
      e.status.to_string(),
      e.bytes.to_string(),
      hour_text,
    ])
  }
  {
    columns,
    rows,
    matched_entries: matched.length(),
    total_entries,
    malformed,
  }
}

///|
fn finalize_query_table(
  matched : Array[LogEntry],
  total_entries : Int32,
  malformed : Int32,
  plan : QueryPlan,
) -> QueryTable {
  if plan.group_by.is_empty() {
    build_ungrouped_table(matched, total_entries, malformed, plan)
  } else {
    build_grouped_table(matched, total_entries, malformed, plan)
  }
}

///|
/// Evaluate `plan` over `index`, pushing filter predicates down into the index
/// when possible while verifying every candidate against the full filter AST.
pub fn eval_query_on_index(index : LogIndex, plan : QueryPlan) -> QueryTable {
  let matched : Array[LogEntry] = []
  match plan.filter {
    Some(expr) => {
      let cf = compile_filter(expr)
      match plan_index_candidates(index, expr) {
        Some(candidates) =>
          for idx in candidates {
            let entry = index.entries[idx]
            if eval_compiled_filter(cf, entry) {
              matched.push(entry)
            }
          }
        None =>
          for entry in index.entries {
            if eval_compiled_filter(cf, entry) {
              matched.push(entry)
            }
          }
      }
    }
    None =>
      for entry in index.entries {
        matched.push(entry)
      }
  }
  finalize_query_table(matched, index.entries.length(), index.malformed, plan)
}

///|
/// Evaluate `plan` by scanning all `entries` sequentially (reference path).
pub fn eval_query_full_scan(
  entries : Array[LogEntry],
  malformed : Int32,
  plan : QueryPlan,
) -> QueryTable {
  let matched : Array[LogEntry] = []
  match plan.filter {
    Some(expr) => {
      let cf = compile_filter(expr)
      for entry in entries {
        if eval_compiled_filter(cf, entry) {
          matched.push(entry)
        }
      }
    }
    None =>
      for entry in entries {
        matched.push(entry)
      }
  }
  finalize_query_table(matched, entries.length(), malformed, plan)
}

///|
/// Parse and execute `query` against raw log text with optional `format` and an
/// explicit posting-table memory budget (`max_index_bytes`).
pub fn run_query_with_limit(
  content : String,
  format : LogFormat?,
  query : String,
  max_index_bytes : Int64,
) -> Result[QueryTable, QueryError] {
  let plan = match parse_query(query) {
    Ok(p) => p
    Err(err) => return Err(err)
  }
  let index = build_log_index_from_text_with_limit(
    content, format, max_index_bytes,
  )
  Ok(eval_query_on_index(index, plan))
}

///|
/// Parse and execute `query` against raw log text using dialect auto-detection.
pub fn run_query(
  content : String,
  query : String,
) -> Result[QueryTable, QueryError] {
  run_query_with_limit(content, None, query, DEFAULT_MAX_INDEX_BYTES)
}

///|
/// Parse and execute `query` against raw log text with an explicit `LogFormat`.
pub fn run_query_with(
  content : String,
  format : LogFormat,
  query : String,
) -> Result[QueryTable, QueryError] {
  run_query_with_limit(content, Some(format), query, DEFAULT_MAX_INDEX_BYTES)
}

///|
fn pad_right(s : String, width : Int32) -> String {
  let sb = StringBuilder()
  sb.write_string(s)
  let mut rem = width - s.length()
  while rem > 0 {
    sb.write_char(' ')
    rem -= 1
  }
  sb.to_string()
}

///|
/// Format a `QueryTable` as an aligned human-readable ASCII table.
pub fn format_query_table(table : QueryTable) -> String {
  let col_count = table.columns.length()
  let widths = FixedArray::make(col_count, 0)
  for c in 0..<col_count {
    widths[c] = table.columns[c].length()
  }
  for row in table.rows {
    for c in 0..<col_count {
      if row[c].length() > widths[c] {
        widths[c] = row[c].length()
      }
    }
  }
  let out = StringBuilder()
  for c in 0..<col_count {
    if c > 0 {
      out.write_string("  ")
    }
    out.write_string(pad_right(table.columns[c], widths[c]))
  }
  out.write_char('\n')
  for c in 0..<col_count {
    if c > 0 {
      out.write_string("  ")
    }
    for _ in 0..<widths[c] {
      out.write_char('-')
    }
  }
  for row in table.rows {
    out.write_char('\n')
    for c in 0..<col_count {
      if c > 0 {
        out.write_string("  ")
      }
      out.write_string(pad_right(row[c], widths[c]))
    }
  }
  out.write_string(
    "\n-- matched: \{table.matched_entries}/\{table.total_entries} (malformed: \{table.malformed}, rows: \{table.rows.length()})",
  )
  out.to_string()
}

///|
/// Render a `QueryTable` as a machine-readable JSON document (`@json`-escaped).
pub fn json_query_table(table : QueryTable) -> String {
  let out = StringBuilder()
  out.write_string("{\"columns\":[")
  for i, col in table.columns {
    if i > 0 {
      out.write_string(",")
    }
    out.write_string(@json.Json(col).stringify())
  }
  out.write_string("],\"rows\":[")
  for r_idx, row in table.rows {
    if r_idx > 0 {
      out.write_string(",")
    }
    out.write_string("{")
    for c_idx, col in table.columns {
      if c_idx > 0 {
        out.write_string(",")
      }
      out.write_string(@json.Json(col).stringify())
      out.write_string(":")
      out.write_string(@json.Json(row[c_idx]).stringify())
    }
    out.write_string("}")
  }
  out.write_string(
    "],\"matched\":\{table.matched_entries},\"total\":\{table.total_entries},\"malformed\":\{table.malformed},\"row_count\":\{table.rows.length()}}",
  )
  out.to_string()
}
