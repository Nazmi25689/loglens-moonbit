///|
const JSON_LOG : String =
  #|{"host":"10.0.0.1","status":200,"bytes":100,"request_uri":"/a","time_iso8601":"2026-12-07T10:00:01+08:00"}
  #|{"host":"10.0.0.1","status":500,"bytes":"250","request_uri":"/b","time_iso8601":"2026-12-07T10:00:02+08:00"}
  #|{"host":"192.0.2.9","status":404,"request_uri":"/a","time_iso8601":"2026-12-07T11:05:00+08:00"}

///|
test "json line keeps host, status, bytes and hour" {
  match
    classify_json_line(
      "{\"host\":\"10.0.0.1\",\"status\":200,\"bytes\":100,\"request_uri\":\"/a\",\"time_iso8601\":\"2026-12-07T10:00:01+08:00\"}",
    ) {
    Parsed(e) => {
      inspect(e.ip, content="10.0.0.1")
      inspect(e.status, content="200")
      inspect(e.bytes, content="100")
      inspect(e.path, content="/a")
      inspect(e.hour.unwrap_or(-1), content="10")
    }
    _ => panic()
  }
}

///|
test "json line accepts alt field names and a dash byte count" {
  match
    classify_json_line(
      "{\"remote_addr\":\"192.0.2.1\",\"status\":\"304\",\"body_bytes_sent\":\"-\",\"path\":\"/x\",\"timestamp\":\"11:22:33\"}",
    ) {
    Parsed(e) => {
      inspect(e.ip, content="192.0.2.1")
      inspect(e.status, content="304")
      inspect(e.bytes, content="0")
      inspect(e.path, content="/x")
      inspect(e.hour.unwrap_or(-1), content="11")
    }
    _ => panic()
  }
}

///|
test "json line classifies failures" {
  inspect(classify_json_line("   ") is Blank, content="true")
  inspect(
    classify_json_line("not json") is Malformed(JsonSyntax),
    content="true",
  )
  inspect(
    classify_json_line("[1,2,3]") is Malformed(JsonSyntax),
    content="true",
  )
  inspect(
    classify_json_line("{\"status\":200}") is Malformed(JsonMissingField),
    content="true",
  )
  inspect(
    classify_json_line("{\"host\":\"a\",\"status\":999}")
    is Malformed(JsonBadStatus),
    content="true",
  )
  inspect(
    classify_json_line("{\"host\":\"a\",\"status\":200,\"bytes\":\"abc\"}")
    is Malformed(JsonBadBytes),
    content="true",
  )
  inspect(
    classify_json_line("{\"host\":\"a\",\"status\":200}") is Parsed(_),
    content="true",
  )
}

///|
test "format detection follows the first non-blank line" {
  inspect(detect_format("") is Clf, content="true")
  inspect(detect_format("\n\n") is Clf, content="true")
  inspect(
    detect_format("{\"host\":\"a\",\"status\":200}") is Json,
    content="true",
  )
  inspect(
    detect_format(
      (
        #|10.0.0.1 - - [07/Dec/2026:10:00:00 +0800] "GET / HTTP/1.1" 200 12
        #|{"host":"a","status":200}
      ),
    )
    is Clf,
    content="true",
  )
}

///|
test "analyze_with aggregates json lines" {
  let stats = analyze_with(JSON_LOG, Json, 0)
  inspect(stats.total, content="3")
  inspect(stats.malformed, content="0")
  inspect(stats.total_bytes, content="350")
  inspect(stats.unique_ips, content="2")
  inspect(stats.unique_paths, content="2")
  inspect(stats.not_found, content="1")
  inspect(stats.error_count, content="2")
  let expected =
    #|total 3
    #|malformed 0
    #|bytes 350
    #|unique_visitors 2
    #|requested_files 2
    #|not_found 1
    #|static_requests 0
    #|status 200 1
    #|status 404 1
    #|status 500 1
    #|requested /a 2
    #|requested /b 1
    #|host 10.0.0.1 2
    #|host 192.0.2.9 1
    #|hour 10 2 1
    #|hour 11 1 1
  assert_eq(conformance_view(stats), expected)
}

///|
/// Mirrors `examples/access.jsonl` byte for byte. If the numbers here disagree
/// with the CLI job, the difference is in the CLI, not in the analysis.
const SAMPLE_JSONL : String =
  #|{"host":"10.0.0.1","status":200,"bytes":100,"request_uri":"/index.html","time_iso8601":"2026-12-07T10:00:01+08:00"}
  #|{"host":"10.0.0.1","status":500,"bytes":250,"request_uri":"/api/orders","time_iso8601":"2026-12-07T10:00:02+08:00"}
  #|{"host":"192.0.2.9","status":404,"request_uri":"/missing","time_iso8601":"2026-12-07T10:00:03+08:00"}
  #|{"host":"192.0.2.9","status":200,"body_bytes_sent":"-","request_uri":"/style.css?v=2","time_iso8601":"2026-12-07T11:00:00+08:00"}
  #|this line is not a json object

///|
test "the shipped jsonl example aggregates as the CI job asserts" {
  let stats = analyze_with(SAMPLE_JSONL, Json, 0)
  inspect(stats.total, content="4")
  inspect(stats.malformed, content="1")
  inspect(stats.not_found, content="1")
  inspect(stats.static_requests, content="1")
  inspect(stats.total_bytes, content="350")
  inspect(stats.unique_ips, content="2")
  inspect(stats.unique_paths, content="4")
}

///|
test "format labels round-trip" {
  inspect(format_label(Clf), content="clf")
  inspect(format_label(Json), content="json")
  inspect(format_of_label("json") is Some(_), content="true")
  inspect(format_of_label("clf") is Some(_), content="true")
  inspect(format_of_label("csv") is None, content="true")
  inspect(format_of_label("auto") is None, content="true")
}
