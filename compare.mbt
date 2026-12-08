///|
/// One row of the deployment comparison.
pub struct PathComparison {
  path : String
  before_requests : Int32
  before_errors : Int32
  after_requests : Int32
  after_errors : Int32
  /// Change in 5xx rate, in basis points (1/100 of a percent). None when the
  /// path has traffic on only one side, because there is no rate to change.
  change_bps : Int32?
}

///|
/// Result of comparing two logs: per-path rows plus how many malformed
/// (unparseable, non-blank) lines each side contained, so missing data is
/// visible instead of silently dropped.
pub struct Comparison {
  rows : Array[PathComparison]
  before_malformed : Int32
  after_malformed : Int32
}

///|
fn path_error_counts(content : String) -> (Map[String, (Int32, Int32)], Int32) {
  let counts : Map[String, (Int32, Int32)] = Map([])
  let mut malformed = 0
  for raw in content.split("\n") {
    match classify_line(raw.to_owned()) {
      Parsed(entry) => {
        // Group by endpoint: strip the query string so /api?id=1 and
        // /api?id=2 count as the same path.
        let path = strip_query(entry.path)
        let (requests, errors) = counts.get_or_default(path, (0, 0))
        let server_error = if entry.status >= 500 && entry.status < 600 {
          1
        } else {
          0
        }
        counts.set(path, (requests + 1, errors + server_error))
      }
      Blank => ()
      Malformed(_) => malformed += 1
    }
  }
  (counts, malformed)
}

///|
/// 5xx rate in basis points, truncated.
fn rate_bps(errors : Int32, requests : Int32) -> Int32 {
  (errors.to_int64() * 10000L / requests.to_int64()).to_int()
}

///|
/// Compare paths (query strings stripped). Rows with traffic on both sides
/// are ranked by the change in 5xx rate, largest increase first; one-sided
/// paths follow, ordered by path.
pub fn compare_logs(
  before : String,
  after : String,
  top_n : Int32,
) -> Comparison {
  let (previous, before_malformed) = path_error_counts(before)
  let (current, after_malformed) = path_error_counts(after)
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
    // A comparable rate change can never be smaller than -10000 bps, so
    // -10001 is a safe "sort last" sentinel for one-sided paths.
    let left = a.change_bps.unwrap_or(-10001)
    let right = b.change_bps.unwrap_or(-10001)
    if left == right {
      a.path.lexical_compare(b.path)
    } else {
      right - left
    }
  })
  let keep = top_n.to_int()
  let kept = if keep > 0 && rows.length() > keep {
    rows[:keep].to_owned()
  } else {
    rows
  }
  { rows: kept, before_malformed, after_malformed, }
}

///|
pub fn text_comparison(comparison : Comparison) -> String {
  let out = StringBuilder()
  out.write_string("loglens 5xx comparison (errors/requests)\n")
  out.write_string(
    "malformed lines: before=\{comparison.before_malformed} after=\{comparison.after_malformed}\n",
  )
  out.write_string("path\tbefore\tafter\tchange (bps)")
  for row in comparison.rows {
    let change = match row.change_bps {
      Some(value) => value.to_string()
      None => "n/a"
    }
    out.write_string(
      "\n\{row.path}\t\{row.before_errors}/\{row.before_requests}\t\{row.after_errors}/\{row.after_requests}\t\{change}",
    )
  }
  out.to_string()
}

///|
/// JSON comparison output is a top-level array of per-path rows, followed by
/// one trailing summary element carrying the per-side malformed-line counts.
/// The summary is always present, even when there are no path rows, so
/// consumers can rely on `.[-1]`.
pub fn json_comparison(comparison : Comparison) -> String {
  let out = StringBuilder()
  out.write_string("[")
  for i, row in comparison.rows {
    if i > 0 {
      out.write_string(",")
    }
    let change = match row.change_bps {
      Some(value) => value.to_string()
      None => "null"
    }
    out.write_string(
      "{\"path\":\"\{json_escape(row.path)}\",\"before_requests\":\{row.before_requests},\"before_errors\":\{row.before_errors},\"after_requests\":\{row.after_requests},\"after_errors\":\{row.after_errors},\"change_bps\":\{change}}",
    )
  }
  if comparison.rows.length() > 0 {
    out.write_string(",")
  }
  out.write_string(
    "{\"summary\":true,\"before_malformed\":\{comparison.before_malformed},\"after_malformed\":\{comparison.after_malformed}}\n",
  )
  // The comparison document ends without a trailing newline.
  let text = out.to_string()
  text[:text.length() - 1].to_owned()
}
