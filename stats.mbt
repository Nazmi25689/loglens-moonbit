///|
/// Aggregated statistics over a whole log file.
///
/// A `pub struct` exposes its fields read-only by default, so an embedder can
/// build its own report instead of parsing ours; only construction stays
/// package-private.
#derive(Debug)
pub struct Stats {
  total : Int32
  malformed : Int32
  total_bytes : Int64
  /// Responses with status >= 400 (4xx and 5xx together).
  error_count : Int32
  /// Responses with status 404, as goaccess reports it.
  not_found : Int32
  /// Responses whose path carries a static-asset extension.
  static_requests : Int32
  unique_ips : Int32
  unique_paths : Int32
  status_counts : Array[(String, Int32)]
  top_paths : Array[(String, Int32)]
  top_ips : Array[(String, Int32)]
  /// (hour, requests, errors 4xx+) per hour of day present in the log,
  /// sorted by hour. Lines without a parseable timestamp are excluded.
  hourly : Array[(Int32, Int32, Int32)]
  /// Malformed-line count per `LineIssue` label, sorted by count descending.
  issues : Array[(String, Int32)]
}

///|
fn bump(counts : Map[String, Int32], key : String) -> Unit {
  counts.set(key, counts.get_or_default(key, 0) + 1)
}

///|
/// Index of the last '.' in `text`, or -1.
fn last_dot(text : String) -> Int32 {
  let mut last = -1
  let mut i = 0
  while i < text.length() {
    match text.get_char(i) {
      Some(c) => if c == '.' { last = i }
      None => break
    }
    i += 1
  }
  last
}

///|
/// Drop a query string so `/app.css?v=3` is still recognised as static.
fn strip_query(path : String) -> String {
  match path.find("?") {
    Some(index) => path[:index].to_owned()
    None => path
  }
}

///|
/// Static-asset classification by extension.
///
/// This is a deliberate subset of goaccess's MIME table; the missing entries
/// are listed in `docs/conformance.md`. Keeping it a pure function with no
/// I/O makes it the single replaceable boundary for MIME classification.
pub fn is_static_path(path : String) -> Bool {
  let clean = strip_query(path)
  let dot = last_dot(clean)
  if dot < 0 || dot + 1 >= clean.length() {
    return false
  }
  let ext = clean[dot + 1:].to_owned().to_lower()
  match ext {
    "css" | "js" | "mjs" | "map" => true
    "png" | "jpg" | "jpeg" | "gif" | "webp" | "avif" | "svg" | "ico" | "bmp" =>
      true
    "woff" | "woff2" | "ttf" | "otf" | "eot" => true
    "mp3" | "mp4" | "webm" | "ogg" | "wav" | "m4a" => true
    "pdf" | "zip" | "gz" | "txt" | "csv" => true
    _ => false
  }
}

///|
/// Sort by count descending, then key ascending for deterministic output,
/// and keep at most `limit` rows (`limit <= 0` keeps everything).
fn ranked(counts : Map[String, Int32], limit : Int32) -> Array[(String, Int32)] {
  let rows = counts.to_array()
  rows.sort_by(fn(a, b) {
    if a.1 == b.1 {
      a.0.lexical_compare(b.0)
    } else {
      b.1 - a.1
    }
  })
  let keep = limit.to_int()
  if keep > 0 && rows.length() > keep {
    rows[:keep].to_owned()
  } else {
    rows
  }
}

///|
/// Analyze log file content. Blank lines are skipped, malformed lines are
/// counted separately (with a per-reason breakdown) and excluded from every
/// other statistic.
pub fn analyze_with(
  content : String,
  format : LogFormat,
  top_n : Int32,
) -> Stats {
  let status_counts : Map[String, Int32] = Map([])
  let path_counts : Map[String, Int32] = Map([])
  let ip_counts : Map[String, Int32] = Map([])
  let hour_counts : Map[Int32, (Int32, Int32)] = Map([])
  let issue_counts : Map[String, Int32] = Map([])
  let mut total = 0
  let mut malformed = 0
  let mut total_bytes : Int64 = 0L
  let mut error_count = 0
  let mut not_found = 0
  let mut static_requests = 0
  for raw in content.split("\n") {
    match classify_line_as(raw.to_owned(), format) {
      Parsed(entry) => {
        total += 1
        total_bytes = total_bytes + entry.bytes
        if entry.status >= 400 {
          error_count += 1
        }
        if entry.status == 404 {
          not_found += 1
        }
        if is_static_path(entry.path) {
          static_requests += 1
        }
        if entry.hour is Some(hour) {
          let (requests, errors) = hour_counts.get_or_default(hour, (0, 0))
          let error_inc = if entry.status >= 400 { 1 } else { 0 }
          hour_counts.set(hour, (requests + 1, errors + error_inc))
        }
        bump(status_counts, entry.status.to_string())
        bump(path_counts, entry.path)
        bump(ip_counts, entry.ip)
      }
      Blank => ()
      Malformed(issue) => {
        malformed += 1
        bump(issue_counts, issue_label(issue))
      }
    }
  }
  let hourly : Array[(Int32, Int32, Int32)] = []
  for hour in 0..<24 {
    match hour_counts.get(hour) {
      Some((requests, errors)) => hourly.push((hour, requests, errors))
      None => ()
    }
  }
  {
    total,
    malformed,
    total_bytes,
    error_count,
    not_found,
    static_requests,
    unique_ips: ip_counts.length(),
    unique_paths: path_counts.length(),
    status_counts: ranked(status_counts, 0),
    top_paths: ranked(path_counts, top_n),
    top_ips: ranked(ip_counts, top_n),
    hourly,
    issues: ranked(issue_counts, 0),
  }
}

///|
/// Analyze Common Log Format content (the historical entry point).
pub fn analyze(content : String, top_n : Int32) -> Stats {
  analyze_with(content, Clf, top_n)
}
