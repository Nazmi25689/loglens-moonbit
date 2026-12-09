///|
fn usage(to_stderr : Bool) -> Unit {
  let lines = [
    "loglens - Common Log Format analyzer & query toolkit (MoonBit)", "usage: loglens [analyze] [--json|--html|--tui] [--out FILE] [--top N] [--format X] [--conformance] <access.log>",
    "       loglens query '<expr>' [--json|--html] [--out FILE] [--format X] [--max-index-bytes N] <access.log>",
    "       loglens compare [--json|--html|--tui] [--out FILE] [--top N] <before.log> <after.log>",
    "       loglens serve [--port N] [--format X] [--max-index-bytes N] <access.log>",
    "", "  --json                 machine-readable JSON output instead of text",
    "  --html                 self-contained HTML5 dashboard with inline SVG charts",
    "  --tui                  box-drawn terminal dashboard", "  --out FILE             write report output to FILE instead of stdout",
    "  --top N                rows shown in rankings and comparisons (default 10; 0 = all)",
    "  --format X             input dialect: clf, json, nginx-error, caddy, traefik, alb, or auto",
    "  --query EXPR           run a query DSL expression against the input log",
    "  --max-index-bytes N    cap query posting index memory in bytes (default 67108864; 0 = full scan)",
    "  --port N               HTTP listen port for `serve` (default 8080)", "  --conformance          print the canonical metric view used by conformance diffs",
    "  -h, --help             show this help", "  --version              print the version",
    "  (gzip-compressed files matching 0x1f 0x8b are decompressed automatically)",
  ]
  for line in lines {
    if to_stderr {
      eprintln(line)
    } else {
      println(line)
    }
  }
}

///|
async fn write_output_or_exit(out_path : String?, text : String) -> Unit {
  match out_path {
    Some(dest) =>
      // `println` on the stdout path terminates the document with a newline;
      // a file written without it differs by one byte and breaks `diff`
      // against a redirected run, so both paths end the same way.
      @fs.write_text(dest, text + "\n") catch {
        _ => {
          eprintln("loglens: cannot write file: \{dest}")
          @env.exit(1)
        }
      }
    None => println(text)
  }
}

///|
/// Thin socket shell over the pure @loglens.route_request router: every
/// routing decision lives in the library, where it is unit-tested.
async fn run_serve(
  port : Int32,
  format_label : String,
  max_index_bytes : Int64,
  path : String,
) -> Unit {
  let content = read_or_exit(path)
  let state = @loglens.ServeState::new(
    content,
    @loglens.format_of_label(format_label),
    title="LogLens - \{path}",
    max_index_bytes~,
  )
  let addr = @socket.Addr::parse("127.0.0.1:\{port}") catch {
    _ => {
      eprintln("loglens: invalid listen port: \{port}")
      @env.exit(1)
      return
    }
  }
  let server = @http.Server(addr, reuse_addr=true) catch {
    _ => {
      eprintln("loglens: cannot bind http://127.0.0.1:\{port}")
      @env.exit(1)
      return
    }
  }
  println("loglens: serving http://127.0.0.1:\{port} (log: \{path})")
  server.run_forever(async fn(req, conn) {
    let reply = @loglens.route_request(state, req.path)
    conn.send_response(
      reply.code,
      reply.reason,
      extra_headers=Map([("content-type", reply.content_type)]),
    )
    conn.text.write(reply.body)
    conn.end_response()
  })
}

///|
/// Read a whole file, or report the path on stderr and exit non-zero.
/// Keeping stdout clean is what makes `--json | jq` safe in scripts.
async fn read_or_exit(path : String) -> String {
  let raw = @fs.read_binary(path) catch {
    _ => {
      eprintln("loglens: cannot read file: \{path}")
      @env.exit(1)
      return ""
    }
  }
  if @loglens.is_gzip_bytes(raw) {
    match @loglens.gunzip_to_string(raw) {
      Ok(text) => text
      Err(err) => {
        eprintln(
          "loglens: invalid gzip file: \{path} (\{@loglens.gzip_error_label(err)})",
        )
        @env.exit(1)
        ""
      }
    }
  } else {
    @utf8.decode_lossy(raw)
  }
}

///|
async fn file_starts_with_gzip(file : @fs.File) -> Bool {
  match file.peek() {
    None => false
    Some(prefix) =>
      if prefix.length() >= 2 {
        @loglens.is_gzip_bytes(prefix)
      } else if prefix[0] == b'\x1f' {
        let two = file.peek_at_least(2) catch { _ => return false }
        @loglens.is_gzip_bytes(two)
      } else {
        false
      }
  }
}

