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
fn tenths(n : Int64, unit : Int64) -> String {
  let t = n * 10L / unit
  "\{t / 10L}.\{t % 10L}"
}

///|
/// Byte count in binary units, one decimal place. Integer math only: a 64-bit
/// total must never round-trip through a float on its way to the page.
pub fn human_bytes(n : Int64) -> String {
  if n < 1024L {
    "\{n} B"
  } else if n < 1048576L {
    "\{tenths(n, 1024L)} KiB"
  } else if n < 1073741824L {
    "\{tenths(n, 1048576L)} MiB"
  } else {
    "\{tenths(n, 1073741824L)} GiB"
  }
}

///|
fn percent_text(count : Int32, total : Int32) -> String {
  if total <= 0 {
    return "0.0%"
  }
  let t = count.to_int64() * 1000L / total.to_int64()
  "\{t / 10L}.\{t % 10L}%"
}

///|
/// Requests per hour as an inline SVG bar chart. The error portion of each hour
/// is drawn as a red cap so a 5xx burst is visible without hovering.
fn hourly_chart(stats : Stats) -> String {
  let slots : Map[Int32, (Int32, Int32)] = Map([])
  for row in stats.hourly {
    slots.set(row.0, (row.1, row.2))
  }
  let mut peak : Int64 = 1L
  for row in stats.hourly {
    let r = row.1.to_int64()
    if r > peak {
      peak = r
    }
  }
  let out = StringBuilder()
  out.write_string(
    "<svg class=\"chart\" viewBox=\"0 0 640 180\" preserveAspectRatio=\"none\" role=\"img\" aria-label=\"requests per hour of day\">",
  )
  for hour in 0..<24 {
    let (requests, errors) = slots.get_or_default(hour, (0, 0))
    let x = 10 + hour * 26
    if requests > 0 {
      let height = (requests.to_int64() * 120L / peak).to_int()
      let y = 150 - height
      let error_height = if errors == 0 {
        0
      } else {
        (errors.to_int64() * height.to_int64() / requests.to_int64()).to_int()
      }
      out.write_string(
        "<rect class=\"bar\" x=\"\{x}\" y=\"\{y}\" width=\"18\" height=\"\{height}\"><title>\{hour}:00 — \{requests} requests, \{errors} errors</title></rect>",
      )
      if error_height > 0 {
        out.write_string(
          "<rect class=\"bar-error\" x=\"\{x}\" y=\"\{150 - error_height}\" width=\"18\" height=\"\{error_height}\"></rect>",
        )
      }
    }
    out.write_string(
      "<text class=\"tick\" x=\"\{x + 9}\" y=\"168\">\{hour}</text>",
    )
  }
  out.write_string("</svg>")
  out.to_string()
}

///|
fn card(label : String, value : String, hint : String) -> String {
  "<div class=\"card\"><div class=\"label\">\{label}</div><div class=\"value\">\{value}</div><div class=\"hint\">\{hint}</div></div>"
}

///|
fn table_html(
  title : String,
  rows : Array[(String, Int32)],
  total : Int32,
  key_header : String,
) -> String {
  let out = StringBuilder()
  out.write_string("<section><h2>\{title}</h2>")
  if rows.length() == 0 {
    out.write_string("<p class=\"empty\">none</p></section>")
    return out.to_string()
  }
  out.write_string(
    "<table><thead><tr><th>\{key_header}</th><th class=\"num\">hits</th><th class=\"num\">share</th></tr></thead><tbody>",
  )
  for row in rows {
    out.write_string(
      "<tr><td class=\"key\">\{html_escape(row.0)}</td><td class=\"num\">\{row.1}</td><td class=\"num\">\{percent_text(row.1, total)}</td></tr>",
    )
  }
  out.write_string("</tbody></table></section>")
  out.to_string()
}

