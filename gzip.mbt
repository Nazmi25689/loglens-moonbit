///|
/// Structured error categories for RFC 1952 (gzip) and RFC 1951 (DEFLATE)
/// decoding. Library code never panics on corrupt or truncated streams.
#derive(Eq, Debug)
pub enum GzipError {
  BadMagic
  UnsupportedMethod(Int32)
  ReservedFlags(Int32)
  TruncatedHeader
  BadHeaderCrc
  TruncatedData
  InvalidBlockType(Int32)
  InvalidStoredLength
  InvalidHuffmanTree
  InvalidDistance
  BadCrc32
  BadLength
}

///|
/// Return a stable kebab-case label for a `GzipError` value.
pub fn gzip_error_label(err : GzipError) -> String {
  match err {
    BadMagic => "gzip-bad-magic"
    UnsupportedMethod(_) => "gzip-unsupported-method"
    ReservedFlags(_) => "gzip-reserved-flags"
    TruncatedHeader => "gzip-truncated-header"
    BadHeaderCrc => "gzip-bad-header-crc"
    TruncatedData => "gzip-truncated-data"
    InvalidBlockType(_) => "gzip-invalid-block-type"
    InvalidStoredLength => "gzip-invalid-stored-length"
    InvalidHuffmanTree => "gzip-invalid-huffman-tree"
    InvalidDistance => "gzip-invalid-distance"
    BadCrc32 => "gzip-bad-crc32"
    BadLength => "gzip-bad-length"
  }
}

///|
/// Return true when `data` starts with the RFC 1952 gzip magic bytes (`0x1f 0x8b`).
pub fn is_gzip_bytes(data : BytesView) -> Bool {
  data.length() >= 2 && data[0] == b'\x1f' && data[1] == b'\x8b'
}

///|
fn build_crc32_table() -> FixedArray[UInt32] {
  let table = FixedArray::make(256, 0U)
  for i in 0..<256 {
    let mut c = i.reinterpret_as_uint()
    for _ in 0..<8 {
      if (c & 1U) != 0U {
        c = 0xEDB88320U ^ (c >> 1)
      } else {
        c = c >> 1
      }
    }
    table[i] = c
  }
  table
}

///|
let crc32_table : FixedArray[UInt32] = build_crc32_table()

///|
fn crc32_update_bytesview(crc : UInt32, data : BytesView) -> UInt32 {
  let mut c = crc
  for i in 0..<data.length() {
    let idx = ((c ^ data[i].to_uint()) & 0xFFU).reinterpret_as_int()
    c = crc32_table[idx] ^ (c >> 8)
  }
  c
}

///|
fn crc32_update_fixed(
  crc : UInt32,
  buf : FixedArray[Byte],
  len : Int32,
) -> UInt32 {
  let mut c = crc
  for i in 0..<len {
    let idx = ((c ^ buf[i].to_uint()) & 0xFFU).reinterpret_as_int()
    c = crc32_table[idx] ^ (c >> 8)
  }
  c
}

///|
/// Compute the IEEE 802.3 CRC-32 checksum used by RFC 1952 gzip trailers.
pub fn crc32(data : BytesView) -> UInt32 {
  crc32_update_bytesview(0xFFFF_FFFFU, data) ^ 0xFFFF_FFFFU
}

///|
fn read_u16_le_at(data : BytesView, pos : Int32) -> Int32 {
  data[pos].to_int() | (data[pos + 1].to_int() << 8)
}

///|
fn read_u32_le_at(data : BytesView, pos : Int32) -> UInt32 {
  data[pos].to_uint() |
  (data[pos + 1].to_uint() << 8) |
  (data[pos + 2].to_uint() << 16) |
  (data[pos + 3].to_uint() << 24)
}

///|
/// LSB-first bit reader with zero over-read: it only loads bytes on demand so
/// `pos` stays at the exact byte boundary after `align_to_byte`.
priv struct BitReader {
  data : BytesView
  mut pos : Int32
  mut bit_buf : UInt32
  mut bit_count : Int32
}

///|
fn BitReader::new(data : BytesView, start_pos : Int32) -> BitReader {
  { data, pos: start_pos, bit_buf: 0U, bit_count: 0, }
}

///|
fn BitReader::read_bit(self : BitReader) -> Result[Int32, GzipError] {
  if self.bit_count == 0 {
    if self.pos >= self.data.length() {
      return Err(TruncatedData)
    }
    self.bit_buf = self.data[self.pos].to_uint()
    self.pos += 1
    self.bit_count = 8
  }
  let bit = (self.bit_buf & 1U).reinterpret_as_int()
  self.bit_buf = self.bit_buf >> 1
  self.bit_count -= 1
  Ok(bit)
}

