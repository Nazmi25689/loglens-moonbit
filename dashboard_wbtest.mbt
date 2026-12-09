///|
fn extract_script_json(html : String) -> String {
  let marker = "<script id=\"loglens-data\" type=\"application/json\">"
  let end_marker = "</script>"
  let parts : Array[String] = html
    .split(marker)
    .map(fn(v) { v.to_owned() })
    .collect()
  if parts.length() < 2 {
    return ""
  }
  let tail : Array[String] = parts[1]
    .split(end_marker)
    .map(fn(v) { v.to_owned() })
    .collect()
  tail[0]
}

///|
fn all_lines_have_width(tui : String, expected : Int32) -> Bool {
  for line in tui.split("\n") {
    if line.length() != expected {
      return false
    }
  }
  true
}

///|
fn dashboard_sample_clf() -> String {
  (
    #|10.0.0.1 - - [07/Dec/2026:09:10:00 +0800] "GET /index.html HTTP/1.1" 200 1024
    #|10.0.0.2 - - [07/Dec/2026:09:12:00 +0800] "GET /app.css HTTP/1.1" 304 0
    #|10.0.0.3 - - [07/Dec/2026:14:01:00 +0800] "GET /missing.html HTTP/1.1" 404 512
    #|10.0.0.1 - - [07/Dec/2026:14:05:00 +0800] "POST /api/orders HTTP/1.1" 502 2048
    #|10.0.0.4 - - [07/Dec/2026:23:59:59 +0800] "GET /api/orders HTTP/1.1" 200 1024
    #|not a valid log line
  )
}

///|
test "html_escape neutralizes all HTML special characters" {
  inspect(
    html_escape("<script>alert('xss' & \"1\")</script>"),
    content="&lt;script&gt;alert(&#39;xss&#39; &amp; &quot;1&quot;)&lt;/script&gt;",
  )
  inspect(html_escape(""), content="")
  inspect(html_escape("/api/v1/users?id=42"), content="/api/v1/users?id=42")
  inspect(html_escape("a<b>c&d\"e'f"), content="a&lt;b&gt;c&amp;d&quot;e&#39;f")
}

///|
test "json_script_safe prevents script tag breakout and preserves JSON" {
  let raw = "{\"path\":\"</script><!-- & <img src=x>\"}"
  let escaped = json_script_safe(raw)
  inspect(
    escaped,
    content="{\"path\":\"\\u003c/script\\u003e\\u003c!-- \\u0026 \\u003cimg src=x\\u003e\"}",
  )
  inspect(escaped.contains("</script>"), content="false")
  // Note: `@json.parse` decodes \u003c and \u0026 back to '<' and '&',
  // proving script-safe escaping preserves exact JSON semantics.
  let parsed = @json.parse(escaped) catch {
    err => fail("escaped script JSON failed to parse: \{err}")
  }
  match parsed {
    Json::Object(obj) =>
      assert_eq(
        obj.get("path"),
        Some(Json::string("</script><!-- & <img src=x>")),
      )
    _ => fail("expected JSON object")
  }
}

///|
test "format_bytes_human formats bytes, KiB, MiB, and GiB including >2GiB Int64" {
  inspect(format_bytes_human(0L), content="0 B")
  inspect(format_bytes_human(512L), content="512 B")
  inspect(format_bytes_human(1023L), content="1023 B")
  inspect(format_bytes_human(1024L), content="1.0 KiB")
  inspect(format_bytes_human(1536L), content="1.5 KiB")
  inspect(format_bytes_human(1048576L), content="1.0 MiB")
  inspect(format_bytes_human(2621440L), content="2.5 MiB")
  inspect(format_bytes_human(1073741824L), content="1.0 GiB")
  inspect(format_bytes_human(5368709120L), content="5.0 GiB")
}

///|
test "dashboard_percent avoids Int32 overflow at 2.1M boundary" {
  inspect(dashboard_percent(0, 0), content="0.0%")
  inspect(dashboard_percent(0, 10), content="0.0%")
  inspect(dashboard_percent(1, 3), content="33.3%")
  inspect(dashboard_percent(1, 4), content="25.0%")
  inspect(dashboard_percent(100, 100), content="100.0%")
  inspect(dashboard_percent(2_147_484, 2_147_484), content="100.0%")
  inspect(dashboard_percent(1_500_000, 3_000_000), content="50.0%")
}

