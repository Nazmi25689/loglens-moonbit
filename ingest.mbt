///|
/// Incremental log aggregator that consumes chunks or lines in constant
/// line-buffer memory while keeping `Stats` a pure immutable result snapshot.
pub struct Aggregator {
  priv mut format : LogFormat?
  priv top_n : Int32
  priv pending : StringBuilder
  priv mut has_pending : Bool
  priv record_buf : StringBuilder
  priv mut has_record : Bool
  priv status_counts : Map[String, Int32]
  priv path_counts : Map[String, Int32]
  priv ip_counts : Map[String, Int32]
  priv hour_counts : Map[Int32, (Int32, Int32)]
  priv issue_counts : Map[String, Int32]
  priv method_counts : Map[String, Int32]
  priv referrer_counts : Map[String, Int32]
  priv agent_counts : Map[String, Int32]
  priv mut total : Int32
  priv mut malformed : Int32
  priv mut total_bytes : Int64
  priv mut error_count : Int32
  priv mut not_found : Int32
  priv mut static_requests : Int32
}

///|
fn aggregator_with_format(format : LogFormat?, top_n : Int32) -> Aggregator {
  {
    format,
    top_n,
    pending: StringBuilder(),
    has_pending: false,
    record_buf: StringBuilder(),
    has_record: false,
    status_counts: Map([]),
    path_counts: Map([]),
    ip_counts: Map([]),
    hour_counts: Map([]),
    issue_counts: Map([]),
    method_counts: Map([]),
    referrer_counts: Map([]),
    agent_counts: Map([]),
    total: 0,
    malformed: 0,
    total_bytes: 0L,
    error_count: 0,
    not_found: 0,
    static_requests: 0,
  }
}

///|
/// Create a streaming aggregator for an explicit log dialect.
pub fn Aggregator::new(format : LogFormat, top_n : Int32) -> Aggregator {
  aggregator_with_format(Some(format), top_n)
}

///|
/// Create a streaming aggregator that detects the dialect from the first
/// non-blank line, matching `detect_format`.
pub fn Aggregator::new_auto(top_n : Int32) -> Aggregator {
  aggregator_with_format(None, top_n)
}

///|
/// Return the resolved dialect (defaults to `Clf` when no non-blank line has
/// been seen yet).
pub fn Aggregator::detected_format(self : Aggregator) -> LogFormat {
  self.format.unwrap_or(Clf)
}

///|
fn Aggregator::apply_result(self : Aggregator, result : LineResult) -> Unit {
  match result {
    Parsed(entry) => {
      self.total += 1
      self.total_bytes = self.total_bytes + entry.bytes
      if entry.status >= 400 {
        self.error_count += 1
      }
      if entry.status == 404 {
        self.not_found += 1
      }
      if is_static_path(entry.path) {
        self.static_requests += 1
      }
      if entry.hour is Some(hour) {
        let (requests, errors) = self.hour_counts.get_or_default(hour, (0, 0))
        let error_inc = if entry.status >= 400 { 1 } else { 0 }
        self.hour_counts.set(hour, (requests + 1, errors + error_inc))
      }
      bump(self.status_counts, entry.status.to_string())
      bump(self.path_counts, entry.path)
      bump(self.ip_counts, entry.ip)
      if entry.http_method != "" {
        bump(self.method_counts, entry.http_method)
      }
      match entry.referrer {
        Some(value) => bump(self.referrer_counts, value)
        None => ()
      }
      match entry.agent {
        Some(value) => bump(self.agent_counts, value)
        None => ()
      }
    }
    Blank => ()
    Malformed(issue) => {
      self.malformed += 1
      bump(self.issue_counts, issue_label(issue))
    }
  }
}

///|
fn Aggregator::flush_record(self : Aggregator) -> Unit {
  if !self.has_record {
    return
  }
  let record = self.record_buf.to_string()
  self.record_buf.reset()
  self.has_record = false
  self.apply_result(classify_nginx_error_line(record))
}

///|
fn Aggregator::ingest_line(self : Aggregator, line : String) -> Unit {
  let resolved = match self.format {
    Some(fmt) => fmt
    None => {
      let trimmed = line.trim().to_owned()
      if trimmed.length() == 0 {
        return
      }
      let detected = if trimmed.has_prefix("{") {
        detect_json_dialect(trimmed)
      } else if is_nginx_error_start(trimmed) {
        NginxError
      } else if is_alb_start(trimmed) {
        Alb
      } else {
        Clf
      }
      self.format = Some(detected)
      detected
    }
  }
  match resolved {
    NginxError => {
      let trimmed = line.trim().to_owned()
      if trimmed.length() == 0 {
        self.flush_record()
        return
      }
      if is_nginx_error_start(trimmed) {
        self.flush_record()
        self.record_buf.write_string(trimmed)
        self.has_record = true
      } else if self.has_record {
        self.record_buf.write_string(" ")
        self.record_buf.write_string(trimmed)
      } else {
        self.apply_result(classify_nginx_error_line(trimmed))
      }
    }
    _ => self.apply_result(classify_line_as(line, resolved))
  }
}