///|
/// Stream a log file chunk by chunk through `Aggregator` so large files do not
/// need to sit in memory as a single `String`.
async fn analyze_file_or_exit(
  path : String,
  format : @loglens.LogFormat?,
  top_n : Int32,
) -> @loglens.Stats {
  let agg = match format {
    Some(selected) => @loglens.Aggregator::new(selected, top_n)
    None => @loglens.Aggregator::new_auto(top_n)
  }
  let file = @fs.open(path, mode=@fs.Mode::ReadOnly) catch {
    _ => {
      eprintln("loglens: cannot read file: \{path}")
      @env.exit(1)
      return agg.finish()
    }
  }
  let mut gzip_err : @loglens.GzipError? = None
  let read_ok = try {
    if file_starts_with_gzip(file) {
      let raw = file.read_all()
      match agg.feed_gzip(raw) {
        Ok(_) => ()
        Err(err) => gzip_err = Some(err)
      }
    } else {
      while true {
        match file.text.read() {
          Some(chunk) => agg.feed_chunk(chunk)
          None => break
        }
      }
    }
    true
  } catch {
    _ => false
  }
  file.close()
  match gzip_err {
    Some(err) => {
      eprintln(
        "loglens: invalid gzip file: \{path} (\{@loglens.gzip_error_label(err)})",
      )
      @env.exit(1)
    }
    None => ()
  }
  if !read_ok {
    eprintln("loglens: cannot read file: \{path}")
    @env.exit(1)
  }
  agg.finish()
}

