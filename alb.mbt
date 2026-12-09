///|
/// Parse one AWS Application Load Balancer access log line.
///
/// ALB lines are space separated with two quoted fields in the middle:
///
/// ```
/// http 2026-12-07T10:00:00.000000Z app/my-alb/50dc6c 192.168.1.39:2817 10.0.0.1:80
///   0.000 0.001 0.000 200 200 34 366 "GET http://example.com:80/a HTTP/1.1" "curl/7.46.0" ...
/// ```
///
/// Fields used: the timestamp, the client address (port stripped), the ELB
/// status code, `sent_bytes`, and the request and user-agent fields. Everything
/// after the user agent is ignored, which keeps the parser working across the
/// fields AWS added over the years.
pub fn classify_alb_line(raw_line : String) -> LineResult {
  let line = raw_line.trim().to_owned()
  if line.length() == 0 {
    return Blank
  }
  let fields = split_quoted_fields(line)
  if fields.length() < 14 {
    return Malformed(AlbShortRecord)
  }
  let ip = strip_port(fields[3])
  if ip.length() == 0 || ip == "-" {
    return Malformed(AlbMissingClient)
  }
  let status = match parse_non_negative_int(fields[8]) {
    Some(value) =>
      if value >= 100 && value <= 599 {
        value
      } else {
        return Malformed(BadStatus)
      }
    None => return Malformed(BadStatus)
  }
  // sent_bytes is what the client received, the closest analogue of the CLF
  // byte field. `-` means the connection produced no response.
  let bytes = match parse_non_negative_int64(fields[11]) {
    Some(value) => value
    None => if fields[11] == "-" { 0L } else { return Malformed(BadBytes) }
  }
  let (http_method, path, protocol) = match request_parts(fields[12]) {
    Some(parts) => parts
    None => ("", fields[12], "")
  }
  let hour = hour_from_iso(fields[1])
  let agent = if fields[13] == "-" || fields[13].length() == 0 {
    None
  } else {
    Some(fields[13])
  }
  Parsed({
    ip,
    http_method,
    path,
    protocol,
    status,
    bytes,
    hour,
    referrer: None,
    agent,
  })
}

///|
/// Split on spaces, keeping double-quoted runs together and unescaping `\"`.
/// Returns the unquoted value for each quoted field.
fn split_quoted_fields(text : String) -> Array[String] {
  let out : Array[String] = []
  let current = StringBuilder()
  let mut in_quotes = false
  let mut has_content = false
  let mut i = 0
  while i < text.length() {
    match text.get_char(i) {
      Some(c) =>
        if in_quotes {
          if c == '\\' && i + 1 < text.length() {
            i += 1
            match text.get_char(i) {
              Some(next) => current.write_char(next)
              None => ()
            }
          } else if c == '"' {
            in_quotes = false
          } else {
            current.write_char(c)
          }
        } else if c == '"' {
          in_quotes = true
          has_content = true
        } else if c == ' ' || c == '\t' {
          if has_content {
            out.push(current.to_string())
            current.reset()
            has_content = false
          }
        } else {
          current.write_char(c)
          has_content = true
        }
      None => break
    }
    i += 1
  }
  if has_content {
    out.push(current.to_string())
  }
  out
}

// `strip_port` lives in caddy_traefik.mbt: Caddy and Traefik need the same
// host:port splitting for their client address fields.

///|
/// Split an ALB request field (`GET https://host/a?b=1 HTTP/1.1`) into method,
/// path and protocol. An absolute target keeps only its path-and-query part, so
/// grouping works across host names.
fn request_parts(request : String) -> (String, String, String)? {
  let parts = split_quoted_fields(request)
  if parts.length() < 2 {
    return None
  }
  let http_method = parts[0]
  let target = parts[1]
  let protocol = if parts.length() >= 3 { parts[2] } else { "" }
  let path = match target.find("://") {
    Some(scheme_end) => {
      let after_scheme = target[scheme_end + 3:].to_owned()
      match after_scheme.find("/") {
        Some(slash) => after_scheme[slash:].to_owned()
        None => "/"
      }
    }
    None => target
  }
  Some((http_method, path, protocol))
}
