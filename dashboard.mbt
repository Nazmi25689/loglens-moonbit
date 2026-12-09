///|
/// Escape `<` as `\u003c` so an embedded JSON blob cannot prematurely close a
/// `<script>` tag.
fn json_script_safe(json_text : String) -> String {
  let out = StringBuilder()
  for c in json_text {
    if c == '<' {
      out.write_string("\\u003c")
    } else if c == '>' {
      out.write_string("\\u003e")
    } else if c == '&' {
      out.write_string("\\u0026")
    } else {
      out.write_char(c)
    }
  }
  out.to_string()
}

///|
/// Format an Int64 byte count into a human-readable IEC unit string (`B`, `KiB`,
/// `MiB`, `GiB`) using widened integer tenths.
pub fn format_bytes_human(bytes : Int64) -> String {
  if bytes < 1024L {
    return "\{bytes} B"
  }
  if bytes < 1048576L {
    let tenths = bytes * 10L / 1024L
    return "\{tenths / 10L}.\{tenths % 10L} KiB"
  }
  if bytes < 1073741824L {
    let tenths = bytes * 10L / 1048576L
    return "\{tenths / 10L}.\{tenths % 10L} MiB"
  }
  let tenths = bytes * 10L / 1073741824L
  "\{tenths / 10L}.\{tenths % 10L} GiB"
}

///|
fn dashboard_percent(count : Int32, total : Int32) -> String {
  if total <= 0 {
    return "0.0%"
  }
  let tenths = count.to_int64() * 1000L / total.to_int64()
  "\{tenths / 10L}.\{tenths % 10L}%"
}

///|
fn status_color(code : String) -> String {
  if code.has_prefix("2") {
    "#34d399"
  } else if code.has_prefix("3") {
    "#38bdf8"
  } else if code.has_prefix("4") {
    "#fbbf24"
  } else if code.has_prefix("5") {
    "#f87171"
  } else {
    "#94a3b8"
  }
}

///|
/// Render a self-contained inline SVG 24-hour request and 4xx+ error bar chart.
pub fn svg_hourly_chart(hourly : Array[(Int32, Int32, Int32)]) -> String {
  if hourly.is_empty() {
    return "<svg class=\"chart-svg\" viewBox=\"0 0 760 200\" role=\"img\" aria-label=\"Hourly traffic chart\"><rect x=\"0\" y=\"0\" width=\"760\" height=\"200\" rx=\"8\" fill=\"#0f172a\"/><text x=\"380\" y=\"105\" text-anchor=\"middle\" fill=\"#64748b\" font-size=\"14\">No timestamped requests</text></svg>"
  }
  let hour_req = FixedArray::make(24, 0)
  let hour_err = FixedArray::make(24, 0)
  let mut max_req = 1
  for row in hourly {
    let h = row.0
    if h >= 0 && h < 24 {
      hour_req[h] = row.1
      hour_err[h] = row.2
      if row.1 > max_req {
        max_req = row.1
      }
    }
  }
  let out = StringBuilder()
  out.write_string(
    "<svg class=\"chart-svg\" viewBox=\"0 0 760 220\" role=\"img\" aria-label=\"Hourly traffic chart\">",
  )
  out.write_string(
    "<rect x=\"0\" y=\"0\" width=\"760\" height=\"220\" rx=\"8\" fill=\"#0f172a\"/>",
  )
  // Horizontal guide lines
  let plot_top = 24
  let plot_height = 152
  let baseline = plot_top + plot_height
  for step in 0..<=4 {
    let y = plot_top + plot_height * step / 4
    out.write_string(
      "<line x1=\"44\" y1=\"\{y}\" x2=\"740\" y2=\"\{y}\" stroke=\"#1e293b\" stroke-width=\"1\"/>",
    )
  }
  out.write_string(
    "<text x=\"38\" y=\"28\" text-anchor=\"end\" fill=\"#64748b\" font-size=\"11\">\{max_req}</text>",
  )
  out.write_string(
    "<text x=\"38\" y=\"\{baseline}\" text-anchor=\"end\" fill=\"#64748b\" font-size=\"11\">0</text>",
  )
  for h in 0..<24 {
    let x = 52 + h * 28
    let req = hour_req[h]
    let err = hour_err[h]
    let bar_h = if req > 0 {
      let scaled = (req.to_int64() * plot_height.to_int64() / max_req.to_int64()).to_int()
      if scaled < 2 {
        2
      } else {
        scaled
      }
    } else {
      0
    }
    let err_h = if err > 0 {
      let scaled = (err.to_int64() * plot_height.to_int64() / max_req.to_int64()).to_int()
      if scaled < 2 {
        2
      } else {
        scaled
      }
    } else {
      0
    }
    if bar_h > 0 {
      let y = baseline - bar_h
      out.write_string(
        "<rect x=\"\{x}\" y=\"\{y}\" width=\"20\" height=\"\{bar_h}\" rx=\"2\" fill=\"#38bdf8\"><title>Hour \{h}: \{req} reqs, \{err} errors</title></rect>",
      )
    } else {
      out.write_string(
        "<rect x=\"\{x}\" y=\"\{baseline - 2}\" width=\"20\" height=\"2\" fill=\"#1e293b\"/>",
      )
    }
    if err_h > 0 {
      let ey = baseline - err_h
      out.write_string(
        "<rect x=\"\{x}\" y=\"\{ey}\" width=\"20\" height=\"\{err_h}\" rx=\"2\" fill=\"#f87171\"/>",
      )
    }
    if h % 3 == 0 {
      let label = if h < 10 { "0\{h}" } else { h.to_string() }
      out.write_string(
        "<text x=\"\{x + 10}\" y=\"198\" text-anchor=\"middle\" fill=\"#94a3b8\" font-size=\"10\">\{label}</text>",
      )
    }
  }
  out.write_string(
    "<rect x=\"550\" y=\"8\" width=\"10\" height=\"10\" rx=\"2\" fill=\"#38bdf8\"/><text x=\"566\" y=\"17\" fill=\"#cbd5e1\" font-size=\"11\">Requests</text>",
  )
  out.write_string(
    "<rect x=\"640\" y=\"8\" width=\"10\" height=\"10\" rx=\"2\" fill=\"#f87171\"/><text x=\"656\" y=\"17\" fill=\"#cbd5e1\" font-size=\"11\">4xx/5xx</text>",
  )
  out.write_string("</svg>")
  out.to_string()
}