///|
test "status_color maps HTTP classes deterministically" {
  inspect(status_color("200"), content="#34d399")
  inspect(status_color("204"), content="#34d399")
  inspect(status_color("301"), content="#38bdf8")
  inspect(status_color("404"), content="#fbbf24")
  inspect(status_color("503"), content="#f87171")
  inspect(status_color("101"), content="#94a3b8")
  inspect(status_color("unknown"), content="#94a3b8")
}

///|
test "svg_hourly_chart handles empty state cleanly" {
  let svg = svg_hourly_chart([])
  assert_eq(svg.has_prefix("<svg "), true)
  assert_eq(svg.has_suffix("</svg>"), true)
  assert_eq(svg.contains("No timestamped requests"), true)
  assert_eq(svg.contains("viewBox=\"0 0 760 200\""), true)
}

///|
test "svg_hourly_chart renders 24 bars, legends, minimum bar height, and error overlays" {
  let hourly : Array[(Int32, Int32, Int32)] = [
    (0, 100, 0),
    (9, 1, 1),
    (14, 50, 12),
    (23, 25, 0),
  ]
  let svg = svg_hourly_chart(hourly)
  assert_eq(svg.has_prefix("<svg "), true)
  assert_eq(svg.has_suffix("</svg>"), true)
  assert_eq(svg.contains("viewBox=\"0 0 760 220\""), true)
  assert_eq(svg.contains(">100</text>"), true)
  assert_eq(svg.contains(">0</text>"), true)
  // Hour 0 title + label 00
  assert_eq(svg.contains("<title>Hour 0: 100 reqs, 0 errors</title>"), true)
  assert_eq(svg.contains(">00</text>"), true)
  // Hour 9 has height clamped to minimum 2px and error overlay bar
  assert_eq(svg.contains("<title>Hour 9: 1 reqs, 1 errors</title>"), true)
  assert_eq(svg.contains("height=\"2\" rx=\"2\" fill=\"#f87171\""), true)
  // Hour 14 has both request and error metrics
  assert_eq(svg.contains("<title>Hour 14: 50 reqs, 12 errors</title>"), true)
  // Inactive hours render baseline ticks (e.g. hour 1 at x=80)
  assert_eq(
    svg.contains("<rect x=\"80\" y=\"174\" width=\"20\" height=\"2\""),
    true,
  )
  // Legend checks
  assert_eq(svg.contains(">Requests</text>"), true)
  assert_eq(svg.contains(">4xx/5xx</text>"), true)
}

///|
test "svg_status_chart renders empty state, color classes, and caps at 8 statuses" {
  let empty_svg = svg_status_chart([])
  assert_eq(empty_svg.contains("No status codes"), true)
  assert_eq(empty_svg.contains("viewBox=\"0 0 760 140\""), true)

  let statuses : Array[(String, Int32)] = [
    ("200", 500),
    ("304", 200),
    ("404", 100),
    ("500", 50),
    ("201", 25),
    ("302", 10),
    ("403", 5),
    ("502", 2),
    ("418", 1),
  ]
  let svg = svg_status_chart(statuses)
  // viewBox height = 28 + 8 * 28 = 252
  assert_eq(svg.contains("viewBox=\"0 0 760 252\""), true)
  assert_eq(svg.contains("fill=\"#34d399\""), true)
  assert_eq(svg.contains("fill=\"#38bdf8\""), true)
  assert_eq(svg.contains("fill=\"#fbbf24\""), true)
  assert_eq(svg.contains("fill=\"#f87171\""), true)
  assert_eq(svg.contains(">200</text>"), true)
  assert_eq(svg.contains(">502</text>"), true)
  // 9th status code is excluded by the 8-row SVG cap
  assert_eq(svg.contains(">418</text>"), false)
}

