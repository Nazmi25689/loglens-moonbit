# Map goaccess JSON onto the canonical conformance view.
#
# Two things are not where you would expect:
#
#   * `general.requested_files` does not exist in goaccess 1.9 output; the count
#     has to be derived from the panels.
#   * goaccess splits one logical "requests" table into three panels: `requests`
#     (dynamic), `static_requests` (assets) and `not_found` (404s). Reading only
#     `requests` silently drops assets and misses entirely, which is what made
#     the differential fail on the first two samples.
#
# So the request panel is the union of the three, grouped by path and summed,
# and `requested_files` is the number of distinct paths in that union.

def panel_rows($data):
  ($data // [])
  | map(if .items then .items[] else . end)
  | map({key: .data, count: .hits.count});

def merged_requests:
  (panel_rows(.requests.data)
   + panel_rows(.static_requests.data)
   + panel_rows(.not_found.data))
  | group_by(.key)
  | map({key: .[0].key, count: (map(.count) | add)})
  | sort_by(.key);

[
  "total \(.general.valid_requests // 0)",
  "malformed \(.general.failed_requests // 0)",
  "bytes \(.general.bandwidth // 0)",
  "unique_visitors \(.general.unique_visitors // 0)",
  "requested_files \(merged_requests | length)",
  "not_found \(((panel_rows(.not_found.data) | map(.count) | add) // 0))",
  "static_requests \(.general.static_requests // 0)"
]
+
((.status_codes.data // [])
  | map(if .items then .items[] else . end)
  | map({key: (.data | split(" ")[0]), count: .hits.count})
  | sort_by(.key)
  | map("status \(.key) \(.count)"))
+
(merged_requests | map("requested \(.key) \(.count)"))
+
(panel_rows(.hosts.data)
  | sort_by(.key)
  | map("host \(.key) \(.count)"))
+
((.visit_time.data // [])
  | map({h: ((.data | split(":")[0]) | tonumber), count: .hits.count})
  | sort_by(.h)
  | map("hour \(.h) \(.count)"))
| .[]
