///|
/// Default memory cap for inverted posting tables in `LogIndex` (64 MiB).
pub const DEFAULT_MAX_INDEX_BYTES : Int64 = 67108864L

///|
/// In-memory inverted/bucketed index over parsed `LogEntry` records, enabling
/// predicate pushdown for `status`, `hour`, `host`, `method`, and `path` prefix.
/// When posting tables exceed `max_index_bytes` (or `max_index_bytes == 0`),
/// postings are cleared and queries fall back to sequential scan.
pub struct LogIndex {
  entries : Array[LogEntry]
  malformed : Int32
  max_index_bytes : Int64
  estimated_bytes : Int64
  degraded : Bool
  by_hour : Map[Int32, Array[Int32]]
  by_status : Map[Int32, Array[Int32]]
  by_status_class : Map[Int32, Array[Int32]]
  by_host : Map[String, Array[Int32]]
  by_method : Map[String, Array[Int32]]
  by_path_prefix : Map[String, Array[Int32]]
}

///|
fn extract_path_prefix(path : String) -> String? {
  if !path.has_prefix("/") {
    return None
  }
  let sb = StringBuilder()
  let mut idx = 0
  for ch in path {
    if idx > 0 && (ch == '/' || ch == '?') {
      break
    }
    sb.write_char(ch)
    idx += 1
  }
  let seg = sb.to_string()
  if seg.length() > 0 {
    Some(seg)
  } else {
    None
  }
}

///|
fn[K : Eq + Hash] push_posting_counted(
  map : Map[K, Array[Int32]],
  key : K,
  idx : Int32,
  key_bytes : Int64,
) -> Int64 {
  match map.get(key) {
    Some(arr) => {
      arr.push(idx)
      4L
    }
    None => {
      map.set(key, [idx])
      32L + key_bytes + 4L
    }
  }
}

///|
/// Build a `LogIndex` from `entries` with an explicit memory budget (in bytes)
/// for posting tables. Negative values clamp to `0L`, which disables posting
/// construction and forces sequential scan fallback.
pub fn build_log_index_with_limit(
  entries : Array[LogEntry],
  max_index_bytes : Int64,
  malformed~ : Int32 = 0,
) -> LogIndex {
  let limit = if max_index_bytes < 0L { 0L } else { max_index_bytes }
  let mut by_hour : Map[Int32, Array[Int32]] = Map([])
  let mut by_status : Map[Int32, Array[Int32]] = Map([])
  let mut by_status_class : Map[Int32, Array[Int32]] = Map([])
  let mut by_host : Map[String, Array[Int32]] = Map([])
  let mut by_method : Map[String, Array[Int32]] = Map([])
  let mut by_path_prefix : Map[String, Array[Int32]] = Map([])
  if limit == 0L {
    return {
      entries,
      malformed,
      max_index_bytes: 0L,
      estimated_bytes: 0L,
      degraded: true,
      by_hour,
      by_status,
      by_status_class,
      by_host,
      by_method,
      by_path_prefix,
    }
  }
  let mut est = 0L
  let mut degraded = false
  for i, entry in entries {
    if entry.hour is Some(h) {
      est += push_posting_counted(by_hour, h, i, 8L)
    }
    est += push_posting_counted(by_status, entry.status, i, 8L)
    est += push_posting_counted(by_status_class, entry.status / 100, i, 8L)
    est += push_posting_counted(
      by_host,
      entry.ip,
      i,
      entry.ip.length().to_int64() * 2L,
    )
    if entry.http_method != "" {
      est += push_posting_counted(
        by_method,
        entry.http_method,
        i,
        entry.http_method.length().to_int64() * 2L,
      )
    }
    match extract_path_prefix(entry.path) {
      Some(prefix) =>
        est += push_posting_counted(
          by_path_prefix,
          prefix,
          i,
          prefix.length().to_int64() * 2L,
        )
      None => ()
    }
    if est > limit {
      degraded = true
      by_hour = Map([])
      by_status = Map([])
      by_status_class = Map([])
      by_host = Map([])
      by_method = Map([])
      by_path_prefix = Map([])
      est = 0L
      break
    }
  }
  {
    entries,
    malformed,
    max_index_bytes: limit,
    estimated_bytes: est,
    degraded,
    by_hour,
    by_status,
    by_status_class,
    by_host,
    by_method,
    by_path_prefix,
  }
}