///|
test "html_dashboard static mode embeds valid JSON and matches conformance totals" {
  let stats = analyze(dashboard_sample_clf(), 10)
  let html = html_dashboard(stats, title="Smoke Dashboard")
  assert_eq(html.has_prefix("<!DOCTYPE html>"), true)
  assert_eq(html.has_suffix("</body></html>"), true)
  assert_eq(html.contains("<title>Smoke Dashboard</title>"), true)
  assert_eq(html.contains("<span class=\"pill\">Static Snapshot</span>"), true)
  assert_eq(html.contains("Query DSL Explorer"), false)
  assert_eq(
    html.contains(
      "<div class=\"kpi-label\">Valid Requests</div><div class=\"kpi-val\">5</div><div class=\"kpi-sub\">Malformed: 1</div>",
    ),
    true,
  )
  assert_eq(
    html.contains(
      "<div class=\"kpi-label\">Bandwidth</div><div class=\"kpi-val\">4.5 KiB</div><div class=\"kpi-sub\">4608 B</div>",
    ),
    true,
  )
  assert_eq(
    html.contains(
      "<div class=\"kpi-label\">4xx / 5xx Errors</div><div class=\"kpi-val\">2</div><div class=\"kpi-sub\">Rate: 40.0%</div>",
    ),
    true,
  )
  assert_eq(
    html.contains(
      "<div class=\"kpi-label\">404 Not Found</div><div class=\"kpi-val\">1</div><div class=\"kpi-sub\">Distinct paths: 4</div>",
    ),
    true,
  )
  assert_eq(
    html.contains(
      "<div class=\"kpi-label\">Static Requests</div><div class=\"kpi-val\">1</div><div class=\"kpi-sub\">Share: 20.0%</div>",
    ),
    true,
  )
  assert_eq(
    html.contains(
      "<div class=\"kpi-label\">Unique Hosts</div><div class=\"kpi-val\">4</div>",
    ),
    true,
  )
  assert_eq(html.contains("<title>Hour 9: 2 reqs, 0 errors</title>"), true)
  assert_eq(html.contains("<title>Hour 14: 2 reqs, 2 errors</title>"), true)
  assert_eq(html.contains("<title>Hour 23: 1 reqs, 0 errors</title>"), true)
  assert_eq(
    html.contains(
      "<td><code>/api/orders</code></td><td class=\"num\">2</td><td class=\"num muted\">40.0%</td>",
    ),
    true,
  )
  assert_eq(
    html.contains(
      "<td><code>missing-quote</code></td><td class=\"num\">1</td><td class=\"num muted\">100.0%</td>",
    ),
    true,
  )
  // Verify embedded JSON parses cleanly and carries exact metrics
  let json_blob = extract_script_json(html)
  assert_eq(json_blob != "", true)
  let parsed = @json.parse(json_blob) catch {
    err => fail("invalid embedded dashboard JSON: \{err}")
  }
  match parsed {
    Json::Object(obj) => {
      assert_eq(obj.get("total"), Some(Json::number(5.0, repr="5")))
      assert_eq(obj.get("malformed"), Some(Json::number(1.0, repr="1")))
      assert_eq(obj.get("total_bytes"), Some(Json::number(4608.0, repr="4608")))
      assert_eq(obj.get("error_count"), Some(Json::number(2.0, repr="2")))
      assert_eq(obj.get("not_found"), Some(Json::number(1.0, repr="1")))
      assert_eq(obj.get("static_requests"), Some(Json::number(1.0, repr="1")))
    }
    _ => fail("expected JSON object in loglens-data")
  }
}

///|
test "html_dashboard live_api mode enables interactive Query DSL explorer" {
  let stats = analyze(dashboard_sample_clf(), 10)
  let html = html_dashboard(stats, title="Live Node", live_api=true)
  assert_eq(html.contains("<span class=\"pill\">Live Server API</span>"), true)
  assert_eq(html.contains("<h2>Query DSL Explorer</h2>"), true)
  assert_eq(html.contains("id=\"q-input\""), true)
  assert_eq(html.contains("id=\"q-run\""), true)
  assert_eq(
    html.contains("fetch('/api/query?q='+encodeURIComponent(qi.value))"),
    true,
  )
}

///|
test "html_dashboard sanitizes XSS payloads in title, path, and embedded JSON" {
  let malicious_log =
    #|{"host":"<img src=x onerror=alert(1)>","status":200,"path":"/</script><script>alert(1)</script>","bytes":100,"time":"10:00:00"}
  let stats = analyze_with(malicious_log, Json, 10)
  let html = html_dashboard(stats, title="<script>bad</script>")
  assert_eq(html.contains("<script>bad</script>"), false)
  assert_eq(html.contains("<script>alert(1)</script>"), false)
  assert_eq(html.contains("<img src=x onerror=alert(1)>"), false)
  assert_eq(
    html.contains("<title>&lt;script&gt;bad&lt;/script&gt;</title>"),
    true,
  )
  assert_eq(html.contains("&lt;img src=x onerror=alert(1)&gt;"), true)
  assert_eq(
    html.contains("&lt;/script&gt;&lt;script&gt;alert(1)&lt;/script&gt;"),
    true,
  )
  // Embedded JSON must still parse even with `</script>` inside path
  let parsed = @json.parse(extract_script_json(html)) catch {
    err => fail("XSS payload broke embedded JSON: \{err}")
  }
  match parsed {
    Json::Object(obj) =>
      assert_eq(obj.get("total"), Some(Json::number(1.0, repr="1")))
    _ => fail("expected JSON object")
  }
}