///|
/// Render a self-contained inline SVG horizontal distribution chart for status
/// code counts.
pub fn svg_status_chart(status_counts : Array[(String, Int32)]) -> String {
  if status_counts.is_empty() {
    return "<svg class=\"chart-svg\" viewBox=\"0 0 760 140\" role=\"img\" aria-label=\"Status distribution chart\"><rect x=\"0\" y=\"0\" width=\"760\" height=\"140\" rx=\"8\" fill=\"#0f172a\"/><text x=\"380\" y=\"75\" text-anchor=\"middle\" fill=\"#64748b\" font-size=\"14\">No status codes</text></svg>"
  }
  let limit = if status_counts.length() > 8 {
    8
  } else {
    status_counts.length()
  }
  let mut max_hits = 1
  for i in 0..<limit {
    if status_counts[i].1 > max_hits {
      max_hits = status_counts[i].1
    }
  }
  let height = 28 + limit * 28
  let out = StringBuilder()
  out.write_string(
    "<svg class=\"chart-svg\" viewBox=\"0 0 760 \{height}\" role=\"img\" aria-label=\"Status distribution chart\">",
  )
  out.write_string(
    "<rect x=\"0\" y=\"0\" width=\"760\" height=\"\{height}\" rx=\"8\" fill=\"#0f172a\"/>",
  )
  let max_bar_w = 560
  for i in 0..<limit {
    let code = status_counts[i].0
    let count = status_counts[i].1
    let y = 16 + i * 28
    let bar_w = if count > 0 {
      let scaled = (count.to_int64() *
      max_bar_w.to_int64() /
      max_hits.to_int64()).to_int()
      if scaled < 4 {
        4
      } else {
        scaled
      }
    } else {
      0
    }
    let color = status_color(code)
    out.write_string(
      "<text x=\"64\" y=\"\{y + 14}\" text-anchor=\"end\" fill=\"#e2e8f0\" font-size=\"12\" font-family=\"monospace\">\{html_escape(code)}</text>",
    )
    out.write_string(
      "<rect x=\"76\" y=\"\{y}\" width=\"\{max_bar_w}\" height=\"18\" rx=\"4\" fill=\"#1e293b\"/>",
    )
    out.write_string(
      "<rect x=\"76\" y=\"\{y}\" width=\"\{bar_w}\" height=\"18\" rx=\"4\" fill=\"\{color}\"/>",
    )
    out.write_string(
      "<text x=\"648\" y=\"\{y + 14}\" fill=\"#cbd5e1\" font-size=\"12\" font-family=\"monospace\">\{count}</text>",
    )
  }
  out.write_string("</svg>")
  out.to_string()
}

///|
fn write_html_table_rows(
  out : StringBuilder,
  rows : Array[(String, Int32)],
  total : Int32,
  empty_msg : String,
) -> Unit {
  if rows.is_empty() {
    out.write_string(
      "<tr><td colspan=\"3\" class=\"muted\">\{html_escape(empty_msg)}</td></tr>",
    )
    return
  }
  for row in rows {
    let key = html_escape(row.0)
    let pct = dashboard_percent(row.1, total)
    out.write_string(
      "<tr data-filter-row=\"true\"><td><code>\{key}</code></td><td class=\"num\">\{row.1}</td><td class=\"num muted\">\{pct}</td></tr>",
    )
  }
}

