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
/// Parse a non-negative decimal integer. Returns None on any other input,
/// including values above the Int32 range.
pub fn parse_non_negative_int(text : String) -> Int32? {
  match parse_non_negative_int64(text) {
    Some(value) if value <= 2147483647L => Some(value.to_int())
    _ => None
  }
}

///|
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
/// Parse one log line. Returns None when the line is malformed.
pub fn parse_line(raw_line : String) -> LogEntry? {
  let mut line = raw_line
  if line.has_suffix("\r") {
    line = line[:line.length() - 1].to_owned()
  }
  let first_quote = match line.find("\"") {
    Some(index) => index
    None => return None
  }
  let rest = line[first_quote + 1:].to_owned()
  let second_quote = match rest.find("\"") {
    Some(index) => index
    None => return None
  }
  let prefix = split_fields(line[:first_quote].to_owned())
  if prefix.length() == 0 {
    return None
  }
  let request = split_fields(rest[:second_quote].to_owned())
  if request.length() < 2 {
    return None
  }
  let suffix = split_fields(rest[second_quote + 1:].to_owned())
  if suffix.length() < 2 {
    return None
  }
  let status = match parse_non_negative_int(suffix[0]) {
    Some(value) => value
    None => return None
  }
  let bytes : Int64 = if suffix[1] == "-" {
    0L
  } else {
    match parse_non_negative_int64(suffix[1]) {
      Some(value) => value
      None => return None
    }
  }
  Some({
    ip: prefix[0],
    http_method: request[0],
    path: request[1],
    protocol: if request.length() >= 3 {
      request[2]
    } else {
      ""
    },
    status,
    bytes,
  })
}