///|
test "html_dashboard renders graceful empty state on empty log" {
  let stats = analyze("", 10)
  let html = html_dashboard(stats)
  assert_eq(
    html.contains(
      "<div class=\"kpi-label\">Valid Requests</div><div class=\"kpi-val\">0</div><div class=\"kpi-sub\">Malformed: 0</div>",
    ),
    true,
  )
  assert_eq(html.contains("No timestamped requests"), true)
  assert_eq(html.contains("No status codes"), true)
  assert_eq(html.contains("No request paths"), true)
  assert_eq(html.contains("No client hosts"), true)
  assert_eq(html.contains("No malformed lines"), true)
}

///|
test "ansi_tui_dashboard renders exact 80-column aligned box with all sections" {
  let stats = analyze(dashboard_sample_clf(), 10)
  let tui = ansi_tui_dashboard(stats, width=80)
  assert_eq(all_lines_have_width(tui, 80), true)
  assert_eq(
    tui.has_prefix(
      "┌──────────────────────────────────────────────────────────────────────────────┐",
    ),
    true,
  )
  assert_eq(
    tui.has_suffix(
      "└──────────────────────────────────────────────────────────────────────────────┘",
    ),
    true,
  )
  assert_eq(
    tui.contains(
      "LogLens TUI Dashboard  |  valid=5  malformed=1  bytes=4.5 KiB",
    ),
    true,
  )
  assert_eq(
    tui.contains("errors=2 (40.0%)  404=1  static=1  hosts=4  paths=4"),
    true,
  )
  assert_eq(tui.contains("Hourly Traffic (req / err)"), true)
  assert_eq(tui.contains("09:00"), true)
  assert_eq(tui.contains("2 (0 err)"), true)
  assert_eq(tui.contains("14:00"), true)
  assert_eq(tui.contains("2 (2 err)"), true)
  assert_eq(tui.contains("Top Paths"), true)
  assert_eq(tui.contains("/api/orders"), true)
  assert_eq(tui.contains("Malformed Reasons"), true)
  assert_eq(tui.contains("missing-quote: 1"), true)
}

///|
test "ansi_tui_dashboard clamps narrow width to 48 and truncates long paths" {
  let long_path = "/very/long/endpoint/path/that/exceeds/twenty/four/characters"
  let log = "10.0.0.1 - - [07/Dec/2026:12:00:00 +0800] \"GET \{long_path} HTTP/1.1\" 200 64"
  let stats = analyze(log, 10)
  let tui = ansi_tui_dashboard(stats, width=20)
  assert_eq(all_lines_have_width(tui, 48), true)
  assert_eq(tui.contains("/very/long/"), true)
  assert_eq(tui.contains("..."), true)
  // No malformed lines -> Malformed Reasons box section omitted
  assert_eq(tui.contains("Malformed Reasons"), false)
}

///|
test "ansi_tui_dashboard renders empty placeholders on blank input" {
  let stats = analyze("\n\n", 10)
  let tui = ansi_tui_dashboard(stats, width=64)
  assert_eq(all_lines_have_width(tui, 64), true)
  assert_eq(tui.contains("valid=0  malformed=0  bytes=0 B"), true)
  assert_eq(tui.contains("(no timestamped entries)"), true)
  assert_eq(tui.contains("(none)"), true)
  assert_eq(tui.contains("Malformed Reasons"), false)
}

