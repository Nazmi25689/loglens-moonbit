///|
/// Escape a string for a JSON string literal.
///
/// The escape set is delegated to the standard library: a log path is
/// attacker-controlled and may carry any byte in 0x00-0x1f, and the old
/// hand-written table only covered `\" \\ \n \r \t`, which produced an
/// invalid document for a path containing, say, 0x01. Round-tripping through
/// `@json` means our escapes are exactly the encoder's escapes, forever.
fn json_escape(text : String) -> String {
  let quoted = @json.Json(text).stringify()
  // stringify always returns a quoted string, so the inner slice is the
  // escaped body.
  quoted[1:quoted.length() - 1].to_owned()
}

///|
fn write_rows(out : StringBuilder, rows : Array[(String, Int32)]) -> Unit {
  out.write_string("[")
  for i, row in rows {
    if i > 0 {
      out.write_string(",")
    }
    out.write_string("{\"key\":\"\{json_escape(row.0)}\",\"count\":\{row.1}}")
  }
  out.write_string("]")
}

///|
fn write_hourly(
  out : StringBuilder,
  rows : Array[(Int32, Int32, Int32)],
) -> Unit {
  out.write_string("[")
  for i, row in rows {
    if i > 0 {
      out.write_string(",")
    }
    out.write_string(
      "{\"hour\":\{row.0},\"requests\":\{row.1},\"errors\":\{row.2}}",
    )
  }
  out.write_string("]")
}

///|
/// Machine-readable report. Keys are stable; new keys are appended rather
/// than renamed, so downstream `jq` queries keep working across versions.
pub fn json_report(stats : Stats) -> String {
  let average : Int64 = if stats.total == 0 {
    0L
  } else {
    stats.total_bytes / stats.total.to_int64()
  }
  let out = StringBuilder()
  out.write_string("{\"total\":\{stats.total}")
  out.write_string(",\"malformed\":\{stats.malformed}")
  out.write_string(",\"unique_ips\":\{stats.unique_ips}")
  out.write_string(",\"unique_paths\":\{stats.unique_paths}")
  out.write_string(",\"error_count\":\{stats.error_count}")
  out.write_string(",\"not_found\":\{stats.not_found}")
  out.write_string(",\"static_requests\":\{stats.static_requests}")
  out.write_string(",\"total_bytes\":\{stats.total_bytes}")
  out.write_string(",\"avg_bytes_per_request\":\{average}")
  out.write_string(",\"hourly\":")
  write_hourly(out, stats.hourly)
  out.write_string(",\"status_counts\":")
  write_rows(out, stats.status_counts)
  out.write_string(",\"top_paths\":")
  write_rows(out, stats.top_paths)
  out.write_string(",\"top_ips\":")
  write_rows(out, stats.top_ips)
  out.write_string(",\"malformed_reasons\":")
  write_rows(out, stats.issues)
  out.write_string(",\"method_counts\":")
  write_rows(out, stats.method_counts)
  out.write_string(",\"referrer_counts\":")
  write_rows(out, stats.referrer_counts)
  out.write_string(",\"agent_counts\":")
  write_rows(out, stats.agent_counts)
  out.write_string("}")
  out.to_string()
}