///|
fn write_html_head(out : StringBuilder, safe_title : String) -> Unit {
  out.write_string(
    "<!DOCTYPE html><html lang=\"en\"><head><meta charset=\"utf-8\">",
  )
  out.write_string(
    "<meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">",
  )
  out.write_string("<title>\{safe_title}</title>")
  out.write_string(
    "<style>:root{color-scheme:dark;--bg:#020617;--card:#0f172a;--border:#1e293b;--text:#e2e8f0;--muted:#94a3b8;--accent:#38bdf8;--err:#f87171;--ok:#34d399}*{box-sizing:border-box}body{margin:0;font-family:system-ui,-apple-system,Segoe UI,Roboto,sans-serif;background:var(--bg);color:var(--text);line-height:1.5}header{padding:20px 28px;border-bottom:1px solid var(--border);display:flex;flex-wrap:wrap;gap:12px;align-items:center;justify-content:space-between}h1{margin:0;font-size:20px}main{max-width:1200px;margin:0 auto;padding:24px;display:grid;gap:20px}.kpis{display:grid;grid-template-columns:repeat(auto-fit,minmax(165px,1fr));gap:14px}.card{background:var(--card);border:1px solid var(--border);border-radius:10px;padding:16px}.kpi-label{font-size:12px;color:var(--muted);text-transform:uppercase;letter-spacing:.05em}.kpi-val{font-size:24px;font-weight:700;margin-top:4px}.kpi-sub{font-size:12px;color:var(--muted);margin-top:2px}.grid2{display:grid;grid-template-columns:repeat(auto-fit,minmax(360px,1fr));gap:18px}.chart-svg{width:100%;height:auto;display:block}h2{margin:0 0 12px;font-size:15px;color:#f8fafc}table{width:100%;border-collapse:collapse;font-size:13px}th,td{padding:8px 10px;border-bottom:1px solid var(--border);text-align:left}th{color:var(--muted);font-weight:600}.num{text-align:right;font-variant-numeric:tabular-nums}.muted{color:var(--muted)}.pos{color:var(--err)}.neg{color:var(--ok)}code{font-family:ui-monospace,SFMono-Regular,Consolas,monospace;font-size:12px;word-break:break-all}.toolbar{display:flex;flex-wrap:wrap;gap:10px;align-items:center}input{background:#020617;color:var(--text);border:1px solid var(--border);border-radius:6px;padding:8px 12px;font-size:13px;min-width:240px}button{background:#0284c7;color:#fff;border:0;border-radius:6px;padding:8px 14px;font-size:13px;cursor:pointer}.pill{background:#1e293b;color:var(--accent);padding:3px 10px;border-radius:999px;font-size:12px}pre{background:#020617;border:1px solid var(--border);border-radius:8px;padding:12px;overflow:auto;font-size:12px}@media (prefers-color-scheme:light){:root{color-scheme:light;--bg:#f8fafc;--card:#ffffff;--border:#e2e8f0;--text:#0f172a;--muted:#64748b;--accent:#0369a1;--err:#dc2626;--ok:#059669}input,pre{background:#f1f5f9}h2{color:#0f172a}.pill{background:#e2e8f0}button{background:#0369a1}}@media (max-width:720px){header{padding:14px 16px}main{padding:14px;gap:14px}.grid2{grid-template-columns:1fr}table{display:block;overflow-x:auto;white-space:nowrap}input{min-width:0;width:100%}.toolbar{flex-direction:column;align-items:stretch}}</style>",
  )
  out.write_string("</head><body>")
}

