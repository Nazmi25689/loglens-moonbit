///|
/// Strip an optional `:port` suffix from `host:port` or `[ipv6]:port`.
fn strip_port(addr : String) -> String {
  if addr.has_prefix("[") {
    match addr.find("]") {
      Some(close) => return addr[1:close].to_owned()
      None => return addr
    }
  }
  let mut colons = 0
  let mut last_colon = -1
  let mut i = 0
  for c in addr {
    if c == ':' {
      colons += 1
      last_colon = i
    }
    i += 1
  }
  if colons == 1 && last_colon > 0 {
    addr[:last_colon].to_owned()
  } else {
    addr
  }
}

///|
/// Extract UTC hour (0-23) from a numeric Unix epoch timestamp (integer or float),
/// or an ISO-8601 string.
fn hour_from_caddy_ts(value : Json) -> Int32? {
  match value {
    Json::String(text) => hour_from_iso(text)
    Json::Number(_) => {
      let raw = value.stringify()
      let whole = match raw.find(".") {
        Some(dot) => raw[:dot].to_owned()
        None => raw
      }
      match parse_non_negative_int64(whole) {
        Some(secs) => Some((secs / 3600L % 24L).to_int())
        None => None
      }
    }
    _ => None
  }
}

///|
/// Inspect a JSON-lines record to distinguish Caddy, Traefik, and generic nginx JSON.
pub fn detect_json_dialect(line : String) -> LogFormat {
  let parsed = @json.parse(line) catch { _ => return Json }
  match parsed {
    Json::Object(fields) => {
      if fields.contains("DownstreamStatus") ||
        fields.contains("ClientHost") ||
        fields.contains("ClientAddr") ||
        fields.contains("RequestPath") {
        return Traefik
      }
      match fields.get("request") {
        Some(Json::Object(_)) => return Caddy
        _ => ()
      }
      match fields.get("logger") {
        Some(Json::String(lg)) => if lg.has_prefix("http.log") { return Caddy }
        _ => ()
      }
      Json
    }
    _ => Json
  }
}

///|
/// Parse one Caddy v2 JSON access log line (`{"request":{...},"status":...,"size":...}`).
pub fn classify_caddy_line(raw_line : String) -> LineResult {
  let line = raw_line.trim().to_owned()
  if line.length() == 0 {
    return Blank
  }
  let record = @json.parse(line) catch { _ => return Malformed(JsonSyntax) }
  match record {
    Json::Object(_) => ()
    _ => return Malformed(JsonSyntax)
  }
  let req_obj = match lookup_key(record, "request") {
    Some(Json::Object(_) as obj) => obj
    Some(_) => return Malformed(JsonMissingField)
    None => return Malformed(JsonMissingField)
  }
  let ip = match
    pick(req_obj, ["client_ip", "remote_ip", "remote_addr", "host"]) {
    Some(value) =>
      match field_text(value) {
        Some(text) => {
          let clean = strip_port(text)
          if clean.length() == 0 {
            return Malformed(JsonMissingField)
          }
          clean
        }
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
  let bytes = match pick(record, ["size", "bytes", "bytes_written"]) {
    Some(value) =>
      match field_int64(value) {
        Some(count) => count
        None => return Malformed(JsonBadBytes)
      }
    None => 0L
  }
  let path = match pick(req_obj, ["uri", "path"]) {
    Some(value) =>
      match field_text(value) {
        Some(text) => text
        None => "-"
      }
    None => "-"
  }
  let http_method = match pick(req_obj, ["method"]) {
    Some(value) =>
      match field_text(value) {
        Some(text) => text
        None => ""
      }
    None => ""
  }
  let protocol = match pick(req_obj, ["proto", "protocol"]) {
    Some(value) =>
      match field_text(value) {
        Some(text) => text
        None => ""
      }
    None => ""
  }
  let hour = match pick(record, ["ts", "time", "timestamp"]) {
    Some(value) => hour_from_caddy_ts(value)
    None => None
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
    agent: None,
  })
}

///|
/// Parse one Traefik JSON access log line (`ClientHost`/`ClientAddr`, `DownstreamStatus`,
/// `DownstreamContentSize`, `RequestPath`, `StartLocal`/`StartUTC`).
pub fn classify_traefik_line(raw_line : String) -> LineResult {
  let line = raw_line.trim().to_owned()
  if line.length() == 0 {
    return Blank
  }
  let record = @json.parse(line) catch { _ => return Malformed(JsonSyntax) }
  match record {
    Json::Object(_) => ()
    _ => return Malformed(JsonSyntax)
  }
  let ip = match pick(record, ["ClientHost", "ClientAddr"]) {
    Some(value) =>
      match field_text(value) {
        Some(text) => {
          let clean = strip_port(text)
          if clean.length() == 0 {
            return Malformed(JsonMissingField)
          }
          clean
        }
        None => return Malformed(JsonMissingField)
      }
    None => return Malformed(JsonMissingField)
  }
  let status = match pick(record, ["DownstreamStatus", "OriginStatus"]) {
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
  let bytes = match
    pick(record, ["DownstreamContentSize", "OriginContentSize"]) {
    Some(value) =>
      match field_int64(value) {
        Some(count) => count
        None => return Malformed(JsonBadBytes)
      }
    None => 0L
  }
  let path = match pick(record, ["RequestPath", "RequestURI"]) {
    Some(value) =>
      match field_text(value) {
        Some(text) => text
        None => "-"
      }
    None => "-"
  }
  let http_method = match pick(record, ["RequestMethod"]) {
    Some(value) =>
      match field_text(value) {
        Some(text) => text
        None => ""
      }
    None => ""
  }
  let protocol = match pick(record, ["RequestProtocol"]) {
    Some(value) =>
      match field_text(value) {
        Some(text) => text
        None => ""
      }
    None => ""
  }
  let hour = match pick(record, ["StartLocal", "StartUTC", "time"]) {
    Some(value) =>
      match field_text(value) {
        Some(text) => hour_from_iso(text)
        None => None
      }
    None => None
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
    agent: None,
  })
}
