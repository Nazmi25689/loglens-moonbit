[
  "total \(.general.valid_requests // 0)",
  "malformed \(.general.failed_requests // 0)",
  "bytes \(.general.bandwidth // 0)",
  "unique_visitors \(.general.unique_visitors // 0)",
  "requested_files \(.general.requested_files // 0)",
  "not_found \(((.not_found.data // []) | map(.hits.count) | add) // 0)",
  "static_requests \(.general.static_requests // 0)"
] +
((.status_codes.data // [])
  | map(if .items then .items[] else . end)
  | map({key: (.data | split(" ")[0]), count: .hits.count})
  | sort_by(.key)
  | map("status \(.key) \(.count)")) +
((.requests.data // [])
  | map({key: .data, count: .hits.count})
  | sort_by(.key)
  | map("requested \(.key) \(.count)")) +
((.hosts.data // [])
  | map({key: .data, count: .hits.count})
  | sort_by(.key)
  | map("host \(.key) \(.count)")) +
((.visit_time.data // [])
  | map({h: ((.data | split(":")[0]) | tonumber), count: .hits.count})
  | sort_by(.h)
  | map("hour \(.h) \(.count)"))
| .[]
