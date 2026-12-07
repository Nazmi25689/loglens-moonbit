///|
/// Aggregated statistics over a whole log file.
#derive(Debug)
pub struct Stats {
  total : Int
  malformed : Int
  total_bytes : Int
  error_count : Int
  unique_ips : Int
  unique_paths : Int
  status_counts : Array[(String, Int)]
  top_paths : Array[(String, Int)]
  top_ips : Array[(String, Int)]
}

///|
fn bump(counts : Map[String, Int], key : String) -> Unit {
  counts.set(key, counts.get_or_default(key, 0) + 1)
}

///|
/// Sort by count descending, then key ascending for deterministic output,
/// and keep at most `limit` rows (limit <= 0 keeps everything).
fn sorted_counts(
  counts : Map[String, Int],
  limit : Int,
) -> Array[(String, Int)] {
  let rows = counts.to_array()
  for i in 1..<rows.length() {
    let mut j = i
    while j > 0 {
      let prev = rows[j - 1]
      let cur = rows[j]
      let swap = cur.1 > prev.1 || (cur.1 == prev.1 && cur.0 < prev.0)
      if !swap {
        break
      }
      rows[j - 1] = cur
      rows[j] = prev
      j = j - 1
    }
  }
  if limit <= 0 || rows.length() <= limit {
    rows
  } else {
    let trimmed : Array[(String, Int)] = []
    for i in 0..<limit {
      trimmed.push(rows[i])
    }
    trimmed
  }
}

///|
/// Analyze log file content. Blank lines are skipped, malformed lines are
/// counted separately and excluded from every other statistic.
pub fn analyze(content : String, top_n : Int) -> Stats {
  let status_counts : Map[String, Int] = Map([])
  let path_counts : Map[String, Int] = Map([])
  let ip_counts : Map[String, Int] = Map([])
  let mut total = 0
  let mut malformed = 0
  let mut total_bytes = 0
  let mut error_count = 0
  for raw in content.split("\n") {
    let line = raw.to_owned()
    if line.length() == 0 || line == "\r" {
      continue
    }
    match parse_line(line) {
      Some(entry) => {
        total = total + 1
        total_bytes = total_bytes + entry.bytes
        if entry.status >= 400 {
          error_count = error_count + 1
        }
        bump(status_counts, entry.status.to_string())
        bump(path_counts, entry.path)
        bump(ip_counts, entry.ip)
      }
      None => malformed = malformed + 1
    }
  }
  {
    total,
    malformed,
    total_bytes,
    error_count,
    unique_ips: ip_counts.length(),
    unique_paths: path_counts.length(),
    status_counts: sorted_counts(status_counts, 0),
    top_paths: sorted_counts(path_counts, top_n),
    top_ips: sorted_counts(ip_counts, top_n),
  }
}
