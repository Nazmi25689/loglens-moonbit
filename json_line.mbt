///|
/// Which log dialect a line is parsed as.
pub enum LogFormat {
  /// Apache/Nginx Common or Combined Log Format: one space-separated line.
  Clf
  /// One JSON object per line, as produced by nginx `log_format ... escape=json`
  /// and most structured-logging stacks.
  Json
  /// Nginx `error_log` records, including multiline continuation traces.
  NginxError
  /// Caddy v2 JSON access logs (`{"request":{...},"status":...,"size":...}`).
  Caddy
  /// Traefik JSON access logs (`ClientHost`/`DownstreamStatus`/`RequestPath`).
  Traefik
  /// AWS Application Load Balancer access records.
  Alb
}

///|
pub fn format_label(format : LogFormat) -> String {
  match format {
    Clf => "clf"
    Json => "json"
    NginxError => "nginx-error"
    Caddy => "caddy"
    Traefik => "traefik"
    Alb => "alb"
  }
}

///|
/// True when the line looks like an AWS ALB record: a protocol token followed
/// by an ISO-8601 timestamp. Used only for dialect detection.
pub fn is_alb_start(line : String) -> Bool {
  let parts = split_quoted_fields(line)
  if parts.length() < 2 {
    return false
  }
  let kind = parts[0]
  let is_kind = kind == "http" ||
    kind == "https" ||
    kind == "h2" ||
    kind == "ws" ||
    kind == "wss"
  if !is_kind {
    return false
  }
  let stamp = parts[1]
  stamp.length() >= 20 && stamp.contains("T") && stamp.contains("Z")
}

///|
/// Pick a format from the content: the first non-blank line decides. A JSON log
/// starts with `{` (refined to Caddy / Traefik / generic JSON by top-level keys),
/// an nginx error log starts with `YYYY/MM/DD HH:MM:SS`, and anything else is
/// treated as CLF, the historical default.
pub fn detect_format(content : String) -> LogFormat {
  for raw in content.split("\n") {
    let trimmed = raw.to_owned().trim().to_owned()
    if trimmed.length() == 0 {
      continue
    }
    if trimmed.has_prefix("{") {
      return detect_json_dialect(trimmed)
    }
    if is_nginx_error_start(trimmed) {
      return NginxError
    }
    if is_alb_start(trimmed) {
      return Alb
    }
    return Clf
  }
  Clf
}

///|
/// Read one key out of a JSON object, or None when absent or not an object.
fn lookup_key(record : Json, name : String) -> Json? {
  match record {
    Json::Object(fields) => fields.get(name)
    _ => None
  }
}

///|
/// First present field among `names`.
fn pick(record : Json, names : Array[String]) -> Json? {
  for name in names {
    match lookup_key(record, name) {
      Some(value) => return Some(value)
      None => ()
    }
  }
  None
}

///|
/// A JSON field as text. Strings keep their decoded form; numbers use their
/// JSON spelling so a large byte count is not turned into a float.
fn field_text(value : Json) -> String? {
  match value {
    Json::String(text) => Some(text)
    Json::Number(_) => Some(value.stringify())
    _ => None
  }
}

///|
fn field_int(value : Json) -> Int32? {
  match field_text(value) {
    Some(text) => parse_non_negative_int(text)
    None => None
  }
}

///|
fn field_int64(value : Json) -> Int64? {
  match field_text(value) {
    Some(text) =>
      if text == "-" || text == "" {
        Some(0L)
      } else {
        parse_non_negative_int64(text)
      }
    None => None
  }
}

///|
/// Hour of day from an ISO-8601 timestamp (`2026-12-07T10:00:01+08:00`), or
/// from a bare `HH:MM:SS`. The zone is not applied: the hour is taken as
/// written, exactly like the CLF path.
fn hour_from_iso(text : String) -> Int32? {
  let start = match text.find("T") {
    Some(index) => index + 1
    None =>
      if text.length() >= 3 && text.get_char(2) is Some(c) && c == ':' {
        0
      } else {
        return None
      }
  }
  if start + 2 > text.length() {
    return None
  }
  match parse_non_negative_int(text[start:start + 2].to_owned()) {
    Some(hour) => if hour > 23 { None } else { Some(hour) }
    None => None
  }
}