///|
async fn main {
  let args = @env.args()
  let mut json = false
  let mut conformance = false
  let mut html = false
  let mut tui = false
  let mut serve_mode = false
  let mut port = 8080
  let mut top_n = 10
  let mut format_label = "auto"
  let mut path = ""
  let mut out_path : String? = None
  let mut before : String? = None
  let mut query_expr : String? = None
  let mut max_index_bytes : Int64 = @loglens.DEFAULT_MAX_INDEX_BYTES
  let mut i = 1
  if i < args.length() {
    if args[i] == "analyze" {
      i = i + 1
    } else if args[i] == "serve" {
      serve_mode = true
      i = i + 1
    } else if args[i] == "query" {
      if i + 1 >= args.length() {
        usage(true)
        @env.exit(1)
      }
      query_expr = Some(args[i + 1])
      i = i + 2
    } else if args[i] == "compare" {
      i = i + 1
      let positional : Array[String] = []
      while i < args.length() {
        let arg = args[i]
        if arg == "--json" {
          json = true
        } else if arg == "--html" {
          html = true
        } else if arg == "--tui" {
          tui = true
        } else if arg == "--out" {
          if i + 1 >= args.length() {
            usage(true)
            @env.exit(1)
          }
          out_path = Some(args[i + 1])
          i = i + 1
        } else if arg == "--top" {
          if i + 1 >= args.length() {
            usage(true)
            @env.exit(1)
          }
          match @loglens.parse_non_negative_int(args[i + 1]) {
            Some(value) => top_n = value
            None => {
              eprintln("loglens: invalid --top value: \{args[i + 1]}")
              @env.exit(1)
            }
          }
          i = i + 1
        } else if arg.has_prefix("-") && arg != "-" {
          eprintln("loglens: unknown option: \{arg}")
          usage(true)
          @env.exit(1)
        } else {
          positional.push(arg)
        }
        i = i + 1
      }
      if positional.length() != 2 {
        usage(true)
        @env.exit(1)
      }
      before = Some(positional[0])
      path = positional[1]
    }
  }
  while i < args.length() {
    let arg = args[i]
    if arg == "--json" {
      json = true
    } else if arg == "--conformance" {
      conformance = true
    } else if arg == "--html" {
      html = true
    } else if arg == "--tui" {
      tui = true
    } else if arg == "--out" {
      if i + 1 >= args.length() {
        usage(true)
        @env.exit(1)
      }
      out_path = Some(args[i + 1])
      i = i + 1
    } else if arg == "--port" {
      if i + 1 >= args.length() {
        usage(true)
        @env.exit(1)
      }
      match @loglens.parse_non_negative_int(args[i + 1]) {
        Some(value) =>
          if value <= 0 || value > 65535 {
            eprintln("loglens: invalid --port value: \{args[i + 1]}")
            @env.exit(1)
          } else {
            port = value
          }
        None => {
          eprintln("loglens: invalid --port value: \{args[i + 1]}")
          @env.exit(1)
        }
      }
      i = i + 1
    } else if arg == "--query" {
      if i + 1 >= args.length() {
        usage(true)
        @env.exit(1)
      }
      query_expr = Some(args[i + 1])
      i = i + 1
    } else if arg == "--compare" {
      if path != "" || i + 2 >= args.length() {
        usage(true)
        @env.exit(1)
      }
      before = Some(args[i + 1])
      path = args[i + 2]
      i = i + 2
    } else if arg == "--format" {
      if i + 1 >= args.length() {
        usage(true)
        @env.exit(1)
      }
      let value = args[i + 1]
      let accepted = value == "auto" ||
        @loglens.format_of_label(value) is Some(_)
      if !accepted {
        eprintln(
          "loglens: unknown --format value: \{value} (expected clf, json, nginx-error, caddy, traefik, alb, auto)",
        )
        @env.exit(1)
      }
      format_label = value
      i = i + 1
    } else if arg == "--top" {
      if i + 1 >= args.length() {
        usage(true)
        @env.exit(1)
      }
      match @loglens.parse_non_negative_int(args[i + 1]) {
        Some(value) => top_n = value
        None => {
          eprintln("loglens: invalid --top value: \{args[i + 1]}")
          @env.exit(1)
        }
      }
      i = i + 1
    } else if arg == "--max-index-bytes" {
      if i + 1 >= args.length() {
        usage(true)
        @env.exit(1)
      }
      match @loglens.parse_non_negative_int64(args[i + 1]) {
        Some(value) => max_index_bytes = value
        None => {
          eprintln("loglens: invalid --max-index-bytes value: \{args[i + 1]}")
          @env.exit(1)
        }
      }
      i = i + 1
    } else if arg == "-h" || arg == "--help" {
      usage(false)
      return
    } else if arg == "--version" {
      println("loglens 0.3.1")
      return
    } else if arg.has_prefix("-") && arg != "-" {
      eprintln("loglens: unknown option: \{arg}")
      usage(true)
      @env.exit(1)
    } else {
      path = arg
    }
    i = i + 1
  }
  if path == "" {
    usage(true)
    @env.exit(1)
  }
  if (html && tui) || ((html || tui) && (json || conformance)) {
    eprintln(
      "loglens: --html, --tui, --json, and --conformance are mutually exclusive",
    )
    @env.exit(1)
  }
  if serve_mode {
    if json ||
      html ||
      tui ||
      conformance ||
      before is Some(_) ||
      query_expr is Some(_) ||
      out_path is Some(_) {
      eprintln(
        "loglens: serve cannot be combined with report flags, --compare, --query, or --out",
      )
      @env.exit(1)
    }
    run_serve(port, format_label, max_index_bytes, path)
    return
  }
  if conformance && before is Some(_) {
    eprintln("loglens: --conformance cannot be combined with --compare")
    @env.exit(1)
  }
  if query_expr is Some(_) && (conformance || before is Some(_)) {
    eprintln(
      "loglens: --query cannot be combined with --conformance or --compare",
    )
    @env.exit(1)
  }
  if query_expr is Some(_) && tui {
    eprintln("loglens: --tui is not supported with --query")
    @env.exit(1)
  }
  match query_expr {
    Some(expr) => {
      let content = read_or_exit(path)
      let res = @loglens.run_query_with_limit(
        content,
        @loglens.format_of_label(format_label),
        expr,
        max_index_bytes,
      )
      match res {
        Ok(table) => {
          let text = if html {
            @loglens.html_query_table(table, title="LogLens Query - \{path}")
          } else if json {
            @loglens.json_query_table(table)
          } else {
            @loglens.format_query_table(table)
          }
          write_output_or_exit(out_path, text)
        }
        Err(err) => {
          eprintln("loglens: query error: \{@loglens.format_query_error(err)}")
          @env.exit(1)
        }
      }
      return
    }
    None => ()
  }
  match before {
    Some(baseline) => {
      let content = read_or_exit(path)
      let comparison = @loglens.compare_logs(
        read_or_exit(baseline),
        content,
        top_n,
      )
      let text = if html {
        @loglens.html_comparison(
          comparison,
          title="LogLens Compare - \{baseline} vs \{path}",
        )
      } else if tui {
        @loglens.ansi_tui_comparison(comparison)
      } else if json {
        @loglens.json_comparison(comparison)
      } else {
        @loglens.text_comparison(comparison)
      }
      write_output_or_exit(out_path, text)
    }
    None => {
      // The conformance view needs every row, so it must not be truncated.
      let stats = analyze_file_or_exit(
        path,
        @loglens.format_of_label(format_label),
        if conformance {
          0
        } else {
          top_n
        },
      )
      let text = if conformance {
        @loglens.conformance_view(stats)
      } else if html {
        @loglens.html_dashboard(stats, title="LogLens - \{path}")
      } else if tui {
        @loglens.ansi_tui_dashboard(stats)
      } else if json {
        @loglens.json_report(stats)
      } else {
        @loglens.text_report(stats)
      }
      write_output_or_exit(out_path, text)
    }
  }
}