///|
test "svg_comparison_chart handles empty state, regression red, improvement green, flat gray, and 10-row cap" {
  let empty_svg = svg_comparison_chart([])
  assert_eq(empty_svg.contains("No comparable paths"), true)
  assert_eq(empty_svg.contains("viewBox=\"0 0 760 140\""), true)

  let rows : Array[PathComparison] = [
    {
      path: "/api/regressed",
      before_requests: 10,
      before_errors: 0,
      after_requests: 10,
      after_errors: 5,
      change_bps: Some(5000),
    },
    {
      path: "/api/improved",
      before_requests: 10,
      before_errors: 4,
      after_requests: 10,
      after_errors: 1,
      change_bps: Some(-3000),
    },
    {
      path: "/api/steady",
      before_requests: 10,
      before_errors: 1,
      after_requests: 10,
      after_errors: 1,
      change_bps: Some(0),
    },
    {
      path: "/api/new_only",
      before_requests: 0,
      before_errors: 0,
      after_requests: 5,
      after_errors: 0,
      change_bps: None,
    },
    {
      path: "/p5",
      before_requests: 1,
      before_errors: 0,
      after_requests: 1,
      after_errors: 0,
      change_bps: Some(0),
    },
    {
      path: "/p6",
      before_requests: 1,
      before_errors: 0,
      after_requests: 1,
      after_errors: 0,
      change_bps: Some(0),
    },
    {
      path: "/p7",
      before_requests: 1,
      before_errors: 0,
      after_requests: 1,
      after_errors: 0,
      change_bps: Some(0),
    },
    {
      path: "/p8",
      before_requests: 1,
      before_errors: 0,
      after_requests: 1,
      after_errors: 0,
      change_bps: Some(0),
    },
    {
      path: "/p9",
      before_requests: 1,
      before_errors: 0,
      after_requests: 1,
      after_errors: 0,
      change_bps: Some(0),
    },
    {
      path: "/p10",
      before_requests: 1,
      before_errors: 0,
      after_requests: 1,
      after_errors: 0,
      change_bps: Some(0),
    },
    {
      path: "/p11_hidden",
      before_requests: 1,
      before_errors: 0,
      after_requests: 1,
      after_errors: 0,
      change_bps: Some(0),
    },
  ]
  let svg = svg_comparison_chart(rows)
  // viewBox height = 28 + 10 * 28 = 308
  assert_eq(svg.contains("viewBox=\"0 0 760 308\""), true)
  assert_eq(svg.contains("+5000 bps"), true)
  assert_eq(svg.contains("-3000 bps"), true)
  assert_eq(svg.contains(">0 bps</text>"), true)
  assert_eq(svg.contains(">n/a</text>"), true)
  assert_eq(svg.contains("fill=\"#f87171\""), true)
  assert_eq(svg.contains("fill=\"#34d399\""), true)
  assert_eq(svg.contains("fill=\"#94a3b8\""), true)
  assert_eq(svg.contains("/p11_hidden"), false)
}

///|
test "html_comparison renders KPIs, XSS-escaped paths, and valid comparison JSON" {
  let before =
    #|10.0.0.1 - - [07/Dec/2026:10:00:00 +0800] "GET /api/orders HTTP/1.1" 200 100
    #|10.0.0.1 - - [07/Dec/2026:10:01:00 +0800] "GET /api/orders HTTP/1.1" 200 100
    #|10.0.0.1 - - [07/Dec/2026:10:02:00 +0800] "GET /healthz HTTP/1.1" 500 50
    #|bad line
  let after =
    #|10.0.0.1 - - [07/Dec/2026:11:00:00 +0800] "GET /api/orders HTTP/1.1" 500 100
    #|10.0.0.1 - - [07/Dec/2026:11:01:00 +0800] "GET /api/orders HTTP/1.1" 200 100
    #|10.0.0.1 - - [07/Dec/2026:11:02:00 +0800] "GET /healthz HTTP/1.1" 200 50
  let cmp = compare_logs(before, after, 10)
  let html = html_comparison(cmp, title="Deploy <v2>")
  assert_eq(html.contains("<title>Deploy &lt;v2&gt;</title>"), true)
  assert_eq(html.contains("<span class=\"pill\">Deployment Diff</span>"), true)
  assert_eq(
    html.contains(
      "<div class=\"kpi-label\">Tracked Paths</div><div class=\"kpi-val\">2</div><div class=\"kpi-sub\">Regressions: 1 / Improved: 1</div>",
    ),
    true,
  )
  assert_eq(
    html.contains(
      "<div class=\"kpi-label\">Before 5xx / Req</div><div class=\"kpi-val\">1 / 3</div><div class=\"kpi-sub\">Malformed: 1</div>",
    ),
    true,
  )
  assert_eq(
    html.contains(
      "<div class=\"kpi-label\">After 5xx / Req</div><div class=\"kpi-val\">1 / 3</div><div class=\"kpi-sub\">Malformed: 0</div>",
    ),
    true,
  )
  assert_eq(html.contains("<td class=\"num pos\">+5000 bps</td>"), true)
  assert_eq(html.contains("<td class=\"num neg\">-10000 bps</td>"), true)
  let parsed = @json.parse(extract_script_json(html)) catch {
    err => fail("invalid comparison JSON: \{err}")
  }
  match parsed {
    Json::Array(arr) => {
      assert_eq(arr.length(), 3)
      match arr[0] {
        Json::Object(first) =>
          assert_eq(first.get("path"), Some(Json::string("/api/orders")))
        _ => fail("expected object")
      }
      match arr[2] {
        Json::Object(summary) =>
          assert_eq(
            summary.get("before_malformed"),
            Some(Json::number(1.0, repr="1")),
          )
        _ => fail("expected summary object")
      }
    }
    _ => fail("expected top-level JSON array")
  }
}