///|
/// Build a `LogIndex` from an existing array of `LogEntry` values using
/// `DEFAULT_MAX_INDEX_BYTES`.
pub fn build_log_index(
  entries : Array[LogEntry],
  malformed~ : Int32 = 0,
) -> LogIndex {
  build_log_index_with_limit(entries, DEFAULT_MAX_INDEX_BYTES, malformed~)
}

///|
/// Parse `content` (with optional explicit dialect) and index all entries with
/// an explicit posting-table memory budget in bytes.
pub fn build_log_index_from_text_with_limit(
  content : String,
  format : LogFormat?,
  max_index_bytes : Int64,
) -> LogIndex {
  let resolved = match format {
    Some(f) => f
    None => detect_format(content)
  }
  let entries : Array[LogEntry] = []
  let mut malformed = 0
  let record_buf = StringBuilder()
  let mut has_record = false
  for raw in content.split("\n") {
    let line = raw.to_owned()
    match resolved {
      NginxError => {
        let trimmed = line.trim().to_owned()
        if trimmed.length() == 0 {
          if has_record {
            match classify_nginx_error_line(record_buf.to_string()) {
              Parsed(e) => entries.push(e)
              Malformed(_) => malformed += 1
              Blank => ()
            }
            record_buf.reset()
            has_record = false
          }
          continue
        }
        if is_nginx_error_start(trimmed) {
          if has_record {
            match classify_nginx_error_line(record_buf.to_string()) {
              Parsed(e) => entries.push(e)
              Malformed(_) => malformed += 1
              Blank => ()
            }
            record_buf.reset()
          }
          record_buf.write_string(trimmed)
          has_record = true
        } else if has_record {
          record_buf.write_string(" ")
          record_buf.write_string(trimmed)
        } else {
          match classify_nginx_error_line(trimmed) {
            Parsed(e) => entries.push(e)
            Malformed(_) => malformed += 1
            Blank => ()
          }
        }
      }
      _ =>
        match classify_line_as(line, resolved) {
          Parsed(e) => entries.push(e)
          Malformed(_) => malformed += 1
          Blank => ()
        }
    }
  }
  if has_record {
    match classify_nginx_error_line(record_buf.to_string()) {
      Parsed(e) => entries.push(e)
      Malformed(_) => malformed += 1
      Blank => ()
    }
  }
  build_log_index_with_limit(entries, max_index_bytes, malformed~)
}

///|
/// Parse `content` (with optional explicit dialect) and index all entries using
/// `DEFAULT_MAX_INDEX_BYTES`.
pub fn build_log_index_from_text(
  content : String,
  format : LogFormat?,
) -> LogIndex {
  build_log_index_from_text_with_limit(content, format, DEFAULT_MAX_INDEX_BYTES)
}

///|
fn intersect_sorted(a : Array[Int32], b : Array[Int32]) -> Array[Int32] {
  let out : Array[Int32] = []
  let mut i = 0
  let mut j = 0
  while i < a.length() && j < b.length() {
    let va = a[i]
    let vb = b[j]
    if va == vb {
      out.push(va)
      i += 1
      j += 1
    } else if va < vb {
      i += 1
    } else {
      j += 1
    }
  }
  out
}

///|
fn union_sorted(a : Array[Int32], b : Array[Int32]) -> Array[Int32] {
  let out : Array[Int32] = []
  let mut i = 0
  let mut j = 0
  while i < a.length() && j < b.length() {
    let va = a[i]
    let vb = b[j]
    if va == vb {
      out.push(va)
      i += 1
      j += 1
    } else if va < vb {
      out.push(va)
      i += 1
    } else {
      out.push(vb)
      j += 1
    }
  }
  while i < a.length() {
    out.push(a[i])
    i += 1
  }
  while j < b.length() {
    out.push(b[j])
    j += 1
  }
  out
}