///|
fn BitReader::read_bits(
  self : BitReader,
  n : Int32,
) -> Result[Int32, GzipError] {
  if n == 0 {
    return Ok(0)
  }
  while self.bit_count < n {
    if self.pos >= self.data.length() {
      return Err(TruncatedData)
    }
    self.bit_buf = self.bit_buf |
      (self.data[self.pos].to_uint() << self.bit_count)
    self.pos += 1
    self.bit_count += 8
  }
  let mask = (1U << n) - 1U
  let val = (self.bit_buf & mask).reinterpret_as_int()
  self.bit_buf = self.bit_buf >> n
  self.bit_count -= n
  Ok(val)
}

///|
fn BitReader::align_to_byte(self : BitReader) -> Unit {
  self.bit_buf = 0U
  self.bit_count = 0
}

///|
fn BitReader::read_u16_le_aligned(
  self : BitReader,
  on_eof : GzipError,
) -> Result[Int32, GzipError] {
  if self.data.length() - self.pos < 2 {
    return Err(on_eof)
  }
  let val = read_u16_le_at(self.data, self.pos)
  self.pos += 2
  Ok(val)
}

///|
const MAX_BITS : Int32 = 15

///|
priv struct HuffmanTable {
  counts : FixedArray[Int32]
  symbols : FixedArray[Int32]
  num_codes : Int32
}

///|
fn build_huffman(
  lengths : FixedArray[Int32],
  num_symbols : Int32,
) -> Result[HuffmanTable, GzipError] {
  let counts = FixedArray::make(MAX_BITS + 1, 0)
  let mut num_codes = 0
  for i in 0..<num_symbols {
    let len = lengths[i]
    if len < 0 || len > MAX_BITS {
      return Err(InvalidHuffmanTree)
    }
    if len > 0 {
      counts[len] += 1
      num_codes += 1
    }
  }
  if num_codes == 0 {
    return Ok({ counts, symbols: [], num_codes: 0, })
  }
  let mut left = 1
  for len in 1..<=MAX_BITS {
    left = (left << 1) - counts[len]
    if left < 0 {
      return Err(InvalidHuffmanTree)
    }
  }
  let offsets = FixedArray::make(MAX_BITS + 1, 0)
  for len in 1..<MAX_BITS {
    offsets[len + 1] = offsets[len] + counts[len]
  }
  let symbols = FixedArray::make(num_codes, 0)
  for sym in 0..<num_symbols {
    let len = lengths[sym]
    if len != 0 {
      symbols[offsets[len]] = sym
      offsets[len] += 1
    }
  }
  Ok({ counts, symbols, num_codes, })
}

///|
fn decode_symbol(
  reader : BitReader,
  table : HuffmanTable,
) -> Result[Int32, GzipError] {
  if table.num_codes == 0 {
    return Err(InvalidHuffmanTree)
  }
  let mut code = 0
  let mut first = 0
  let mut index = 0
  for len in 1..<=MAX_BITS {
    let bit = match reader.read_bit() {
      Ok(b) => b
      Err(err) => return Err(err)
    }
    code = code | bit
    let count = table.counts[len]
    if code - count < first {
      return Ok(table.symbols[index + (code - first)])
    }
    index += count
    first = (first + count) << 1
    code = code << 1
  }
  Err(InvalidHuffmanTree)
}

///|
fn build_fixed_lit_table() -> HuffmanTable {
  let lengths = FixedArray::make(288, 0)
  for sym in 0..<144 {
    lengths[sym] = 8
  }
  for sym in 144..<256 {
    lengths[sym] = 9
  }
  for sym in 256..<280 {
    lengths[sym] = 7
  }
  for sym in 280..<288 {
    lengths[sym] = 8
  }
  match build_huffman(lengths, 288) {
    Ok(table) => table
    Err(_) =>
      { counts: FixedArray::make(MAX_BITS + 1, 0), symbols: [], num_codes: 0, }
  }
}

///|
fn build_fixed_dist_table() -> HuffmanTable {
  let lengths = FixedArray::make(32, 5)
  match build_huffman(lengths, 32) {
    Ok(table) => table
    Err(_) =>
      { counts: FixedArray::make(MAX_BITS + 1, 0), symbols: [], num_codes: 0, }
  }
}

///|
let fixed_lit_table : HuffmanTable = build_fixed_lit_table()

