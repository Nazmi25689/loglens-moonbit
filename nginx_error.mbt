///|
fn is_ascii_digit(text : String, index : Int32) -> Bool {
  match text.get_char(index) {
    Some(c) => c >= '0' && c <= '9'
    None => false
  }
}

///|
fn has_char_at(text : String, index : Int32, expected : Char) -> Bool {
  match text.get_char(index) {
    Some(c) => c == expected
    None => false
  }
}

///|
/// Whether `line` begins with an nginx error-log timestamp shape
/// `YYYY/MM/DD HH:MM:SS` followed by end-of-line or a space.
///
/// Structural digits are checked here rather than calendar bounds so lines
/// with impossible dates (e.g. `2026/99/07 10:00:00`) still begin a new record
/// and classify as `NginxBadTimestamp` instead of attaching to a prior record.
pub fn is_nginx_error_start(line : String) -> Bool {
  let len = line.length()
  if len < 19 {
    return false
  }
  let ok = is_ascii_digit(line, 0) &&
    is_ascii_digit(line, 1) &&
    is_ascii_digit(line, 2) &&
    is_ascii_digit(line, 3) &&
    has_char_at(line, 4, '/') &&
    is_ascii_digit(line, 5) &&
    is_ascii_digit(line, 6) &&
    has_char_at(line, 7, '/') &&
    is_ascii_digit(line, 8) &&
    is_ascii_digit(line, 9) &&
    has_char_at(line, 10, ' ') &&
    is_ascii_digit(line, 11) &&
    is_ascii_digit(line, 12) &&
    has_char_at(line, 13, ':') &&
    is_ascii_digit(line, 14) &&
    is_ascii_digit(line, 15) &&
    has_char_at(line, 16, ':') &&
    is_ascii_digit(line, 17) &&
    is_ascii_digit(line, 18)
  if !ok {
    return false
  }
  len == 19 || has_char_at(line, 19, ' ')
}

///|
fn parse_nginx_timestamp_hour(line : String) -> Int32? {
  if !is_nginx_error_start(line) {
    return None
  }
  let month = match parse_non_negative_int(line[5:7].to_owned()) {
    Some(value) => value
    None => return None
  }
  let day = match parse_non_negative_int(line[8:10].to_owned()) {
    Some(value) => value
    None => return None
  }
  let hour = match parse_non_negative_int(line[11:13].to_owned()) {
    Some(value) => value
    None => return None
  }
  let minute = match parse_non_negative_int(line[14:16].to_owned()) {
    Some(value) => value
    None => return None
  }
  let second = match parse_non_negative_int(line[17:19].to_owned()) {
    Some(value) => value
    None => return None
  }
  if month < 1 ||
    month > 12 ||
    day < 1 ||
    day > 31 ||
    hour > 23 ||
    minute > 59 ||
    second > 60 {
    return None
  }
  Some(hour)
}

///|
fn nginx_level_status(level : String) -> Int32? {
  match level {
    "debug" | "info" | "notice" => Some(200)
    "warn" => Some(400)
    "error" => Some(500)
    "crit" | "alert" | "emerg" => Some(503)
    _ => None
  }
}

///|
fn find_last(haystack : String, needle : String) -> Int32? {
  let nlen = needle.length()
  if nlen == 0 {
    return Some(haystack.length())
  }
  let mut cursor : Int32 = 0
  let mut found : Int32? = None
  while cursor <= haystack.length() - nlen {
    match haystack[cursor:].find(needle) {
      Some(offset) => {
        let idx = cursor + offset
        found = Some(idx)
        cursor = idx + 1
      }
      None => break
    }
  }
  found
}

///|
fn extract_nginx_client(body : String) -> Result[String, LineIssue] {
  let marker = ", client:"
  let start = match find_last(body, marker) {
    Some(idx) => idx + marker.length()
    None => return Ok("-")
  }
  let rest = body[start:].to_owned()
  let segment = match rest.find(",") {
    Some(comma) => rest[:comma].to_owned()
    None => rest
  }
  let client = segment.trim().to_owned()
  if client.length() == 0 {
    Err(NginxBadClient)
  } else {
    Ok(client)
  }
}