///|
/// Render a self-contained, zero-CDN HTML5 observability dashboard from `Stats`.
/// When `live_api` is true, the embedded query explorer fetches `/api/query?q=...`
/// from `loglens serve`.
pub fn html_dashboard(
  stats : Stats,
  title~ : String = "LogLens Report",
  live_api~ : Bool = false,
) -> String {
  let safe_title = html_escape(title)
  let err_pct = dashboard_percent(stats.error_count, stats.total)
  let static_pct = dashboard_percent(stats.static_requests, stats.total)
  let safe_json = json_script_safe(json_report(stats))
  let out = StringBuilder()
  write_html_head(out, safe_title)
  out.write_string("<header><div><h1>\{safe_title}</h1>")
  if live_api {
    out.write_string("<span class=\"pill\">Live Server API</span>")
  } else {
    out.write_string("<span class=\"pill\">Static Snapshot</span>")
  }
  out.write_string(
    "</div><div class=\"toolbar\"><input id=\"filter-input\" type=\"search\" placeholder=\"Filter paths, hosts, or statuses...\"></div></header><main>",
  )
  // KPI grid
  out.write_string("<section class=\"kpis\">")
  out.write_string(
    "<div class=\"card\"><div class=\"kpi-label\">Valid Requests</div><div class=\"kpi-val\">\{stats.total}</div><div class=\"kpi-sub\">Malformed: \{stats.malformed}</div></div>",
  )
  out.write_string(
    "<div class=\"card\"><div class=\"kpi-label\">Bandwidth</div><div class=\"kpi-val\">\{format_bytes_human(stats.total_bytes)}</div><div class=\"kpi-sub\">\{stats.total_bytes} B</div></div>",
  )
  out.write_string(
    "<div class=\"card\"><div class=\"kpi-label\">4xx / 5xx Errors</div><div class=\"kpi-val\">\{stats.error_count}</div><div class=\"kpi-sub\">Rate: \{err_pct}</div></div>",
  )
  out.write_string(
    "<div class=\"card\"><div class=\"kpi-label\">404 Not Found</div><div class=\"kpi-val\">\{stats.not_found}</div><div class=\"kpi-sub\">Distinct paths: \{stats.unique_paths}</div></div>",
  )
  out.write_string(
    "<div class=\"card\"><div class=\"kpi-label\">Static Requests</div><div class=\"kpi-val\">\{stats.static_requests}</div><div class=\"kpi-sub\">Share: \{static_pct}</div></div>",
  )
  out.write_string(
    "<div class=\"card\"><div class=\"kpi-label\">Unique Hosts</div><div class=\"kpi-val\">\{stats.unique_ips}</div><div class=\"kpi-sub\">Distinct client IPs</div></div>",
  )
  out.write_string("</section>")
  // Charts
  out.write_string("<section class=\"grid2\">")
  out.write_string("<div class=\"card\"><h2>Hourly Traffic</h2>")
  out.write_string(svg_hourly_chart(stats.hourly))
  out.write_string("</div><div class=\"card\"><h2>Status Distribution</h2>")
  out.write_string(svg_status_chart(stats.status_counts))
  out.write_string("</div></section>")
  // Tables
  out.write_string("<section class=\"grid2\">")
  out.write_string(
    "<div class=\"card\"><h2>Top Paths</h2><table><thead><tr><th>Path</th><th class=\"num\">Hits</th><th class=\"num\">Share</th></tr></thead><tbody>",
  )
  write_html_table_rows(out, stats.top_paths, stats.total, "No request paths")
  out.write_string("</tbody></table></div>")
  out.write_string(
    "<div class=\"card\"><h2>Top Hosts</h2><table><thead><tr><th>Host</th><th class=\"num\">Hits</th><th class=\"num\">Share</th></tr></thead><tbody>",
  )
  write_html_table_rows(out, stats.top_ips, stats.total, "No client hosts")
  out.write_string("</tbody></table></div></section>")
  // Status & Malformed
  out.write_string("<section class=\"grid2\">")
  out.write_string(
    "<div class=\"card\"><h2>Status Codes</h2><table><thead><tr><th>Status</th><th class=\"num\">Hits</th><th class=\"num\">Share</th></tr></thead><tbody>",
  )
  write_html_table_rows(
    out,
    stats.status_counts,
    stats.total,
    "No status codes",
  )
  out.write_string("</tbody></table></div>")
  out.write_string(
    "<div class=\"card\"><h2>Malformed Reasons</h2><table><thead><tr><th>Issue</th><th class=\"num\">Count</th><th class=\"num\">Share</th></tr></thead><tbody>",
  )
  write_html_table_rows(
    out,
    stats.issues,
    stats.malformed,
    "No malformed lines",
  )
  out.write_string("</tbody></table></div></section>")
  // Method / referer / agent panels: only present for dialects that carry them
  // (CLF Combined, JSON with the nginx keys), so a plain CLF log adds no empty
  // cards.
  if stats.method_counts.length() > 0 ||
    stats.referrer_counts.length() > 0 ||
    stats.agent_counts.length() > 0 {
    out.write_string("<section class=\"grid2\">")
    if stats.method_counts.length() > 0 {
      out.write_string(
        "<div class=\"card\"><h2>Methods</h2><table><thead><tr><th>Method</th><th class=\"num\">Hits</th><th class=\"num\">Share</th></tr></thead><tbody>",
      )
      write_html_table_rows(out, stats.method_counts, stats.total, "No methods")
      out.write_string("</tbody></table></div>")
    }
    if stats.referrer_counts.length() > 0 {
      out.write_string(
        "<div class=\"card\"><h2>Top Referers</h2><table><thead><tr><th>Referer</th><th class=\"num\">Hits</th><th class=\"num\">Share</th></tr></thead><tbody>",
      )
      write_html_table_rows(
        out,
        stats.referrer_counts,
        stats.total,
        "No referers",
      )
      out.write_string("</tbody></table></div>")
    }
    if stats.agent_counts.length() > 0 {
      out.write_string(
        "<div class=\"card\"><h2>Top User Agents</h2><table><thead><tr><th>Agent</th><th class=\"num\">Hits</th><th class=\"num\">Share</th></tr></thead><tbody>",
      )
      write_html_table_rows(
        out,
        stats.agent_counts,
        stats.total,
        "No user agents",
      )
      out.write_string("</tbody></table></div>")
    }
    out.write_string("</section>")
  }
  if live_api {
    out.write_string(
      "<section class=\"card\"><h2>Query DSL Explorer</h2><div class=\"toolbar\"><input id=\"q-input\" type=\"text\" value=\"status >= 400 | group by path | top 10 by requests\"><button id=\"q-run\" type=\"button\">Run Query</button></div><pre id=\"q-out\">Click Run Query to execute against /api/query</pre></section>",
    )
  }
  out.write_string(
    "<script id=\"loglens-data\" type=\"application/json\">\{safe_json}</script>",
  )
  out.write_string(
    "<script>const fi=document.getElementById('filter-input');if(fi){fi.addEventListener('input',()=>{const q=fi.value.toLowerCase();document.querySelectorAll('tr[data-filter-row]').forEach(r=>{r.style.display=r.textContent.toLowerCase().includes(q)?'':'none';});});}",
  )
  if live_api {
    out.write_string(
      "const qb=document.getElementById('q-run'),qi=document.getElementById('q-input'),qo=document.getElementById('q-out');if(qb&&qi&&qo){qb.addEventListener('click',async()=>{qo.textContent='Running...';try{const res=await fetch('/api/query?q='+encodeURIComponent(qi.value));qo.textContent=await res.text();}catch(e){qo.textContent=String(e);}});}",
    )
  }
  out.write_string("</script></body></html>")
  out.to_string()
}

