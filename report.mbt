///|
fn percent(count : Int32, total : Int32) -> String {
  if total == 0 {
    return "0.0%"
  }
  let tenths = count * 1000 / total
  "\{tenths / 10}.\{tenths % 10}%"
}

///|
fn append_rows(
  lines : Array[String],
  title : String,
  rows : Array[(String, Int32)],
  total : Int32,
) -> Unit {
  lines.push("")
  lines.push(title)
  if rows.length() == 0 {
    lines.push("  (none)")
  }
  for row in rows {
    lines.push("  \{row.0}  \{row.1}  (\{percent(row.1, total)})")
  }
}

///|
/// Human-readable report: totals, traffic, hourly counts, status distribution,
/// top paths and top source IPs.
pub fn text_report(stats : Stats) -> String {
  let lines : Array[String] = []
  lines.push("loglens report")
  lines.push("==============")
  lines.push("requests:      \{stats.total}")
  lines.push("malformed:     \{stats.malformed}")
  lines.push("unique IPs:    \{stats.unique_ips}")
  lines.push("unique paths:  \{stats.unique_paths}")
  lines.push(
    "errors (4xx+): \{stats.error_count} (\{percent(stats.error_count, stats.total)})",
  )
  lines.push("traffic bytes: \{stats.total_bytes}")
  let average : Int64 = if stats.total == 0 {
    0L
  } else {
    stats.total_bytes / stats.total.to_int64()
  }
  lines.push("avg bytes/req: \{average}")
  lines.push("")
  lines.push("hourly (hour requests errors):")
  if stats.hourly.length() == 0 {
    lines.push("  (none)")
  }
  for row in stats.hourly {
    let hour = if row.0 < 10 { "0\{row.0}" } else { "\{row.0}" }
    lines.push("  \{hour}:00  \{row.1}  \{row.2}")
  }
  append_rows(lines, "status distribution:", stats.status_counts, stats.total)
  append_rows(lines, "top paths:", stats.top_paths, stats.total)
  append_rows(lines, "top source IPs:", stats.top_ips, stats.total)
  let mut out = ""
  for i in 0..<lines.length() {
    if i > 0 {
      out = out + "\n"
    }
    out = out + lines[i]
  }
  out
}
