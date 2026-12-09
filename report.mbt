///|
/// Percentage with one decimal, truncated towards zero.
///
/// The multiplication happens in Int64 on purpose: `count * 1000` fits Int32
/// only up to ~2.1M, and a 2 GiB access log reaches that. The old Int32 form
/// printed `-99.-9%` at 2,147,484 requests.
fn percent(count : Int32, total : Int32) -> String {
  if total <= 0 {
    return "0.0%"
  }
  let tenths = count.to_int64() * 1000L / total.to_int64()
  "\{tenths / 10L}.\{tenths % 10L}%"
}

///|
fn append_rows(
  out : StringBuilder,
  title : String,
  rows : Array[(String, Int32)],
  total : Int32,
) -> Unit {
  out.write_string("\n")
  out.write_string(title)
  out.write_string("\n")
  if rows.length() == 0 {
    out.write_string("  (none)\n")
  }
  for row in rows {
    out.write_string("  \{row.0}  \{row.1}  (\{percent(row.1, total)})\n")
  }
}

///|
/// Human-readable report: totals, traffic, hourly counts, status
/// distribution, top paths, top source IPs, and malformed-line diagnostics.
pub fn text_report(stats : Stats) -> String {
  let out = StringBuilder()
  out.write_string("loglens report\n")
  out.write_string("==============\n")
  out.write_string("requests:        \{stats.total}\n")
  out.write_string("malformed:       \{stats.malformed}\n")
  out.write_string("unique IPs:      \{stats.unique_ips}\n")
  out.write_string("unique paths:    \{stats.unique_paths}\n")
  out.write_string(
    "errors (4xx+):   \{stats.error_count} (\{percent(stats.error_count, stats.total)})\n",
  )
  out.write_string("not found (404): \{stats.not_found}\n")
  out.write_string("static requests: \{stats.static_requests}\n")
  out.write_string("traffic bytes:   \{stats.total_bytes}\n")
  let average : Int64 = if stats.total == 0 {
    0L
  } else {
    stats.total_bytes / stats.total.to_int64()
  }
  out.write_string("avg bytes/req:   \{average}\n")
  out.write_string("\nhourly (hour requests errors):\n")
  if stats.hourly.length() == 0 {
    out.write_string("  (none)\n")
  }
  for row in stats.hourly {
    let hour = if row.0 < 10 { "0\{row.0}" } else { "\{row.0}" }
    out.write_string("  \{hour}:00  \{row.1}  \{row.2}\n")
  }
  append_rows(out, "status distribution:", stats.status_counts, stats.total)
  append_rows(out, "top paths:", stats.top_paths, stats.total)
  append_rows(out, "top source IPs:", stats.top_ips, stats.total)
  if stats.method_counts.length() > 0 {
    append_rows(out, "methods:", stats.method_counts, stats.total)
  }
  if stats.referrer_counts.length() > 0 {
    append_rows(out, "top referers:", stats.referrer_counts, stats.total)
  }
  if stats.agent_counts.length() > 0 {
    append_rows(out, "top user agents:", stats.agent_counts, stats.total)
  }
  if stats.issues.length() > 0 {
    out.write_string("\nmalformed by reason:\n")
    for row in stats.issues {
      out.write_string("  \{row.0}  \{row.1}\n")
    }
  }
  // Drop the trailing newline so the report ends exactly at the last line.
  let text = out.to_string()
  let end = if text.has_suffix("\n") {
    text.length() - 1
  } else {
    text.length()
  }
  text[:end].to_owned()
}
