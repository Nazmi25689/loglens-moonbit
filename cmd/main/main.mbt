///|
fn usage() -> Unit {
  println("loglens - Common Log Format analyzer")
  println(
    "usage: moon run cmd/main --target native -- [--json] [--top N] <access.log>",
  )
  println("  --json    output JSON instead of text")
  println("  --top N   rows in top paths / top IPs (default 10)")
}

///|
fn main {
  let args = @env.args()
  let mut json = false
  let mut top_n = 10
  let mut path = ""
  let mut i = 1
  while i < args.length() {
    let arg = args[i]
    if arg == "--json" {
      json = true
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
  let stats = @loglens.analyze(content, top_n)
  if json {
    println(@loglens.json_report(stats))
  } else {
    println(@loglens.text_report(stats))
  }
}
