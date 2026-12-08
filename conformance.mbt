///|
/// The conformance view: a canonical, diffable rendering of the numbers we
/// claim to match goaccess on.
///
/// The point is not the format — it is that a maintainer can run
///
/// ```
/// loglens --conformance access.log > ours.txt
/// jq -r '<mapping>' golden.json > bench/golden/access.txt
/// diff ours.txt bench/golden/access.txt
/// ```
///
/// and get one line per mismatch instead of eyeballing two JSON documents.
/// Every section below maps to a goaccess field; the mapping and every known
/// divergence live in `docs/conformance.md`.
///
/// Contract:
/// - one metric per line, `<section> <key> <value>`
/// - scalar sections first, in a fixed order
/// - panel sections sorted by key ascending, so output is order-stable
/// - no trailing newline
///
/// Callers must pass `top_n = 0` to `analyze`, otherwise the panel arrays are
/// truncated and the view silently loses rows.
pub fn conformance_view(stats : Stats) -> String {
  let out = StringBuilder()
  out.write_string("total \{stats.total}\n")
  out.write_string("malformed \{stats.malformed}\n")
  out.write_string("bytes \{stats.total_bytes}\n")
  out.write_string("unique_visitors \{stats.unique_ips}\n")
  out.write_string("requested_files \{stats.unique_paths}\n")
  out.write_string("not_found \{stats.not_found}\n")
  out.write_string("static_requests \{stats.static_requests}\n")
  for row in sorted_by_key(stats.status_counts) {
    out.write_string("status \{row.0} \{row.1}\n")
  }
  for row in sorted_by_key(stats.top_paths) {
    out.write_string("requested \{row.0} \{row.1}\n")
  }
  for row in sorted_by_key(stats.top_ips) {
    out.write_string("host \{row.0} \{row.1}\n")
  }
  for row in stats.hourly {
    out.write_string("hour \{row.0} \{row.1} \{row.2}\n")
  }
  let text = out.to_string()
  let end = if text.has_suffix("\n") {
    text.length() - 1
  } else {
    text.length()
  }
  text[:end].to_owned()
}

///|
fn sorted_by_key(rows : Array[(String, Int32)]) -> Array[(String, Int32)] {
  let copy : Array[(String, Int32)] = []
  for row in rows {
    copy.push(row)
  }
  copy.sort_by(fn(a, b) { a.0.lexical_compare(b.0) })
  copy
}