///|
fn Aggregator::flush_pending(self : Aggregator) -> Unit {
  if !self.has_pending {
    return
  }
  let trailing = self.pending.to_string()
  self.pending.reset()
  self.has_pending = false
  self.ingest_line(trailing)
}

///|
/// Feed one complete line (without trailing `\n`) into the aggregator.
/// Any pending partial line from earlier `feed_chunk` calls is flushed first.
pub fn Aggregator::feed_line(self : Aggregator, line : String) -> Unit {
  self.flush_pending()
  self.ingest_line(line)
}

///|
/// Feed an arbitrary text chunk into the aggregator, buffering incomplete
/// trailing lines across chunk boundaries.
pub fn Aggregator::feed_chunk(self : Aggregator, chunk : String) -> Unit {
  let len = chunk.length()
  let mut cursor : Int32 = 0
  while cursor < len {
    let rest = chunk[cursor:]
    match rest.find("\n") {
      Some(offset) => {
        let segment = chunk[cursor:cursor + offset]
        let line = if self.has_pending {
          self.pending.write_stringview(segment)
          let combined = self.pending.to_string()
          self.pending.reset()
          self.has_pending = false
          combined
        } else {
          segment.to_owned()
        }
        self.ingest_line(line)
        cursor = cursor + offset + 1
      }
      None => {
        self.pending.write_stringview(rest)
        self.has_pending = true
        break
      }
    }
  }
}

///|
fn trailing_incomplete_utf8_len(bytes : BytesView) -> Int32 {
  let len = bytes.length()
  if len == 0 {
    return 0
  }
  let last = bytes[len - 1].to_int()
  if last < 0x80 {
    return 0
  }
  let mut cont = 0
  while cont < 3 && len - 1 - cont >= 0 {
    let b = bytes[len - 1 - cont].to_int()
    if (b & 0xC0) == 0x80 {
      cont += 1
    } else {
      break
    }
  }
  if cont == 0 {
    if last >= 0xC0 && last <= 0xF7 {
      return 1
    }
    return 0
  }
  let lead_idx = len - 1 - cont
  if lead_idx < 0 {
    return 0
  }
  let lead = bytes[lead_idx].to_int()
  if (lead & 0xF0) == 0xE0 {
    if 1 + cont < 3 {
      1 + cont
    } else {
      0
    }
  } else if (lead & 0xF8) == 0xF0 {
    if 1 + cont < 4 {
      1 + cont
    } else {
      0
    }
  } else {
    0
  }
}

///|
/// Decompress an RFC 1952 gzip stream and feed decoded UTF-8 chunks
/// incrementally into this aggregator.
pub fn Aggregator::feed_gzip(
  self : Aggregator,
  input : BytesView,
) -> Result[Unit, GzipError] {
  let carry : Array[Byte] = []
  let result = gunzip_stream(input, fn(chunk) {
    let combined : BytesView = if carry.is_empty() {
      chunk[:]
    } else {
      let buf = Buffer(capacity=carry.length() + chunk.length())
      for b in carry {
        buf.write_byte(b)
      }
      carry.clear()
      buf.write_bytesview(chunk)
      buf.to_bytes()[:]
    }
    let hold = trailing_incomplete_utf8_len(combined)
    let ready_len = combined.length() - hold
    if ready_len > 0 {
      self.feed_chunk(@utf8.decode_lossy(combined[:ready_len]))
    }
    for i in ready_len..<combined.length() {
      carry.push(combined[i])
    }
  })
  match result {
    Ok(_) => {
      if !carry.is_empty() {
        let tail = Bytes::from_array(carry)
        self.feed_chunk(@utf8.decode_lossy(tail))
      }
      Ok(())
    }
    Err(err) => Err(err)
  }
}

///|
/// Flush any buffered trailing line and return an immutable `Stats` snapshot.
pub fn Aggregator::finish(self : Aggregator) -> Stats {
  self.flush_pending()
  self.flush_record()
  let hourly : Array[(Int32, Int32, Int32)] = []
  for hour in 0..<24 {
    match self.hour_counts.get(hour) {
      Some((requests, errors)) => hourly.push((hour, requests, errors))
      None => ()
    }
  }
  {
    total: self.total,
    malformed: self.malformed,
    total_bytes: self.total_bytes,
    error_count: self.error_count,
    not_found: self.not_found,
    static_requests: self.static_requests,
    method_counts: ranked(self.method_counts, self.top_n),
    referrer_counts: ranked(self.referrer_counts, self.top_n),
    agent_counts: ranked(self.agent_counts, self.top_n),
    unique_ips: self.ip_counts.length(),
    unique_paths: self.path_counts.length(),
    status_counts: ranked(self.status_counts, 0),
    top_paths: ranked(self.path_counts, self.top_n),
    top_ips: ranked(self.ip_counts, self.top_n),
    hourly,
    issues: ranked(self.issue_counts, 0),
  }
}
