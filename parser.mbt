///|
/// One parsed Common Log Format entry:
/// `host ident user [date] "method path protocol" status bytes`
/// Combined-format trailing fields (referer, user agent) are tolerated.
#derive(Debug, Eq)
pub struct LogEntry {
  ip : String
  http_method : String
  path : String
  protocol : String
  status : Int32
  bytes : Int64
  /// Hour of day (0-23) from the [date] field, as written in the log
  /// (no timezone conversion). None when the timestamp is missing or
  /// unparseable; such lines still count in every other statistic.
  hour : Int32?
  /// Referer from the first Combined-format trailing field. None for plain
  /// CLF lines and for the `-` placeholder.
  referrer : String?
  /// User agent from the second Combined-format trailing field.
  agent : String?
}

///|
/// Why a non-blank line could not be parsed.
///
/// The category is part of the public contract: `--json` reports a per-reason
/// breakdown so a malformed log can be diagnosed without re-reading it, and
/// conformance runs assert the category, not just "it failed".
pub enum LineIssue {
  MissingQuote
  EmptyPrefix
  ShortRequest
  ShortSuffix
  BadStatus
  BadBytes
  /// The line is not a JSON object (JSON-lines dialect only).
  JsonSyntax
  /// A required JSON field (`host` / `status`) is missing or not a scalar.
  JsonMissingField
  /// A JSON `status` is present but not a number in 100-599.
  JsonBadStatus
  /// A JSON byte count is present but not a non-negative integer.
  JsonBadBytes
  /// An nginx error line does not start with a valid `YYYY/MM/DD HH:MM:SS` timestamp.
  NginxBadTimestamp
  /// An nginx error line is missing the `[level]` severity bracket.
  NginxMissingLevel
  /// An nginx error line has an unrecognized `[level]` severity.
  NginxBadLevel
  /// An nginx error line has a malformed `pid#tid:` prefix.
  NginxBadPidTid
  /// An nginx error line has an empty message body after `pid#tid:` (and optional `*cid`).
  NginxEmptyMessage
  /// An nginx error line has a malformed `, request:` field.
  NginxBadRequest
  /// An nginx error line has an empty or invalid `, client:` field.
  NginxBadClient
  /// An ALB record has fewer fields than the documented minimum.
  AlbShortRecord
  /// An ALB record has no usable client address.
  AlbMissingClient
}

///|
/// Outcome of looking at one raw line. `Blank` keeps empty lines out of the
/// malformed count: a trailing newline or a CRLF blank line is not data loss.
pub enum LineResult {
  Parsed(LogEntry)
  Blank
  Malformed(LineIssue)
}

///|
/// Stable label for a `LineIssue`, used in reports and tests.
pub fn issue_label(issue : LineIssue) -> String {
  match issue {
    MissingQuote => "missing-quote"
    EmptyPrefix => "empty-prefix"
    ShortRequest => "short-request"
    ShortSuffix => "short-suffix"
    BadStatus => "bad-status"
    BadBytes => "bad-bytes"
    JsonSyntax => "json-syntax"
    AlbShortRecord => "alb-short-record"
    AlbMissingClient => "alb-missing-client"
    JsonMissingField => "json-missing-field"
    JsonBadStatus => "json-bad-status"
    JsonBadBytes => "json-bad-bytes"
    NginxBadTimestamp => "nginx-bad-timestamp"
    NginxMissingLevel => "nginx-missing-level"
    NginxBadLevel => "nginx-bad-level"
    NginxBadPidTid => "nginx-bad-pid-tid"
    NginxEmptyMessage => "nginx-empty-message"
    NginxBadRequest => "nginx-bad-request"
    NginxBadClient => "nginx-bad-client"
  }
}

///|
fn digit_value(c : Char) -> Int32? {
  match c {
    '0' => Some(0)
    '1' => Some(1)
    '2' => Some(2)
    '3' => Some(3)
    '4' => Some(4)
    '5' => Some(5)
    '6' => Some(6)
    '7' => Some(7)
    '8' => Some(8)
    '9' => Some(9)
    _ => None
  }
}

///|
/// Parse a non-negative decimal integer as Int64. Returns None on any
/// other input, including values that would overflow Int64.
pub fn parse_non_negative_int64(text : String) -> Int64? {
  if text.length() == 0 {
    return None
  }
  let mut value : Int64 = 0L
  for c in text {
    match digit_value(c) {
      Some(d) => {
        let digit = d.to_int64()
        // Reject before value * 10 + digit can overflow Int64.
        if value > (9223372036854775807L - digit) / 10L {
          return None
        }
        value = value * 10L + digit
      }
      None => return None
    }
  }
  Some(value)
}

///|
/// Parse a non-negative decimal integer as Int32. Returns None on any other
/// input, including values above the Int32 range.
pub fn parse_non_negative_int(text : String) -> Int32? {
  match parse_non_negative_int64(text) {
    Some(value) =>
      if value <= 2147483647L {
        Some(value.to_int())
      } else {
        None
      }
    None => None
  }
}