///|
/// Self-contained HTML dashboard: inline CSS, inline SVG, no scripts, no
/// external assets. The document can be opened from disk, attached to a ticket,
/// or served as a static file, and it renders identically in every browser.
pub fn html_report(stats : Stats, source : String) -> String {
  let out = StringBuilder()
  out.write_string("<!doctype html>\n<html lang=\"en\">\n<head>\n")
  out.write_string("<meta charset=\"utf-8\">\n")
  out.write_string(
    "<meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">\n",
  )
  out.write_string("<title>loglens — \{html_escape(source)}</title>\n")
  out.write_string(
    "<style>\n:root{--bg:#0f1115;--panel:#171a21;--line:#262b36;--fg:#e6e9ef;--dim:#98a2b3;--accent:#6ea8fe;--bad:#f87171}\n*{box-sizing:border-box}\nbody{margin:0;padding:32px;background:var(--bg);color:var(--fg);font:14px/1.55 ui-sans-serif,system-ui,-apple-system,Segoe UI,Roboto,sans-serif}\nh1{font-size:20px;margin:0 0 4px}\n.meta{color:var(--dim);font-size:12px;margin-bottom:24px}\n.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(150px,1fr));gap:12px;margin-bottom:28px}\n.card{background:var(--panel);border:1px solid var(--line);border-radius:10px;padding:14px}\n.label{color:var(--dim);font-size:11px;text-transform:uppercase;letter-spacing:.08em}\n.value{font-size:22px;font-variant-numeric:tabular-nums;margin-top:6px}\n.hint{color:var(--dim);font-size:11px;margin-top:2px}\nsection{margin-bottom:28px}\nh2{font-size:13px;text-transform:uppercase;letter-spacing:.08em;color:var(--dim);margin:0 0 10px}\ntable{width:100%;border-collapse:collapse}\nth,td{text-align:left;padding:6px 8px;border-bottom:1px solid var(--line)}\nth{color:var(--dim);font-weight:500;font-size:11px;text-transform:uppercase;letter-spacing:.06em}\ntd.num,th.num{text-align:right;font-variant-numeric:tabular-nums}\ntd.key{font-family:ui-monospace,SFMono-Regular,Menlo,monospace;font-size:12.5px;word-break:break-all}\n.chart{width:100%;height:180px;background:var(--panel);border:1px solid var(--line);border-radius:10px}\n.bar{fill:var(--accent);opacity:.75}\n.bar-error{fill:var(--bad)}\n.tick{fill:var(--dim);font-size:9px;text-anchor:middle}\n.empty{color:var(--dim)}\nfooter{color:var(--dim);font-size:11px;border-top:1px solid var(--line);padding-top:12px}\n@media (prefers-color-scheme:light){:root{--bg:#f8fafc;--panel:#ffffff;--line:#e2e8f0;--fg:#0f172a;--dim:#64748b;--accent:#0369a1;--bad:#dc2626}}\n@media (max-width:720px){body{padding:16px}table{display:block;overflow-x:auto;white-space:nowrap}}\n</style>\n</head>\n<body>\n",
  )
  out.write_string("<h1>loglens report</h1>\n")
  out.write_string(
    "<div class=\"meta\">source: <span class=\"key\">\{html_escape(source)}</span> · requests \{stats.total} · \{(stats.total - stats.malformed)} parsed</div>\n",
  )
  out.write_string("<div class=\"grid\">\n")
  out.write_string(card("requests", "\{stats.total}", "parsed lines"))
  out.write_string(
    card("malformed", "\{stats.malformed}", "excluded from stats"),
  )
  out.write_string(
    card(
      "errors 4xx+",
      "\{stats.error_count}",
      percent_text(stats.error_count, stats.total),
    ),
  )
  out.write_string(
    card(
      "not found",
      "\{stats.not_found}",
      percent_text(stats.not_found, stats.total),
    ),
  )
  out.write_string(
    card("traffic", human_bytes(stats.total_bytes), "CLF byte field"),
  )
  out.write_string(
    card("unique IPs", "\{stats.unique_ips}", "client addresses"),
  )
  out.write_string(
    card("unique paths", "\{stats.unique_paths}", "request URLs"),
  )
  out.write_string(card("static", "\{stats.static_requests}", "by extension"))
  out.write_string("</div>\n")
  out.write_string("<section><h2>requests per hour</h2>\n")
  out.write_string(hourly_chart(stats))
  out.write_string("\n</section>\n")
  out.write_string(
    table_html("status codes", stats.status_counts, stats.total, "status"),
  )
  out.write_string(
    table_html("top paths", stats.top_paths, stats.total, "path"),
  )
  out.write_string(table_html("top hosts", stats.top_ips, stats.total, "host"))
  if stats.method_counts.length() > 0 {
    out.write_string(
      table_html("methods", stats.method_counts, stats.total, "method"),
    )
  }
  if stats.referrer_counts.length() > 0 {
    out.write_string(
      table_html("top referers", stats.referrer_counts, stats.total, "referer"),
    )
  }
  if stats.agent_counts.length() > 0 {
    out.write_string(
      table_html("top user agents", stats.agent_counts, stats.total, "agent"),
    )
  }
  out.write_string(
    table_html("malformed by reason", stats.issues, stats.malformed, "reason"),
  )
  out.write_string(
    "<footer>generated by loglens · conformance view and JSON output available from the CLI</footer>\n",
  )
  out.write_string("</body>\n</html>\n")
  out.to_string()
}
