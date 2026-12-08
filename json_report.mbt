///|
fn json_escape(text : String) -> String {
  text
  .replace_all(old="\\", new="\\\\")
  .replace_all(old="\"", new="\\\"")
  .replace_all(old="\n", new="\\n")
  .replace_all(old="\r", new="\\r")
  .replace_all(old="\t", new="\\t")
}

///|
fn json_rows(rows : Array[(String, Int32)]) -> String {
  let mut out = "["
  for i in 0..<rows.length() {
    if i > 0 {
      out = out + ","
    }
    out = out + "{\"key\":\"\{json_escape(rows[i].0)}\",\"count\":\{rows[i].1}}"
  }
  out + "]"
}

///|
fn json_hourly(rows : Array[(Int32, Int32, Int32)]) -> String {
  let mut out = "["
  for i in 0..<rows.length() {
    if i > 0 {
      out = out + ","
    }
    out = out +
      "{\"hour\":\{rows[i].0},\"requests\":\{rows[i].1},\"errors\":\{rows[i].2}}"
  }
  out + "]"
}

///|
/// Machine-readable report with the same fields as the text report.
pub fn json_report(stats : Stats) -> String {
  let average : Int64 = if stats.total == 0 {
    0L
  } else {
    stats.total_bytes / stats.total.to_int64()
  }
  "{\"total\":\{stats.total},\"malformed\":\{stats.malformed},\"unique_ips\":\{stats.unique_ips},\"unique_paths\":\{stats.unique_paths},\"error_count\":\{stats.error_count},\"total_bytes\":\{stats.total_bytes},\"avg_bytes_per_request\":\{average},\"hourly\":\{json_hourly(stats.hourly)},\"status_counts\":\{json_rows(stats.status_counts)},\"top_paths\":\{json_rows(stats.top_paths)},\"top_ips\":\{json_rows(stats.top_ips)}}"
}
