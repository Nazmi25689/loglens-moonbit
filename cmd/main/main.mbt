///|
fn usage() -> Unit {
  println("loglens - Common Log Format analyzer")
  println(
    "usage: moon run cmd/main --target native -- [--json] [--top N] <access.log>",
  )
  println(
    "       moon run cmd/main --target native -- [--json] [--top N] --compare <before.log> <after.log>",
  )
  println("  --json    output JSON instead of text")
  println(
    "  --top N   rows in rankings or comparison (default 10; 0 shows all)",
  )
}

///|
fn main {
  let args = @env.args()
  let mut json = false
  let mut top_n = 10
  let mut path = ""
  let mut before_path : String? = None
  let mut i = 1
  while i < args.length() {
    let arg = args[i]
    if arg == "--json" {
      json = true
    } else if arg == "--compare" {
      if path != "" || i + 2 >= args.length() {
        usage()
        return
      }
      before_path = Some(args[i + 1])
      path = args[i + 2]
      i = i + 2
    } else if arg == "--top" {
      if i + 1 >= args.length() {
        usage()
        return
      }
      match @loglens.parse_non_negative_int(args[i + 1]) {
        Some(value) => top_n = value
        None => {
          println("invalid --top value: \{args[i + 1]}")
          return
        }
      }
      i = i + 1
    } else if arg == "-h" || arg == "--help" {
      usage()
      return
    } else {
      if before_path is Some(_) {
        usage()
        return
      }
      path = arg
    }
    i = i + 1
  }
  if path == "" {
    usage()
    return
  }
  let content = @fs.read_file_to_string(path) catch {
    _ => {
      println("cannot read file: \{path}")
      return
    }
  }
  if before_path is Some(baseline) {
    let before = @fs.read_file_to_string(baseline) catch {
      _ => {
        println("cannot read file: \{baseline}")
        return
      }
    }
    let rows = @loglens.compare_logs(before, content, top_n)
    println(
      if json {
        @loglens.json_comparison(rows)
      } else {
        @loglens.text_comparison(rows)
      },
    )
    return
  }
  let stats = @loglens.analyze(content, top_n)
  if json {
    println(@loglens.json_report(stats))
  } else {
    println(@loglens.text_report(stats))
  }
}
