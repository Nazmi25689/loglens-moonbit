///|
pub struct PathComparison {
  path : String
  before_requests : Int32
  before_errors : Int32
  after_requests : Int32
  after_errors : Int32
  change_bps : Int32?
}

///|
fn path_error_counts(content : String) -> Map[String, (Int32, Int32)] {
  let counts : Map[String, (Int32, Int32)] = Map([])
  for raw in content.split("\n") {
    if parse_line(raw.to_owned()) is Some(entry) {
      let (requests, errors) = counts.get_or_default(entry.path, (0, 0))
      let server_error = if entry.status >= 500 && entry.status < 600 {
        1
      } else {
        0
      }
      counts.set(entry.path, (requests + 1, errors + server_error))
    }
  }
  counts
}

///|
fn rate_bps(errors : Int32, requests : Int32) -> Int32 {
  (errors.to_int64() * 10000L / requests.to_int64()).to_int()
}

///|
/// Compare exact paths and put paths observed in both logs first.
pub fn compare_logs(
  before : String,
  after : String,
  top_n : Int32,
) -> Array[PathComparison] {
  let previous = path_error_counts(before)
  let current = path_error_counts(after)
  let paths : Map[String, Unit] = Map([])
  for row in previous.to_array() {
    paths.set(row.0, ())
  }
  for row in current.to_array() {
    paths.set(row.0, ())
  }
  let rows : Array[PathComparison] = []
  for row in paths.to_array() {
    let path = row.0
    let (before_requests, before_errors) = previous.get_or_default(path, (0, 0))
    let (after_requests, after_errors) = current.get_or_default(path, (0, 0))
    let change_bps = if before_requests == 0 || after_requests == 0 {
      None
    } else {
      Some(
        rate_bps(after_errors, after_requests) -
        rate_bps(before_errors, before_requests),
      )
    }
    rows.push({
      path,
      before_requests,
      before_errors,
      after_requests,
      after_errors,
      change_bps,
    })
  }
  rows.sort_by(fn(a, b) {
    // A comparable rate change can never be smaller than -10000 bps.
    let left = a.change_bps.unwrap_or(-10001)
    let right = b.change_bps.unwrap_or(-10001)
    if left == right {
      a.path.lexical_compare(b.path)
    } else {
      right - left
    }
  })
  if top_n > 0 && rows.length() > top_n {
    rows[:top_n].to_owned()
  } else {
    rows
  }
}

///|
pub fn text_comparison(rows : Array[PathComparison]) -> String {
  let out = StringBuilder()
  out.write_string(
    "loglens 5xx comparison (errors/requests)\npath\tbefore\tafter\tchange (bps)",
  )
  for row in rows {
    let change = row.change_bps
      .map(fn(value) { value.to_string() })
      .unwrap_or("n/a")
    out.write_string(
      "\n\{row.path}\t\{row.before_errors}/\{row.before_requests}\t\{row.after_errors}/\{row.after_requests}\t\{change}",
    )
  }
  out.to_string()
}

///|
pub fn json_comparison(rows : Array[PathComparison]) -> String {
  let out = StringBuilder()
  out.write_string("[")
  for i, row in rows {
    if i > 0 {
      out.write_string(",")
    }
    let path = json_escape(row.path)
    let change = row.change_bps
      .map(fn(value) { value.to_string() })
      .unwrap_or("null")
    out.write_string(
      "{\"path\":\"\{path}\",\"before_requests\":\{row.before_requests},\"before_errors\":\{row.before_errors},\"after_requests\":\{row.after_requests},\"after_errors\":\{row.after_errors},\"change_bps\":\{change}}",
    )
  }
  out.write_string("]")
  out.to_string()
}