///|
fn extract_nginx_request(
  body : String,
) -> Result[(String, String, String), LineIssue] {
  let marker = ", request:"
  let start = match find_last(body, marker) {
    Some(idx) => idx + marker.length()
    None => return Ok(("", "-", ""))
  }
  let rest = body[start:].to_owned().trim().to_owned()
  if !rest.has_prefix("\"") {
    return Err(NginxBadRequest)
  }
  let after_open = rest[1:].to_owned()
  let close = match after_open.find("\"") {
    Some(idx) => idx
    None => return Err(NginxBadRequest)
  }
  let request = split_fields(after_open[:close].to_owned())
  if request.length() < 2 {
    return Err(NginxBadRequest)
  }
  let has_protocol = request.length() >= 3 &&
    request[request.length() - 1].has_prefix("HTTP/")
  let path_end = if has_protocol {
    request.length() - 1
  } else {
    request.length()
  }
  let mut path = request[1]
  for i in 2..<path_end {
    path = path + " " + request[i]
  }
  let protocol = if has_protocol { request[request.length() - 1] } else { "" }
  Ok((request[0], path, protocol))
}

///|
/// Parse one complete (or folded multiline) nginx error log record.
pub fn classify_nginx_error_line(raw_line : String) -> LineResult {
  let line = raw_line.trim().to_owned()
  if line.length() == 0 {
    return Blank
  }
  let hour = match parse_nginx_timestamp_hour(line) {
    Some(value) => value
    None => return Malformed(NginxBadTimestamp)
  }
  let after_ts = line[19:].to_owned().trim().to_owned()
  if !after_ts.has_prefix("[") {
    return Malformed(NginxMissingLevel)
  }
  let close_bracket = match after_ts.find("]") {
    Some(idx) => idx
    None => return Malformed(NginxMissingLevel)
  }
  let level = after_ts[1:close_bracket].to_owned()
  let status = match nginx_level_status(level) {
    Some(code) => code
    None => return Malformed(NginxBadLevel)
  }
  let after_level = after_ts[close_bracket + 1:].to_owned().trim().to_owned()
  let (pid_tid_tok, after_pid) = match after_level.find(" ") {
    Some(sp) =>
      (
        after_level[:sp].to_owned(),
        after_level[sp + 1:].to_owned().trim().to_owned(),
      )
    None => (after_level, "")
  }
  if !pid_tid_tok.has_suffix(":") {
    return Malformed(NginxBadPidTid)
  }
  let pid_tid = pid_tid_tok[:pid_tid_tok.length() - 1].to_owned()
  let hash = match pid_tid.find("#") {
    Some(idx) => idx
    None => return Malformed(NginxBadPidTid)
  }
  let pid_str = pid_tid[:hash].to_owned()
  let tid_str = pid_tid[hash + 1:].to_owned()
  if parse_non_negative_int64(pid_str) is None ||
    parse_non_negative_int64(tid_str) is None {
    return Malformed(NginxBadPidTid)
  }
  if after_pid.length() == 0 {
    return Malformed(NginxEmptyMessage)
  }
  let body = if after_pid.has_prefix("*") {
    let (star_tok, after_star) = match after_pid.find(" ") {
      Some(sp) =>
        (
          after_pid[:sp].to_owned(),
          after_pid[sp + 1:].to_owned().trim().to_owned(),
        )
      None => (after_pid, "")
    }
    if star_tok.length() >= 2 &&
      parse_non_negative_int64(star_tok[1:].to_owned()) is Some(_) {
      if after_star.length() == 0 {
        return Malformed(NginxEmptyMessage)
      }
      after_star
    } else {
      after_pid
    }
  } else {
    after_pid
  }
  let ip = match extract_nginx_client(body) {
    Ok(value) => value
    Err(issue) => return Malformed(issue)
  }
  let (http_method, path, protocol) = match extract_nginx_request(body) {
    Ok(parts) => parts
    Err(issue) => return Malformed(issue)
  }
  Parsed({
    ip,
    http_method,
    path,
    protocol,
    status,
    bytes: 0L,
    hour: Some(hour),
    referrer: None,
    agent: None,
  })
}