///|
/// Split on single spaces and drop empty fields, so runs of spaces are
/// tolerated and a field is never the empty string.
fn split_fields(text : String) -> Array[String] {
  let fields : Array[String] = []
  for part in text.split(" ") {
    let field = part.to_owned()
    if field.length() > 0 {
      fields.push(field)
    }
  }
  fields
}

///|
/// Extract the hour from a `[07/Dec/2026:10:00:01 +0800]` timestamp in the
/// part of the line before the quoted request. Returns None when the
/// bracketed timestamp or its HH:MM:SS time is missing or invalid.
fn parse_hour(prefix_text : String) -> Int32? {
  let open = match prefix_text.find("[") {
    Some(index) => index
    None => return None
  }
  let rest = prefix_text[open + 1:].to_owned()
  let close = match rest.find("]") {
    Some(index) => index
    None => return None
  }
  let stamp = rest[:close].to_owned()
  // stamp is dd/Mon/yyyy:HH:MM:SS plus an optional zone offset. The first
  // colon of the stamp always separates the date from the time, because
  // dd/Mon/yyyy contains no colon.
  let colon = match stamp.find(":") {
    Some(index) => index
    None => return None
  }
  let time = stamp[colon + 1:].to_owned()
  let parts = split_fields(time.replace_all(old=":", new=" "))
  if parts.length() < 3 {
    return None
  }
  let hour = match parse_non_negative_int(parts[0]) {
    Some(value) => value
    None => return None
  }
  let minute = match parse_non_negative_int(parts[1]) {
    Some(value) => value
    None => return None
  }
  // Seconds may carry the zone offset as a separate field; parts[2] is the
  // bare seconds value.
  let second = match parse_non_negative_int(parts[2]) {
    Some(value) => value
    None => return None
  }
  // 60 is allowed for leap seconds; 61 is not.
  if hour > 23 || minute > 59 || second > 60 {
    return None
  }
  Some(hour)
}

///|
/// Classify one raw line. The returned `LineIssue` is the diagnostic; callers
/// that only need "parsed or not" should use `parse_line`.
pub fn classify_line(raw_line : String) -> LineResult {
  let mut line = raw_line
  if line.has_suffix("\r") {
    line = line[:line.length() - 1].to_owned()
  }
  // A whitespace-only line is a blank line, not data loss. Counting it as
  // malformed made the same file report different numbers depending on how the
  // dialect was chosen: auto-detection skips blanks while it probes, an
  // explicit `--format clf` sends every line through classification.
  if line.trim().length() == 0 {
    return Blank
  }
  let first_quote = match line.find("\"") {
    Some(index) => index
    None => return Malformed(MissingQuote)
  }
  let rest = line[first_quote + 1:].to_owned()
  let second_quote = match rest.find("\"") {
    Some(index) => index
    None => return Malformed(MissingQuote)
  }
  let prefix = split_fields(line[:first_quote].to_owned())
  if prefix.length() == 0 {
    return Malformed(EmptyPrefix)
  }
  let request = split_fields(rest[:second_quote].to_owned())
  if request.length() < 2 {
    return Malformed(ShortRequest)
  }
  let suffix = split_fields(rest[second_quote + 1:].to_owned())
  if suffix.length() < 2 {
    return Malformed(ShortSuffix)
  }
  let status = match parse_non_negative_int(suffix[0]) {
    Some(value) =>
      if value >= 100 && value <= 599 {
        value
      } else {
        return Malformed(BadStatus)
      }
    None => return Malformed(BadStatus)
  }
  let bytes : Int64 = if suffix[1] == "-" {
    0L
  } else {
    match parse_non_negative_int64(suffix[1]) {
      Some(value) => value
      None => return Malformed(BadBytes)
    }
  }
  // A path may contain unescaped spaces; when the last request field is an
  // HTTP protocol token, everything between method and protocol is the path.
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
  // Combined format appends a quoted referer and user agent after the byte
  // count. `-` is the placeholder for "not recorded" and becomes None.
  let quoted = quoted_segments(rest[second_quote + 1:].to_owned())
  let referrer = if quoted.length() >= 1 && quoted[0] != "-" {
    Some(quoted[0])
  } else {
    None
  }
  let agent = if quoted.length() >= 2 && quoted[1] != "-" {
    Some(quoted[1])
  } else {
    None
  }
  Parsed({
    ip: prefix[0],
    http_method: request[0],
    path,
    protocol: if has_protocol {
      request[request.length() - 1]
    } else {
      ""
    },
    status,
    bytes,
    hour: parse_hour(line[:first_quote].to_owned()),
    referrer,
    agent,
  })
}

///|
/// Quoted segments of `text`, in order. Used for the two optional Combined
/// fields (referer, user agent).
fn quoted_segments(text : String) -> Array[String] {
  let out : Array[String] = []
  let mut rest = text
  while rest.find("\"") is Some(open) {
    let after = rest[open + 1:].to_owned()
    match after.find("\"") {
      Some(close) => {
        out.push(after[:close].to_owned())
        rest = after[close + 1:].to_owned()
      }
      None => break
    }
  }
  out
}

///|
/// Parse one log line. Returns None when the line is blank or malformed.
pub fn parse_line(raw_line : String) -> LogEntry? {
  match classify_line(raw_line) {
    Parsed(entry) => Some(entry)
    _ => None
  }
}