///|
fn repeat_char(c : Char, count : Int32) -> String {
  let out = StringBuilder()
  let mut i = 0
  while i < count {
    out.write_char(c)
    i += 1
  }
  out.to_string()
}

///|
fn fit_text(text : String, max_len : Int32) -> String {
  if max_len <= 0 {
    return ""
  }
  if text.length() <= max_len {
    return text
  }
  if max_len <= 3 {
    return text[:max_len].to_owned()
  }
  text[:max_len - 3].to_owned() + "..."
}

///|
fn tui_box_line(inner : String, inner_width : Int32) -> String {
  let fitted = fit_text(inner, inner_width)
  let pad = inner_width - fitted.length()
  "│ " + fitted + repeat_char(' ', pad) + " │"
}

///|
fn tui_bar(value : Int32, max_val : Int32, width : Int32) -> String {
  if width <= 0 {
    return ""
  }
  if max_val <= 0 || value <= 0 {
    return repeat_char(' ', width)
  }
  let filled = (value.to_int64() * width.to_int64() / max_val.to_int64()).to_int()
  let clamped = if filled < 1 {
    1
  } else if filled > width {
    width
  } else {
    filled
  }
  repeat_char('█', clamped) + repeat_char('·', width - clamped)
}

///|
/// Render a clean box-drawn terminal TUI dashboard for `Stats` bounded to
/// `width` columns (minimum 48).
pub fn ansi_tui_dashboard(stats : Stats, width~ : Int32 = 80) -> String {
  let total_w = if width < 48 { 48 } else { width }
  let inner_w = total_w - 4
  let top_border = "┌" + repeat_char('─', total_w - 2) + "┐"
  let mid_border = "├" + repeat_char('─', total_w - 2) + "┤"
  let bot_border = "└" + repeat_char('─', total_w - 2) + "┘"
  let out = StringBuilder()
  out.write_string(top_border)
  out.write_char('\n')
  out.write_string(
    tui_box_line(
      "LogLens TUI Dashboard  |  valid=\{stats.total}  malformed=\{stats.malformed}  bytes=\{format_bytes_human(stats.total_bytes)}",
      inner_w,
    ),
  )
  out.write_char('\n')
  out.write_string(
    tui_box_line(
      "errors=\{stats.error_count} (\{dashboard_percent(stats.error_count, stats.total)})  404=\{stats.not_found}  static=\{stats.static_requests}  hosts=\{stats.unique_ips}  paths=\{stats.unique_paths}",
      inner_w,
    ),
  )
  out.write_char('\n')
  out.write_string(mid_border)
  out.write_char('\n')
  out.write_string(tui_box_line("Hourly Traffic (req / err)", inner_w))
  out.write_char('\n')
  if stats.hourly.is_empty() {
    out.write_string(tui_box_line("  (no timestamped entries)", inner_w))
    out.write_char('\n')
  } else {
    let mut max_h = 1
    for row in stats.hourly {
      if row.1 > max_h {
        max_h = row.1
      }
    }
    let bar_w = if inner_w > 28 { inner_w - 26 } else { 10 }
    for row in stats.hourly {
      let hh = if row.0 < 10 { "0\{row.0}" } else { row.0.to_string() }
      let bar = tui_bar(row.1, max_h, bar_w)
      out.write_string(
        tui_box_line("  \{hh}:00  \{bar}  \{row.1} (\{row.2} err)", inner_w),
      )
      out.write_char('\n')
    }
  }
  out.write_string(mid_border)
  out.write_char('\n')
  out.write_string(tui_box_line("Top Paths", inner_w))
  out.write_char('\n')
  if stats.top_paths.is_empty() {
    out.write_string(tui_box_line("  (none)", inner_w))
    out.write_char('\n')
  } else {
    let mut max_p = 1
    for row in stats.top_paths {
      if row.1 > max_p {
        max_p = row.1
      }
    }
    let key_w = if inner_w > 44 { 24 } else { 14 }
    let bar_w = if inner_w > key_w + 16 { inner_w - key_w - 14 } else { 8 }
    for row in stats.top_paths {
      let k = fit_text(row.0, key_w)
      let pad = repeat_char(' ', key_w - k.length())
      let bar = tui_bar(row.1, max_p, bar_w)
      out.write_string(tui_box_line("  \{k}\{pad}  \{bar}  \{row.1}", inner_w))
      out.write_char('\n')
    }
  }
  if !stats.issues.is_empty() {
    out.write_string(mid_border)
    out.write_char('\n')
    out.write_string(tui_box_line("Malformed Reasons", inner_w))
    out.write_char('\n')
    for row in stats.issues {
      out.write_string(tui_box_line("  \{row.0}: \{row.1}", inner_w))
      out.write_char('\n')
    }
  }
  out.write_string(bot_border)
  out.to_string()
}

