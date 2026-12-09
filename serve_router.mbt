///|
/// A fully materialized HTTP response produced by the pure `serve` router.
/// `cmd/main` only copies these fields onto the socket, so every routing
/// decision (status code, content type, body) is unit-testable without I/O.
#derive(Eq, Debug)
pub struct HttpReply {
  code : Int32
  reason : String
  content_type : String
  body : String
}

///|
/// Precomputed state shared by every request of `loglens serve`: the log is
/// parsed exactly once at startup, then each request is answered from the
/// rendered dashboard, the cached stats JSON, or the query index.
pub struct ServeState {
  dashboard_html : String
  stats_json : String
  index : LogIndex
}

///|
let content_type_html : String = "text/html; charset=utf-8"

///|
let content_type_json : String = "application/json; charset=utf-8"

///|
let content_type_text : String = "text/plain; charset=utf-8"

///|
/// Build the serve state from raw log text. `format = None` auto-detects the
/// dialect for both the dashboard statistics and the query index, so a
/// Caddy or Traefik log served without `--format` is not misread as CLF.
pub fn ServeState::new(
  content : String,
  format : LogFormat?,
  title~ : String = "LogLens Live",
  top_n~ : Int32 = 15,
  max_index_bytes~ : Int64 = DEFAULT_MAX_INDEX_BYTES,
) -> ServeState {
  let agg = match format {
    Some(selected) => Aggregator::new(selected, top_n)
    None => Aggregator::new_auto(top_n)
  }
  agg.feed_chunk(content)
  let stats = agg.finish()
  {
    dashboard_html: html_dashboard(stats, title~, live_api=true),
    stats_json: json_report(stats),
    index: build_log_index_from_text_with_limit(
      content, format, max_index_bytes,
    ),
  }
}

///|
/// Return the path part of an HTTP request target (everything before `?`
/// or `#`).
pub fn url_route_path(target : String) -> String {
  let mut i = 0
  for c in target {
    if c == '?' || c == '#' {
      return target[:i].to_owned()
    }
    i += 1
  }
  target
}

///|
fn hex_digit_value(c : Char) -> Int32? {
  if c >= '0' && c <= '9' {
    Some(c.to_int() - '0'.to_int())
  } else if c >= 'a' && c <= 'f' {
    Some(c.to_int() - 'a'.to_int() + 10)
  } else if c >= 'A' && c <= 'F' {
    Some(c.to_int() - 'A'.to_int() + 10)
  } else {
    None
  }
}

///|
/// Decode one `application/x-www-form-urlencoded` component: `+` becomes a
/// space and `%XX` escapes are UTF-8 decoded. Malformed escapes are kept
/// literally and invalid UTF-8 becomes U+FFFD, so the decoder never fails.
pub fn url_decode_component(text : String) -> String {
  let chars : Array[Char] = text.iter().collect()
  let bytes : Array[Byte] = []
  let mut i = 0
  while i < chars.length() {
    let c = chars[i]
    if c == '+' {
      bytes.push(b' ')
      i += 1
      continue
    }
    if c == '%' && i + 2 < chars.length() {
      match (hex_digit_value(chars[i + 1]), hex_digit_value(chars[i + 2])) {
        (Some(hi), Some(lo)) => {
          bytes.push((hi * 16 + lo).to_byte())
          i += 3
          continue
        }
        _ => ()
      }
    }
    // Re-encode the literal character as UTF-8.
    let code = c.to_int()
    if code < 0x80 {
      bytes.push(code.to_byte())
    } else if code < 0x800 {
      bytes.push((0xC0 | (code >> 6)).to_byte())
      bytes.push((0x80 | (code & 0x3F)).to_byte())
    } else if code < 0x10000 {
      bytes.push((0xE0 | (code >> 12)).to_byte())
      bytes.push((0x80 | ((code >> 6) & 0x3F)).to_byte())
      bytes.push((0x80 | (code & 0x3F)).to_byte())
    } else {
      bytes.push((0xF0 | (code >> 18)).to_byte())
      bytes.push((0x80 | ((code >> 12) & 0x3F)).to_byte())
      bytes.push((0x80 | ((code >> 6) & 0x3F)).to_byte())
      bytes.push((0x80 | (code & 0x3F)).to_byte())
    }
    i += 1
  }
  @utf8.decode_lossy(Bytes::from_array(bytes))
}

///|
/// Look up the first `key=value` pair in the query string of `target` and
/// return its decoded value. A bare `key` (no `=`) yields `Some("")`.
pub fn url_query_param(target : String, key : String) -> String? {
  let query = match target.find("?") {
    Some(q) => target[q + 1:].to_owned()
    None => return None
  }
  let query = match query.find("#") {
    Some(h) => query[:h].to_owned()
    None => query
  }
  for raw in query.split("&") {
    let part = raw.to_owned()
    if part.length() == 0 {
      continue
    }
    let (name, value) = match part.find("=") {
      Some(eq) => (part[:eq].to_owned(), part[eq + 1:].to_owned())
      None => (part, "")
    }
    if url_decode_component(name) == key {
      return Some(url_decode_component(value))
    }
  }
  None
}

///|
fn json_error_reply(
  code : Int32,
  reason : String,
  message : String,
) -> HttpReply {
  {
    code,
    reason,
    content_type: content_type_json,
    body: "{\"error\":\"\{json_escape(message)}\"}",
  }
}

///|
/// Route one HTTP request target to a response. Pure: no sockets, no files.
///
/// - `/`, `/index.html`  -> live HTML dashboard
/// - `/api/stats`        -> the `--json` report document
/// - `/api/query?q=EXPR` -> query DSL result as JSON (400 with `line:col` on
///   syntax errors, 400 when `q` is missing or blank)
/// - `/health`           -> liveness probe with entry counts
/// - anything else       -> 404
pub fn route_request(state : ServeState, target : String) -> HttpReply {
  let route = url_route_path(target)
  if route == "/" || route == "/index.html" {
    return {
      code: 200,
      reason: "OK",
      content_type: content_type_html,
      body: state.dashboard_html,
    }
  }
  if route == "/api/stats" {
    return {
      code: 200,
      reason: "OK",
      content_type: content_type_json,
      body: state.stats_json,
    }
  }
  if route == "/health" {
    return {
      code: 200,
      reason: "OK",
      content_type: content_type_json,
      body: "{\"status\":\"ok\",\"entries\":\{state.index.entries.length()},\"malformed\":\{state.index.malformed}}",
    }
  }
  if route == "/api/query" {
    let expr = match url_query_param(target, "q") {
      Some(q) => q
      None =>
        return json_error_reply(400, "Bad Request", "missing query parameter q")
    }
    if expr.trim().length() == 0 {
      return json_error_reply(400, "Bad Request", "empty query parameter q")
    }
    return match parse_query(expr) {
      Err(err) => json_error_reply(400, "Bad Request", format_query_error(err))
      Ok(plan) =>
        {
          code: 200,
          reason: "OK",
          content_type: content_type_json,
          body: json_query_table(eval_query_on_index(state.index, plan)),
        }
    }
  }
  {
    code: 404,
    reason: "Not Found",
    content_type: content_type_text,
    body: "not found\n",
  }
}