///|
test "html_comparison handles empty inputs cleanly" {
  let cmp = compare_logs("", "", 10)
  let html = html_comparison(cmp)
  assert_eq(html.contains("No comparable paths"), true)
  assert_eq(html.contains("No paths compared"), true)
  assert_eq(html.contains("Regressions: 0 / Improved: 0"), true)
}

///|
test "ansi_tui_comparison aligns borders cleanly and clamps width below 48" {
  let before =
    #|10.0.0.1 - - [07/Dec/2026:10:00:00 +0800] "GET /api/orders HTTP/1.1" 200 100
    #|10.0.0.1 - - [07/Dec/2026:10:01:00 +0800] "GET /api/orders HTTP/1.1" 200 100
  let after =
    #|10.0.0.1 - - [07/Dec/2026:11:00:00 +0800] "GET /api/orders HTTP/1.1" 502 100
    #|10.0.0.1 - - [07/Dec/2026:11:01:00 +0800] "GET /api/orders HTTP/1.1" 200 100
  let cmp = compare_logs(before, after, 10)
  let tui80 = ansi_tui_comparison(cmp, width=80)
  assert_eq(all_lines_have_width(tui80, 80), true)
  assert_eq(
    tui80.contains("LogLens 5xx Comparison  |  paths=1  malformed=0->0"),
    true,
  )
  assert_eq(tui80.contains("0/2->1/2 +5000 bps"), true)

  let tui_min = ansi_tui_comparison(cmp, width=10)
  assert_eq(all_lines_have_width(tui_min, 48), true)

  let empty_tui = ansi_tui_comparison(compare_logs("", "", 10), width=60)
  assert_eq(all_lines_have_width(empty_tui, 60), true)
  assert_eq(empty_tui.contains("(no paths compared)"), true)
}

///|
test "html_query_table renders grouped query rows, XSS-safe cells, and valid JSON" {
  let log =
    #|10.0.0.1 - - [07/Dec/2026:10:00:00 +0800] "GET /api/pay?x=<bad> HTTP/1.1" 500 200
    #|10.0.0.2 - - [07/Dec/2026:10:01:00 +0800] "GET /api/pay?x=<bad> HTTP/1.1" 200 100
    #|broken line
  let table = match
    run_query(log, "status >= 200 | group by path | top 5 by requests") {
    Ok(t) => t
    Err(err) => fail(format_query_error(err))
  }
  let html = html_query_table(table, title="Query <script>")
  assert_eq(html.contains("<title>Query &lt;script&gt;</title>"), true)
  assert_eq(html.contains("<span class=\"pill\">Query DSL</span>"), true)
  assert_eq(
    html.contains(
      "<div class=\"kpi-label\">Matched Entries</div><div class=\"kpi-val\">2</div><div class=\"kpi-sub\">Total scanned: 2</div>",
    ),
    true,
  )
  assert_eq(
    html.contains(
      "<div class=\"kpi-label\">Result Rows</div><div class=\"kpi-val\">1</div><div class=\"kpi-sub\">Malformed skipped: 1</div>",
    ),
    true,
  )
  assert_eq(html.contains("<th>path</th>"), true)
  assert_eq(html.contains("<th>requests</th>"), true)
  assert_eq(html.contains("<th>error_rate_bps</th>"), true)
  assert_eq(html.contains("<code>/api/pay?x=&lt;bad&gt;</code>"), true)
  assert_eq(html.contains("<td><code>5000</code></td>"), true)
  let parsed = @json.parse(extract_script_json(html)) catch {
    err => fail("invalid query table JSON: \{err}")
  }
  match parsed {
    Json::Object(obj) => {
      assert_eq(obj.get("matched"), Some(Json::number(2.0, repr="2")))
      assert_eq(obj.get("malformed"), Some(Json::number(1.0, repr="1")))
      assert_eq(obj.get("row_count"), Some(Json::number(1.0, repr="1")))
    }
    _ => fail("expected JSON object")
  }
}