///|
fn format_signed_bps(bps : Int32?) -> String {
  match bps {
    None => "n/a"
    Some(v) => if v > 0 { "+\{v} bps" } else { "\{v} bps" }
  }
}

///|
fn comparison_row_color(bps : Int32?) -> String {
  match bps {
    Some(v) =>
      if v > 0 {
        "#f87171"
      } else if v < 0 {
        "#34d399"
      } else {
        "#94a3b8"
      }
    None => "#64748b"
  }
}

///|
fn abs_int64(v : Int32) -> Int64 {
  let wide = v.to_int64()
  if wide < 0L {
    -wide
  } else {
    wide
  }
}

///|
/// Render a self-contained inline SVG bar chart of deployment 5xx rate changes
/// (`change_bps`), highlighting regressions in red and improvements in green.
pub fn svg_comparison_chart(rows : Array[PathComparison]) -> String {
  if rows.is_empty() {
    return "<svg class=\"chart-svg\" viewBox=\"0 0 760 140\" role=\"img\" aria-label=\"Deployment 5xx delta chart\"><rect x=\"0\" y=\"0\" width=\"760\" height=\"140\" rx=\"8\" fill=\"#0f172a\"/><text x=\"380\" y=\"75\" text-anchor=\"middle\" fill=\"#64748b\" font-size=\"14\">No comparable paths</text></svg>"
  }
  let limit = if rows.length() > 10 { 10 } else { rows.length() }
  let mut max_abs = 1L
  for i in 0..<limit {
    match rows[i].change_bps {
      Some(v) => {
        let a = abs_int64(v)
        if a > max_abs {
          max_abs = a
        }
      }
      None => ()
    }
  }
  let height = 28 + limit * 28
  let out = StringBuilder()
  out.write_string(
    "<svg class=\"chart-svg\" viewBox=\"0 0 760 \{height}\" role=\"img\" aria-label=\"Deployment 5xx delta chart\">",
  )
  out.write_string(
    "<rect x=\"0\" y=\"0\" width=\"760\" height=\"\{height}\" rx=\"8\" fill=\"#0f172a\"/>",
  )
  let max_bar_w = 420L
  for i in 0..<limit {
    let row = rows[i]
    let y = 16 + i * 28
    let label = html_escape(fit_text(row.path, 26))
    let color = comparison_row_color(row.change_bps)
    let delta_text = format_signed_bps(row.change_bps)
    let bar_w = match row.change_bps {
      Some(v) => {
        let a = abs_int64(v)
        if a == 0L {
          4
        } else {
          let scaled = (a * max_bar_w / max_abs).to_int()
          if scaled < 6 {
            6
          } else {
            scaled
          }
        }
      }
      None => 0
    }
    out.write_string(
      "<text x=\"210\" y=\"\{y + 14}\" text-anchor=\"end\" fill=\"#e2e8f0\" font-size=\"12\" font-family=\"monospace\">\{label}</text>",
    )
    out.write_string(
      "<rect x=\"222\" y=\"\{y}\" width=\"\{max_bar_w}\" height=\"18\" rx=\"4\" fill=\"#1e293b\"/>",
    )
    if bar_w > 0 {
      out.write_string(
        "<rect x=\"222\" y=\"\{y}\" width=\"\{bar_w}\" height=\"18\" rx=\"4\" fill=\"\{color}\"/>",
      )
    }
    out.write_string(
      "<text x=\"654\" y=\"\{y + 14}\" fill=\"#cbd5e1\" font-size=\"12\" font-family=\"monospace\">\{delta_text}</text>",
    )
  }
  out.write_string("</svg>")
  out.to_string()
}

