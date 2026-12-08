///|
fn usage(to_stderr : Bool) -> Unit {
  let lines = [
    "loglens - Common Log Format analyzer", "usage: moon run cmd/main --target native -- [--json] [--top N] <access.log>",
    "       moon run cmd/main --target native -- [--json] [--top N] --compare <before.log> <after.log>",
    "  --json    output JSON instead of text", "  --top N   rows in rankings or comparison (default 10; 0 shows all)",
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
/// Report a CLI error on stderr (keeping stdout clean, e.g. for --json)
/// and exit non-zero so scripts do not treat failure as success.
fn[T] fail(message : String) -> T {
  eprintln(message)
  @env.exit(1)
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
        usage(true)
        @env.exit(1)
      }
      before_path = Some(args[i + 1])
      path = args[i + 2]
      i = i + 2
    } else if arg == "--top" {
      if i + 1 >= args.length() {
        usage(true)
        @env.exit(1)
      }
      match @loglens.parse_non_negative_int(args[i + 1]) {
        Some(value) => top_n = value
        None => fail("invalid --top value: \{args[i + 1]}")
      }
      i = i + 1
    } else if arg == "-h" || arg == "--help" {
      usage(false)
      return
    } else {
      if before_path is Some(_) {
        usage(true)
        @env.exit(1)
      }
      path = arg
    }
    i = i + 1
  }
  if path == "" {
    usage(true)
    @env.exit(1)
  }
  let content = @fs.read_file_to_string(path) catch {
    _ => fail("cannot read file: \{path}")
  }
  if before_path is Some(baseline) {
    let before = @fs.read_file_to_string(baseline) catch {
      _ => fail("cannot read file: \{baseline}")
    }
    let comparison = @loglens.compare_logs(before, content, top_n)
    println(
      if json {
        @loglens.json_comparison(comparison)
      } else {
        @loglens.text_comparison(comparison)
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