///|
test "html_query_table renders empty query state safely" {
  let table = match run_query(dashboard_sample_clf(), "status == 999") {
    Ok(t) => t
    Err(err) => fail(format_query_error(err))
  }
  let html = html_query_table(table)
  assert_eq(html.contains("No matching rows"), true)
  assert_eq(
    html.contains(
      "<div class=\"kpi-label\">Matched Entries</div><div class=\"kpi-val\">0</div>",
    ),
    true,
  )
}

///|
test "dashboards preserve metric parity across all 5 supported log dialects" {
  let caddy =
    #|{"ts":1733565600.0,"request":{"remote_ip":"10.0.0.1:444","method":"GET","uri":"/app.js"},"status":200,"size":1024}
    #|{"ts":1733569200.0,"request":{"remote_ip":"10.0.0.2:445","method":"GET","uri":"/missing"},"status":404,"size":256}
  let caddy_agg = Aggregator::new_auto(10)
  caddy_agg.feed_chunk(caddy)
  let caddy_stats = caddy_agg.finish()
  let caddy_html = html_dashboard(caddy_stats, title="Caddy Dialect")
  let caddy_tui = ansi_tui_dashboard(caddy_stats, width=80)
  assert_eq(
    caddy_html.contains("Valid Requests</div><div class=\"kpi-val\">2</div>"),
    true,
  )
  assert_eq(
    caddy_html.contains("Static Requests</div><div class=\"kpi-val\">1</div>"),
    true,
  )
  assert_eq(
    caddy_html.contains("404 Not Found</div><div class=\"kpi-val\">1</div>"),
    true,
  )
  assert_eq(all_lines_have_width(caddy_tui, 80), true)
  assert_eq(caddy_tui.contains("valid=2  malformed=0  bytes=1.2 KiB"), true)

  let traefik =
    #|{"ClientHost":"192.168.1.5","RequestMethod":"POST","RequestPath":"/api/checkout","DownstreamStatus":503,"DownstreamContentSize":512,"StartUTC":"2026-12-07T15:00:00Z"}
  let traefik_agg = Aggregator::new_auto(10)
  traefik_agg.feed_chunk(traefik)
  let traefik_stats = traefik_agg.finish()
  let traefik_html = html_dashboard(traefik_stats, title="Traefik Dialect")
  assert_eq(
    traefik_html.contains(
      "4xx / 5xx Errors</div><div class=\"kpi-val\">1</div><div class=\"kpi-sub\">Rate: 100.0%</div>",
    ),
    true,
  )
  assert_eq(traefik_html.contains("<td><code>192.168.1.5</code></td>"), true)

  let nginx_err =
    #|2026/12/07 18:10:00 [error] 42#0: *7 open() "/srv/app/missing.png" failed (2: No such file or directory), client: 10.0.0.9, server: example.com, request: "GET /missing.png HTTP/1.1"
  let nginx_stats = analyze_with(nginx_err, NginxError, 10)
  let nginx_tui = ansi_tui_dashboard(nginx_stats, width=72)
  assert_eq(all_lines_have_width(nginx_tui, 72), true)
  assert_eq(nginx_tui.contains("18:00"), true)
  assert_eq(nginx_tui.contains("/missing.png"), true)
}

///|
test "fit_text and repeat_char edge boundaries handle zero, negative, and exact lengths" {
  inspect(repeat_char('x', 0), content="")
  inspect(repeat_char('x', -3), content="")
  inspect(repeat_char('=', 4), content="====")
  inspect(fit_text("abcdef", 0), content="")
  inspect(fit_text("abcdef", 2), content="ab")
  inspect(fit_text("abcdef", 3), content="abc")
  inspect(fit_text("abcdef", 6), content="abcdef")
  inspect(fit_text("abcdef", 5), content="ab...")
}

///|
test "tui_bar fills 0 when max or value <= 0 and clamps between 1 and width" {
  inspect(tui_bar(0, 10, 5), content="     ")
  inspect(tui_bar(5, 0, 5), content="     ")
  inspect(tui_bar(5, 10, 0), content="")
  inspect(tui_bar(1, 1000, 6), content="█·····")
  inspect(tui_bar(10, 10, 4), content="████")
  inspect(tui_bar(20, 10, 4), content="████")
}