///|
let fixed_dist_table : HuffmanTable = build_fixed_dist_table()

///|
let len_base : FixedArray[Int32] = [
  3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83,
  99, 115, 131, 163, 195, 227, 258,
]

///|
let len_extra : FixedArray[Int32] = [
  0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5,
  5, 0,
]

///|
let dist_base : FixedArray[Int32] = [
  1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769,
  1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577,
]

///|
let dist_extra : FixedArray[Int32] = [
  0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11,
  12, 12, 13, 13,
]

///|
let cl_order : FixedArray[Int32] = [
  16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15,
]

///|
const WINDOW_SIZE : Int32 = 32768

///|
const WINDOW_MASK : Int32 = 32767

///|
const FLUSH_CHUNK_SIZE : Int32 = 16384

///|
priv struct InflateSink {
  window : FixedArray[Byte]
  mut win_pos : Int32
  mut history : Int32
  out_buf : FixedArray[Byte]
  mut out_len : Int32
  mut crc : UInt32
  mut isize : UInt32
  on_chunk : (Bytes) -> Unit
}

///|
fn InflateSink::new(on_chunk : (Bytes) -> Unit) -> InflateSink {
  {
    window: FixedArray::make(WINDOW_SIZE, b'\x00'),
    win_pos: 0,
    history: 0,
    out_buf: FixedArray::make(FLUSH_CHUNK_SIZE, b'\x00'),
    out_len: 0,
    crc: 0xFFFF_FFFFU,
    isize: 0U,
    on_chunk,
  }
}

///|
fn InflateSink::reset_member(self : InflateSink) -> Unit {
  self.win_pos = 0
  self.history = 0
  self.out_len = 0
  self.crc = 0xFFFF_FFFFU
  self.isize = 0U
}

///|
fn InflateSink::flush(self : InflateSink) -> Unit {
  if self.out_len <= 0 {
    return
  }
  self.crc = crc32_update_fixed(self.crc, self.out_buf, self.out_len)
  self.isize = self.isize + self.out_len.reinterpret_as_uint()
  let len = self.out_len
  let out_buf = self.out_buf
  let chunk = Bytes::makei(len, fn(i) { out_buf[i] })
  self.out_len = 0
  (self.on_chunk)(chunk)
}

///|
fn InflateSink::emit_byte(self : InflateSink, b : Byte) -> Unit {
  self.window[self.win_pos] = b
  self.win_pos = (self.win_pos + 1) & WINDOW_MASK
  if self.history < WINDOW_SIZE {
    self.history += 1
  }
  self.out_buf[self.out_len] = b
  self.out_len += 1
  if self.out_len == FLUSH_CHUNK_SIZE {
    self.flush()
  }
}

///|
fn InflateSink::copy_match(
  self : InflateSink,
  dist : Int32,
  length : Int32,
) -> Result[Unit, GzipError] {
  if dist < 1 || dist > self.history {
    return Err(InvalidDistance)
  }
  for _ in 0..<length {
    let src_idx = (self.win_pos - dist) & WINDOW_MASK
    self.emit_byte(self.window[src_idx])
  }
  Ok(())
}

///|
fn decode_huffman_block(
  reader : BitReader,
  lit_table : HuffmanTable,
  dist_table : HuffmanTable,
  sink : InflateSink,
) -> Result[Unit, GzipError] {
  while true {
    let sym = match decode_symbol(reader, lit_table) {
      Ok(s) => s
      Err(err) => return Err(err)
    }
    if sym < 256 {
      sink.emit_byte(sym.to_byte())
    } else if sym == 256 {
      break
    } else if sym <= 285 {
      let idx = sym - 257
      let extra_len = match reader.read_bits(len_extra[idx]) {
        Ok(v) => v
        Err(err) => return Err(err)
      }
      let length = len_base[idx] + extra_len
      if dist_table.num_codes == 0 {
        return Err(InvalidDistance)
      }
      let dsym = match decode_symbol(reader, dist_table) {
        Ok(d) => d
        Err(TruncatedData) => return Err(TruncatedData)
        Err(_) => return Err(InvalidDistance)
      }
      if dsym < 0 || dsym >= 30 {
        return Err(InvalidDistance)
      }
      let extra_dist = match reader.read_bits(dist_extra[dsym]) {
        Ok(v) => v
        Err(err) => return Err(err)
      }
      let dist = dist_base[dsym] + extra_dist
      match sink.copy_match(dist, length) {
        Ok(_) => ()
        Err(err) => return Err(err)
      }
    } else {
      return Err(InvalidHuffmanTree)
    }
  }
  Ok(())
}