///|
/// Render a self-contained HTML5 deployment comparison report from `Comparison`.
pub fn html_comparison(
  comparison : Comparison,
  title~ : String = "LogLens Deployment Comparison",
) -> String {
  let safe_title = html_escape(title)
  let mut before_req_total = 0L
  let mut before_err_total = 0L
  let mut after_req_total = 0L
  let mut after_err_total = 0L
  let mut regressions = 0
  let mut improvements = 0
  for row in comparison.rows {
    before_req_total += row.before_requests.to_int64()
    before_err_total += row.before_errors.to_int64()
    after_req_total += row.after_requests.to_int64()
    after_err_total += row.after_errors.to_int64()
    match row.change_bps {
      Some(v) =>
        if v > 0 {
          regressions += 1
        } else if v < 0 {
          improvements += 1
        }
      None => ()
    }
  }
  let safe_json = json_script_safe(json_comparison(comparison))
  let out = StringBuilder()
  write_html_head(out, safe_title)
  out.write_string("<header><div><h1>\{safe_title}</h1>")
  out.write_string("<span class=\"pill\">Deployment Diff</span>")
  out.write_string(
    "</div><div class=\"toolbar\"><input id=\"filter-input\" type=\"search\" placeholder=\"Filter paths...\"></div></header><main>",
  )
  out.write_string("<section class=\"kpis\">")
  out.write_string(
    "<div class=\"card\"><div class=\"kpi-label\">Tracked Paths</div><div class=\"kpi-val\">\{comparison.rows.length()}</div><div class=\"kpi-sub\">Regressions: \{regressions} / Improved: \{improvements}</div></div>",
  )
  out.write_string(
    "<div class=\"card\"><div class=\"kpi-label\">Before 5xx / Req</div><div class=\"kpi-val\">\{before_err_total} / \{before_req_total}</div><div class=\"kpi-sub\">Malformed: \{comparison.before_malformed}</div></div>",
  )
  out.write_string(
    "<div class=\"card\"><div class=\"kpi-label\">After 5xx / Req</div><div class=\"kpi-val\">\{after_err_total} / \{after_req_total}</div><div class=\"kpi-sub\">Malformed: \{comparison.after_malformed}</div></div>",
  )
  out.write_string("</section>")
  out.write_string("<section class=\"card\"><h2>5xx Rate Delta (bps)</h2>")
  out.write_string(svg_comparison_chart(comparison.rows))
  out.write_string("</section>")
  out.write_string(
    "<section class=\"card\"><h2>Path Comparison</h2><table><thead><tr><th>Path</th><th class=\"num\">Before (5xx/Req)</th><th class=\"num\">After (5xx/Req)</th><th class=\"num\">Change (bps)</th></tr></thead><tbody>",
  )
  if comparison.rows.is_empty() {
    out.write_string(
      "<tr><td colspan=\"4\" class=\"muted\">No paths compared</td></tr>",
    )
  } else {
    for row in comparison.rows {
      let delta_cls = match row.change_bps {
        Some(v) =>
          if v > 0 {
            "num pos"
          } else if v < 0 {
            "num neg"
          } else {
            "num muted"
          }
        None => "num muted"
      }
      out.write_string(
        "<tr data-filter-row=\"true\"><td><code>\{html_escape(row.path)}</code></td><td class=\"num\">\{row.before_errors}/\{row.before_requests}</td><td class=\"num\">\{row.after_errors}/\{row.after_requests}</td><td class=\"\{delta_cls}\">\{format_signed_bps(row.change_bps)}</td></tr>",
      )
    }
  }
  out.write_string("</tbody></table></section>")
  out.write_string(
    "<script id=\"loglens-data\" type=\"application/json\">\{safe_json}</script>",
  )
  out.write_string(
    "<script>const fi=document.getElementById('filter-input');if(fi){fi.addEventListener('input',()=>{const q=fi.value.toLowerCase();document.querySelectorAll('tr[data-filter-row]').forEach(r=>{r.style.display=r.textContent.toLowerCase().includes(q)?'':'none';});});}</script></body></html>",
  )
  out.to_string()
}

///|
/// Render a box-drawn terminal comparison dashboard for `Comparison` bounded to
/// `width` columns (minimum 48).
pub fn ansi_tui_comparison(
  comparison : Comparison,
  width~ : Int32 = 80,
) -> String {
  let total_w = if width < 48 { 48 } else { width }
  let inner_w = total_w - 4
  let top_border = "┌" + repeat_char('─', total_w - 2) + "┐"
  let mid_border = "├" + repeat_char('─', total_w - 2) + "┤"
  let bot_border = "└" + repeat_char('─', total_w - 2) + "┘"
  let out = StringBuilder()
  out.write_string(top_border)
  out.write_char('\n')
  out.write_string(
    tui_box_line(
      "LogLens 5xx Comparison  |  paths=\{comparison.rows.length()}  malformed=\{comparison.before_malformed}->\{comparison.after_malformed}",
      inner_w,
    ),
  )
  out.write_char('\n')
  out.write_string(mid_border)
  out.write_char('\n')
  if comparison.rows.is_empty() {
    out.write_string(tui_box_line("  (no paths compared)", inner_w))
    out.write_char('\n')
  } else {
    let mut max_abs = 1L
    for row in comparison.rows {
      match row.change_bps {
        Some(v) => {
          let a = abs_int64(v)
          if a > max_abs {
            max_abs = a
          }
        }
        None => ()
      }
    }
    let key_w = if inner_w > 50 { 22 } else { 14 }
    let bar_w = if inner_w > key_w + 30 { inner_w - key_w - 28 } else { 8 }
    for row in comparison.rows {
      let k = fit_text(row.path, key_w)
      let pad = repeat_char(' ', key_w - k.length())
      let mag = match row.change_bps {
        Some(v) => abs_int64(v).to_int()
        None => 0
      }
      let bar = tui_bar(mag, max_abs.to_int(), bar_w)
      let delta = format_signed_bps(row.change_bps)
      out.write_string(
        tui_box_line(
          "  \{k}\{pad}  \{bar}  \{row.before_errors}/\{row.before_requests}->\{row.after_errors}/\{row.after_requests} \{delta}",
          inner_w,
        ),
      )
      out.write_char('\n')
    }
  }
  out.write_string(bot_border)
  out.to_string()
}