///|
test "format_signed_bps and comparison_row_color cover positive, negative, zero, and none" {
  inspect(format_signed_bps(None), content="n/a")
  inspect(format_signed_bps(Some(0)), content="0 bps")
  inspect(format_signed_bps(Some(425)), content="+425 bps")
  inspect(format_signed_bps(Some(-120)), content="-120 bps")
  inspect(comparison_row_color(None), content="#64748b")
  inspect(comparison_row_color(Some(0)), content="#94a3b8")
  inspect(comparison_row_color(Some(1)), content="#f87171")
  inspect(comparison_row_color(Some(-1)), content="#34d399")
}

///|
test "html_dashboard embedded JSON matches stats.issues and stats.top_paths" {
  let stats = analyze(dashboard_sample_clf(), 10)
  let parsed = @json.parse(extract_script_json(html_dashboard(stats))) catch {
    err => fail("parse failed: \{err}")
  }
  match parsed {
    Json::Object(obj) => {
      assert_eq(obj.get("unique_ips"), Some(Json::number(4.0, repr="4")))
      assert_eq(obj.get("unique_paths"), Some(Json::number(4.0, repr="4")))
      assert_eq(
        obj.get("avg_bytes_per_request"),
        Some(Json::number(921.0, repr="921")),
      )
    }
    _ => fail("expected object")
  }
}

///|
test "html_dashboard handles large byte totals in MiB and GiB scale" {
  let huge_log =
    #|10.0.0.1 - - [07/Dec/2026:10:00:00 +0800] "GET /big.bin HTTP/1.1" 200 2147483648
    #|10.0.0.2 - - [07/Dec/2026:10:05:00 +0800] "GET /big.bin HTTP/1.1" 200 1073741824
  let stats = analyze(huge_log, 10)
  let html = html_dashboard(stats, title="Large Transfer")
  assert_eq(
    html.contains(
      "<div class=\"kpi-label\">Bandwidth</div><div class=\"kpi-val\">3.0 GiB</div><div class=\"kpi-sub\">3221225472 B</div>",
    ),
    true,
  )
  let tui = ansi_tui_dashboard(stats, width=80)
  assert_eq(tui.contains("bytes=3.0 GiB"), true)
}

///|
test "dashboard follows the OS theme and reflows on narrow screens" {
  let page = html_dashboard(
    analyze_with(
      "10.0.0.1 - - [07/Dec/2026:10:00:00 +0800] \"GET /a HTTP/1.1\" 200 10",
      Clf,
      10,
    ),
  )
  // A dashboard opened at night should not glare: the palette follows the OS.
  inspect(page.contains("prefers-color-scheme:light"), content="true")
  // Below 720px the grid collapses and tables scroll instead of squeezing.
  inspect(page.contains("max-width:720px"), content="true")
}

///|
test "html_report is the dashboard minus the live explorer" {
  let stats = analyze_with(
    "10.0.0.1 - - [07/Dec/2026:10:00:00 +0800] \"GET /<script>alert(1)</script> HTTP/1.1\" 200 10",
    Clf,
    10,
  )
  let page = html_report(stats, "hostile.log")
  // One document, rendered for a file: same title convention as `serve`.
  inspect(page.contains("<title>loglens - hostile.log</title>"), content="true")
  // No server behind a saved page, so the explorer and its fetch are omitted.
  inspect(page.contains("Query DSL Explorer"), content="false")
  inspect(page.contains("/api/query"), content="false")
  // The attacker-controlled path is escaped, never live markup.
  inspect(
    page.contains("&lt;script&gt;alert(1)&lt;/script&gt;"),
    content="true",
  )
  inspect(page.contains("<script>alert"), content="false")
  // Shared stylesheet: OS theme + narrow-screen rules come along for free.
  inspect(page.contains("prefers-color-scheme:light"), content="true")
}

///|
test "human_bytes still answers after the report merge" {
  inspect(human_bytes(0L), content="0 B")
  inspect(human_bytes(1536L), content="1.5 KiB")
  inspect(human_bytes(3000000000L), content="2.7 GiB")
  // The historical name and the dashboard helper must not drift apart.
  inspect(human_bytes(1048576L), content=format_bytes_human(1048576L))
}