///|
fn decode_dynamic_tables(
  reader : BitReader,
) -> Result[(HuffmanTable, HuffmanTable), GzipError] {
  let hlit_raw = match reader.read_bits(5) {
    Ok(v) => v
    Err(err) => return Err(err)
  }
  let hlit = hlit_raw + 257
  if hlit > 286 {
    return Err(InvalidHuffmanTree)
  }
  let hdist_raw = match reader.read_bits(5) {
    Ok(v) => v
    Err(err) => return Err(err)
  }
  let hdist = hdist_raw + 1
  let hclen_raw = match reader.read_bits(4) {
    Ok(v) => v
    Err(err) => return Err(err)
  }
  let hclen = hclen_raw + 4
  let cl_lengths = FixedArray::make(19, 0)
  for i in 0..<hclen {
    let v = match reader.read_bits(3) {
      Ok(bits) => bits
      Err(err) => return Err(err)
    }
    cl_lengths[cl_order[i]] = v
  }
  let cl_table = match build_huffman(cl_lengths, 19) {
    Ok(t) => t
    Err(err) => return Err(err)
  }
  let total_codes = hlit + hdist
  let lengths = FixedArray::make(total_codes, 0)
  let mut i = 0
  while i < total_codes {
    let sym = match decode_symbol(reader, cl_table) {
      Ok(s) => s
      Err(err) => return Err(err)
    }
    if sym < 16 {
      lengths[i] = sym
      i += 1
    } else if sym == 16 {
      if i == 0 {
        return Err(InvalidHuffmanTree)
      }
      let extra = match reader.read_bits(2) {
        Ok(v) => v
        Err(err) => return Err(err)
      }
      let rep = 3 + extra
      if i + rep > total_codes {
        return Err(InvalidHuffmanTree)
      }
      let prev = lengths[i - 1]
      for _ in 0..<rep {
        lengths[i] = prev
        i += 1
      }
    } else if sym == 17 {
      let extra = match reader.read_bits(3) {
        Ok(v) => v
        Err(err) => return Err(err)
      }
      let rep = 3 + extra
      if i + rep > total_codes {
        return Err(InvalidHuffmanTree)
      }
      for _ in 0..<rep {
        lengths[i] = 0
        i += 1
      }
    } else if sym == 18 {
      let extra = match reader.read_bits(7) {
        Ok(v) => v
        Err(err) => return Err(err)
      }
      let rep = 11 + extra
      if i + rep > total_codes {
        return Err(InvalidHuffmanTree)
      }
      for _ in 0..<rep {
        lengths[i] = 0
        i += 1
      }
    } else {
      return Err(InvalidHuffmanTree)
    }
  }
  if lengths[256] <= 0 {
    return Err(InvalidHuffmanTree)
  }
  let lit_lengths = FixedArray::make(hlit, 0)
  for k in 0..<hlit {
    lit_lengths[k] = lengths[k]
  }
  let lit_table = match build_huffman(lit_lengths, hlit) {
    Ok(t) => t
    Err(err) => return Err(err)
  }
  let dist_lengths = FixedArray::make(hdist, 0)
  for k in 0..<hdist {
    dist_lengths[k] = lengths[hlit + k]
  }
  let dist_table = match build_huffman(dist_lengths, hdist) {
    Ok(t) => t
    Err(err) => return Err(err)
  }
  Ok((lit_table, dist_table))
}

///|
fn inflate_member_body(
  data : BytesView,
  start_pos : Int32,
  sink : InflateSink,
) -> Result[Int32, GzipError] {
  let reader = BitReader::new(data, start_pos)
  while true {
    let bfinal = match reader.read_bits(1) {
      Ok(v) => v
      Err(err) => return Err(err)
    }
    let btype = match reader.read_bits(2) {
      Ok(v) => v
      Err(err) => return Err(err)
    }
    if btype == 0 {
      reader.align_to_byte()
      let len = match reader.read_u16_le_aligned(TruncatedData) {
        Ok(v) => v
        Err(err) => return Err(err)
      }
      let nlen = match reader.read_u16_le_aligned(TruncatedData) {
        Ok(v) => v
        Err(err) => return Err(err)
      }
      if (len ^ nlen) != 0xFFFF {
        return Err(InvalidStoredLength)
      }
      if reader.pos + len > reader.data.length() {
        return Err(TruncatedData)
      }
      for j in 0..<len {
        sink.emit_byte(reader.data[reader.pos + j])
      }
      reader.pos += len
    } else if btype == 1 {
      match
        decode_huffman_block(reader, fixed_lit_table, fixed_dist_table, sink) {
        Ok(_) => ()
        Err(err) => return Err(err)
      }
    } else if btype == 2 {
      let (lit_table, dist_table) = match decode_dynamic_tables(reader) {
        Ok(pair) => pair
        Err(err) => return Err(err)
      }
      match decode_huffman_block(reader, lit_table, dist_table, sink) {
        Ok(_) => ()
        Err(err) => return Err(err)
      }
    } else {
      return Err(InvalidBlockType(btype))
    }
    if bfinal == 1 {
      break
    }
  }
  reader.align_to_byte()
  sink.flush()
  Ok(reader.pos)
}