///|
fn match_numeric_op(lhs : Int64, op : CompareOp, rhs : Int64) -> Bool {
  match op {
    Eq => lhs == rhs
    Ne => lhs != rhs
    Lt => lhs < rhs
    Le => lhs <= rhs
    Gt => lhs > rhs
    Ge => lhs >= rhs
    Match | NotMatch => false
  }
}

///|
fn anchored_prefix_from_regex(pattern : String) -> String? {
  if !pattern.has_prefix("^/") {
    return None
  }
  let sb = StringBuilder()
  sb.write_char('/')
  let mut idx = 0
  for ch in pattern {
    if idx < 2 {
      idx += 1
      continue
    }
    if ch == '/' ||
      ch == '?' ||
      ch == '*' ||
      ch == '+' ||
      ch == '.' ||
      ch == '[' ||
      ch == '(' ||
      ch == '|' ||
      ch == '\\' ||
      ch == '$' {
      break
    }
    sb.write_char(ch)
    idx += 1
  }
  let seg = sb.to_string()
  if seg.length() > 1 {
    Some(seg)
  } else {
    None
  }
}

///|
fn candidates_for_compare(
  index : LogIndex,
  field : QueryField,
  op : CompareOp,
  value : QueryValue,
) -> Array[Int32]? {
  match (field, op, value) {
    (Status, Eq, IntVal(v)) =>
      if v >= -2147483648L && v <= 2147483647L {
        Some(index.by_status.get_or_default(v.to_int(), []))
      } else {
        Some([])
      }
    (Status, Lt | Le | Gt | Ge, IntVal(v)) => {
      let mut acc : Array[Int32] = []
      for code, posting in index.by_status {
        if match_numeric_op(code.to_int64(), op, v) {
          acc = union_sorted(acc, posting)
        }
      }
      Some(acc)
    }
    (Hour, Eq, IntVal(v)) =>
      if v >= 0L && v <= 23L {
        Some(index.by_hour.get_or_default(v.to_int(), []))
      } else {
        Some([])
      }
    (Hour, Lt | Le | Gt | Ge, IntVal(v)) => {
      let mut acc : Array[Int32] = []
      for h, posting in index.by_hour {
        if match_numeric_op(h.to_int64(), op, v) {
          acc = union_sorted(acc, posting)
        }
      }
      Some(acc)
    }
    (Host, Eq, StrVal(ip)) => Some(index.by_host.get_or_default(ip, []))
    (Method, Eq, StrVal(m)) => Some(index.by_method.get_or_default(m, []))
    (Path, Eq, StrVal(p)) =>
      match extract_path_prefix(p) {
        Some(prefix) => Some(index.by_path_prefix.get_or_default(prefix, []))
        None => None
      }
    (Path, Match, StrVal(pat)) =>
      match anchored_prefix_from_regex(pat) {
        Some(prefix) => Some(index.by_path_prefix.get_or_default(prefix, []))
        None => None
      }
    _ => None
  }
}

///|
/// Push down filter predicates into `LogIndex` to obtain a sorted, duplicate-free
/// candidate list of entry indices (or `None` when a full scan is required).
pub fn plan_index_candidates(
  index : LogIndex,
  filter : FilterExpr,
) -> Array[Int32]? {
  if index.degraded {
    return None
  }
  match filter {
    Not(_) => None
    Compare(field, op, val) => candidates_for_compare(index, field, op, val)
    InList(field, values) => {
      let mut acc : Array[Int32] = []
      for v in values {
        match candidates_for_compare(index, field, Eq, v) {
          Some(c) => acc = union_sorted(acc, c)
          None => return None
        }
      }
      Some(acc)
    }
    And(left, right) =>
      match
        (
          plan_index_candidates(index, left),
          plan_index_candidates(index, right),
        ) {
        (Some(a), Some(b)) => Some(intersect_sorted(a, b))
        (Some(a), None) => Some(a)
        (None, Some(b)) => Some(b)
        (None, None) => None
      }
    Or(left, right) =>
      match
        (
          plan_index_candidates(index, left),
          plan_index_candidates(index, right),
        ) {
        (Some(a), Some(b)) => Some(union_sorted(a, b))
        _ => None
      }
  }
}