///|
/// Parse one newline-delimited JSON record.
///
/// Required: a client address (`host` / `remote_addr` / `client_ip`) and a
/// `status`. `bytes` (`body_bytes_sent`) defaults to 0, the path
/// (`path` / `request_uri` / `uri`) defaults to "-", and the hour comes from
/// `time` / `timestamp` / `time_iso8601`. Those cover the two common nginx JSON
/// layouts; anything else is reported as malformed rather than guessed.
pub fn classify_json_line(raw_line : String) -> LineResult {
  let line = raw_line.trim().to_owned()
  if line.length() == 0 {
    return Blank
  }
  let record = @json.parse(line) catch { _ => return Malformed(JsonSyntax) }
  match record {
    Json::Object(_) => ()
    _ => return Malformed(JsonSyntax)
  }
  let ip = match pick(record, ["host", "remote_addr", "client_ip"]) {
    Some(value) =>
      match field_text(value) {
        Some(text) => text
        None => return Malformed(JsonMissingField)
      }
    None => return Malformed(JsonMissingField)
  }
  let status = match pick(record, ["status"]) {
    Some(value) =>
      match field_int(value) {
        Some(code) =>
          if code >= 100 && code <= 599 {
            code
          } else {
            return Malformed(JsonBadStatus)
          }
        None => return Malformed(JsonBadStatus)
      }
    None => return Malformed(JsonMissingField)
  }
  let bytes = match pick(record, ["bytes", "body_bytes_sent"]) {
    Some(value) =>
      match field_int64(value) {
        Some(count) => count
        None => return Malformed(JsonBadBytes)
      }
    None => 0L
  }
  let path = match pick(record, ["path", "request_uri", "uri"]) {
    Some(value) =>
      match field_text(value) {
        Some(text) => text
        None => "-"
      }
    None => "-"
  }
  let hour = match pick(record, ["time", "timestamp", "time_iso8601"]) {
    Some(value) =>
      match field_text(value) {
        Some(text) => hour_from_iso(text)
        None => None
      }
    None => None
  }
  let referrer = match pick(record, ["http_referer", "referer"]) {
    Some(value) =>
      match field_text(value) {
        Some(text) =>
          if text == "-" || text.length() == 0 {
            None
          } else {
            Some(text)
          }
        None => None
      }
    None => None
  }
  let agent = match pick(record, ["http_user_agent", "user_agent"]) {
    Some(value) =>
      match field_text(value) {
        Some(text) =>
          if text == "-" || text.length() == 0 {
            None
          } else {
            Some(text)
          }
        None => None
      }
    None => None
  }
  Parsed({
    ip,
    http_method: "",
    path,
    protocol: "",
    status,
    bytes,
    hour,
    referrer,
    agent,
  })
}

///|
/// Dispatch on the selected dialect.
pub fn classify_line_as(raw_line : String, format : LogFormat) -> LineResult {
  match format {
    Clf => classify_line(raw_line)
    Json => classify_json_line(raw_line)
    NginxError => classify_nginx_error_line(raw_line)
    Caddy => classify_caddy_line(raw_line)
    Traefik => classify_traefik_line(raw_line)
    Alb => classify_alb_line(raw_line)
  }
}

///|
/// Parse a `--format` label. Unknown labels return None so the CLI can report
/// the accepted set instead of silently falling back.
pub fn format_of_label(text : String) -> LogFormat? {
  match text {
    "clf" | "common" => Some(Clf)
    "json" | "jsonl" => Some(Json)
    "nginx-error" | "nginx_error" => Some(NginxError)
    "caddy" => Some(Caddy)
    "traefik" => Some(Traefik)
    _ => None
  }
}