///|
fn skip_nul_terminated_header(
  input : BytesView,
  start_pos : Int32,
) -> Result[Int32, GzipError] {
  let mut p = start_pos
  while p < input.length() {
    if input[p] == b'\x00' {
      return Ok(p + 1)
    }
    p += 1
  }
  Err(TruncatedHeader)
}

///|
fn gunzip_stream(
  input : BytesView,
  on_chunk : (Bytes) -> Unit,
) -> Result[Unit, GzipError] {
  let len = input.length()
  if len == 0 {
    return Err(TruncatedHeader)
  }
  let sink = InflateSink::new(on_chunk)
  let mut pos = 0
  while pos < len {
    let member_start = pos
    if len - pos < 2 {
      return Err(TruncatedHeader)
    }
    if input[pos] != b'\x1f' || input[pos + 1] != b'\x8b' {
      return Err(BadMagic)
    }
    if len - pos < 10 {
      return Err(TruncatedHeader)
    }
    let cm = input[pos + 2].to_int()
    if cm != 8 {
      return Err(UnsupportedMethod(cm))
    }
    let flg = input[pos + 3].to_int()
    if (flg & 0xE0) != 0 {
      return Err(ReservedFlags(flg))
    }
    pos = pos + 10
    if (flg & 0x04) != 0 {
      if len - pos < 2 {
        return Err(TruncatedHeader)
      }
      let xlen = read_u16_le_at(input, pos)
      pos += 2
      if len - pos < xlen {
        return Err(TruncatedHeader)
      }
      pos += xlen
    }
    if (flg & 0x08) != 0 {
      pos = match skip_nul_terminated_header(input, pos) {
        Ok(next) => next
        Err(err) => return Err(err)
      }
    }
    if (flg & 0x10) != 0 {
      pos = match skip_nul_terminated_header(input, pos) {
        Ok(next) => next
        Err(err) => return Err(err)
      }
    }
    if (flg & 0x02) != 0 {
      if len - pos < 2 {
        return Err(TruncatedHeader)
      }
      let expected_hcrc = read_u16_le_at(input, pos)
      let actual_hcrc = (crc32(input[member_start:pos]) & 0xFFFFU).reinterpret_as_int()
      if actual_hcrc != expected_hcrc {
        return Err(BadHeaderCrc)
      }
      pos += 2
    }
    sink.reset_member()
    pos = match inflate_member_body(input, pos, sink) {
      Ok(next) => next
      Err(err) => return Err(err)
    }
    if len - pos < 8 {
      return Err(TruncatedData)
    }
    let expected_crc = read_u32_le_at(input, pos)
    let actual_crc = sink.crc ^ 0xFFFF_FFFFU
    if actual_crc != expected_crc {
      return Err(BadCrc32)
    }
    let expected_isize = read_u32_le_at(input, pos + 4)
    if sink.isize != expected_isize {
      return Err(BadLength)
    }
    pos += 8
  }
  Ok(())
}

///|
/// Decompress a single- or multi-member RFC 1952 gzip byte stream.
pub fn gunzip(input : BytesView) -> Result[Bytes, GzipError] {
  let out = Buffer()
  match gunzip_stream(input, fn(chunk) { out.write_bytesview(chunk) }) {
    Ok(_) => Ok(out.to_bytes())
    Err(err) => Err(err)
  }
}

///|
/// Decompress an RFC 1952 gzip byte stream and decode its payload as UTF-8
/// (replacing invalid byte sequences with U+FFFD).
pub fn gunzip_to_string(input : BytesView) -> Result[String, GzipError] {
  match gunzip(input) {
    Ok(bytes) => Ok(@utf8.decode_lossy(bytes))
    Err(err) => Err(err)
  }
}