///|
/// Render a self-contained HTML5 table view for `QueryTable` with XSS-safe cell
/// escaping and embedded machine-readable JSON.
pub fn html_query_table(
  table : QueryTable,
  title~ : String = "LogLens Query Result",
) -> String {
  let safe_title = html_escape(title)
  let safe_json = json_script_safe(json_query_table(table))
  let out = StringBuilder()
  write_html_head(out, safe_title)
  out.write_string("<header><div><h1>\{safe_title}</h1>")
  out.write_string("<span class=\"pill\">Query DSL</span>")
  out.write_string(
    "</div><div class=\"toolbar\"><input id=\"filter-input\" type=\"search\" placeholder=\"Filter result rows...\"></div></header><main>",
  )
  out.write_string("<section class=\"kpis\">")
  out.write_string(
    "<div class=\"card\"><div class=\"kpi-label\">Matched Entries</div><div class=\"kpi-val\">\{table.matched_entries}</div><div class=\"kpi-sub\">Total scanned: \{table.total_entries}</div></div>",
  )
  out.write_string(
    "<div class=\"card\"><div class=\"kpi-label\">Result Rows</div><div class=\"kpi-val\">\{table.rows.length()}</div><div class=\"kpi-sub\">Malformed skipped: \{table.malformed}</div></div>",
  )
  out.write_string("</section>")
  out.write_string(
    "<section class=\"card\"><h2>Result Table</h2><table><thead><tr>",
  )
  for col in table.columns {
    out.write_string("<th>\{html_escape(col)}</th>")
  }
  out.write_string("</tr></thead><tbody>")
  if table.rows.is_empty() {
    let span = if table.columns.is_empty() { 1 } else { table.columns.length() }
    out.write_string(
      "<tr><td colspan=\"\{span}\" class=\"muted\">No matching rows</td></tr>",
    )
  } else {
    for row in table.rows {
      out.write_string("<tr data-filter-row=\"true\">")
      for cell in row {
        out.write_string("<td><code>\{html_escape(cell)}</code></td>")
      }
      out.write_string("</tr>")
    }
  }
  out.write_string("</tbody></table></section>")
  out.write_string(
    "<script id=\"loglens-data\" type=\"application/json\">\{safe_json}</script>",
  )
  out.write_string(
    "<script>const fi=document.getElementById('filter-input');if(fi){fi.addEventListener('input',()=>{const q=fi.value.toLowerCase();document.querySelectorAll('tr[data-filter-row]').forEach(r=>{r.style.display=r.textContent.toLowerCase().includes(q)?'':'none';});});}</script></body></html>",
  )
  out.to_string()
}

///|
/// Escape text for embedding in markup or in an attribute value.
///
/// Request paths are attacker-controlled: a path can carry `<script>`, an
/// ampersand, or a quote that would break out of an attribute. Every value that
/// reaches the document goes through here, control characters are dropped
/// rather than emitted.
pub fn html_escape(text : String) -> String {
  let out = StringBuilder()
  for c in text {
    match c {
      '&' => out.write_string("&amp;")
      '<' => out.write_string("&lt;")
      '>' => out.write_string("&gt;")
      '"' => out.write_string("&quot;")
      '\'' => out.write_string("&#39;")
      _ =>
        if c.to_int() < 0x20 || c.to_int() == 0x7f {
          ()
        } else {
          out.write_char(c)
        }
    }
  }
  out.to_string()
}

///|
/// Byte count in binary units, one decimal place. Historical name for
/// `format_bytes_human`; kept so existing callers keep compiling.
pub fn human_bytes(n : Int64) -> String {
  format_bytes_human(n)
}

///|
/// Static report for `--html`: the same document the dashboard serves, rendered
/// for a file on disk. `live_api=false` keeps it self-contained -- there is no
/// server behind a saved page, so the query explorer must not call one.
pub fn html_report(stats : Stats, source : String) -> String {
  html_dashboard(stats, title="loglens - \{source}", live_api=false)
}
