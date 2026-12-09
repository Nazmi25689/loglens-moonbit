///|
let query_sample_clf : String =
  #|192.168.1.10 - - [07/Dec/2026:10:00:01 +0800] "GET /index.html HTTP/1.1" 200 2326
  #|192.168.1.10 - - [07/Dec/2026:10:00:05 +0800] "GET /style.css HTTP/1.1" 200 1843
  #|10.0.0.1 - frank [07/Dec/2026:10:01:12 +0800] "POST /login HTTP/1.1" 302 512
  #|172.16.0.5 - - [07/Dec/2026:10:02:30 +0800] "GET /index.html HTTP/1.1" 200 2326
  #|192.168.1.10 - - [07/Dec/2026:10:03:44 +0800] "GET /api/users HTTP/1.1" 200 4096
  #|10.0.0.1 - frank [07/Dec/2026:10:04:02 +0800] "GET /dashboard HTTP/1.1" 200 8192
  #|203.0.113.7 - - [07/Dec/2026:10:05:19 +0800] "GET /missing HTTP/1.1" 404 -
  #|203.0.113.7 - - [07/Dec/2026:10:05:20 +0800] "GET /admin HTTP/1.1" 403 256
  #|172.16.0.5 - - [07/Dec/2026:10:06:41 +0800] "GET /index.html HTTP/1.1" 304 0
  #|192.168.1.10 - - [07/Dec/2026:10:07:03 +0800] "GET /api/users HTTP/1.1" 500 128
  #|10.0.0.9 - - [07/Dec/2026:11:08:15 +0800] "GET /about HTTP/1.1" 200 1536
  #|this line is malformed on purpose
  #|

///|
test "lex_query tokenizes operators, strings, negative ints, and case-insensitive keywords" {
  let tokens = match
    lex_query("STATUS >= 500 AND path ~ '/api/*' | GROUP BY path, hour | TOP 5") {
    Ok(t) => t
    Err(e) => fail(format_query_error(e))
  }
  assert_eq(tokens[0].kind, Ident("status"))
  assert_eq(tokens[1].kind, Ge)
  assert_eq(tokens[2].kind, IntLit(500L))
  assert_eq(tokens[3].kind, KwAnd)
  assert_eq(tokens[4].kind, Ident("path"))
  assert_eq(tokens[5].kind, Match)
  assert_eq(tokens[6].kind, StringLit("/api/*"))
  assert_eq(tokens[7].kind, Pipe)
  assert_eq(tokens[8].kind, KwGroup)
  assert_eq(tokens[9].kind, KwBy)
  assert_eq(tokens[13].kind, Pipe)
  assert_eq(tokens[14].kind, KwTop)
  assert_eq(tokens[15].kind, IntLit(5L))
  assert_eq(tokens[16].kind, Eof)
}

///|
test "lex_query preserves regex escapes inside string literals" {
  let tokens = match lex_query("path ~ \"^/api/v\\d+\\.json$\"") {
    Ok(t) => t
    Err(e) => fail(format_query_error(e))
  }
  assert_eq(tokens[2].kind, StringLit("^/api/v\\d+\\.json$"))
}

///|
test "lex_query tracks 1-based line and column across newlines" {
  let tokens = match lex_query("status == 200\n  and host != \"1.2.3.4\"") {
    Ok(t) => t
    Err(e) => fail(format_query_error(e))
  }
  assert_eq(tokens[0].span, { line: 1, col: 1, })
  assert_eq(tokens[3].span, { line: 2, col: 3, })
  assert_eq(tokens[4].span, { line: 2, col: 7, })
}

///|
test "lex_query reports bare '=', bare '!', unterminated string, and bad char with line:col" {
  assert_eq(
    lex_query("status = 200"),
    Err({ line: 1, col: 8, message: "unexpected '=', expected '=='", }),
  )
  assert_eq(
    lex_query("path ! \"/a\""),
    Err({ line: 1, col: 6, message: "unexpected '!', expected '!=' or '!~'", }),
  )
  assert_eq(
    lex_query("status == 200\nand path == \"unclosed"),
    Err({ line: 2, col: 13, message: "unterminated string literal", }),
  )
  assert_eq(
    lex_query("status == @"),
    Err({ line: 1, col: 11, message: "unexpected character '@'", }),
  )
}

///|
test "compile_regex and regex_is_match handle anchors, alternation, classes, and escapes" {
  let re_api = match compile_regex("/api/*") {
    Ok(r) => r
    Err(e) => fail(e)
  }
  assert_eq(regex_is_match(re_api, "/api/users"), true)
  assert_eq(regex_is_match(re_api, "/v2/api/orders"), true)
  assert_eq(regex_is_match(re_api, "/home"), false)
  let re_exact = match compile_regex("^/api/v[1-3]+/[a-z_]+\\.json$") {
    Ok(r) => r
    Err(e) => fail(e)
  }
  assert_eq(regex_is_match(re_exact, "/api/v2/user_list.json"), true)
  assert_eq(regex_is_match(re_exact, "/api/v4/user_list.json"), false)
  assert_eq(regex_is_match(re_exact, "/x/api/v2/user_list.json"), false)
  let re_neg = match compile_regex("^/[^0-9]+$") {
    Ok(r) => r
    Err(e) => fail(e)
  }
  assert_eq(regex_is_match(re_neg, "/healthz"), true)
  assert_eq(regex_is_match(re_neg, "/v1"), false)
}

///|
test "compile_regex handles alternation, question mark, and empty-safe repetition" {
  let re = match compile_regex("^/(login|logout|api/v?\\d+)$") {
    Ok(r) => r
    Err(e) => fail(e)
  }
  assert_eq(regex_is_match(re, "/login"), true)
  assert_eq(regex_is_match(re, "/logout"), true)
  assert_eq(regex_is_match(re, "/api/42"), true)
  assert_eq(regex_is_match(re, "/api/v42"), true)
  assert_eq(regex_is_match(re, "/admin"), false)
  let re_loop = match compile_regex("^(a*)*b$") {
    Ok(r) => r
    Err(e) => fail(e)
  }
  assert_eq(regex_is_match(re_loop, "aaaab"), true)
  assert_eq(regex_is_match(re_loop, "aaaa"), false)
}

///|
test "compile_regex rejects malformed patterns without panicking" {
  assert_eq(compile_regex("[abc") is Err(_), true)
  assert_eq(compile_regex("(abc") is Err(_), true)
  assert_eq(compile_regex("abc)") is Err(_), true)
  assert_eq(compile_regex("*abc") is Err(_), true)
  assert_eq(compile_regex("a**") is Err(_), true)
  assert_eq(compile_regex("[z-a]") is Err(_), true)
  assert_eq(compile_regex("abc\\") is Err(_), true)
}

///|
test "parse_query enforces precedence: or < and < not" {
  let plan = match
    parse_query("status == 200 or not status == 404 and path ~ \"^/api\"") {
    Ok(p) => p
    Err(e) => fail(format_query_error(e))
  }
  assert_eq(
    plan.filter,
    Some(
      Or(
        Compare(Status, Eq, IntVal(200L)),
        And(
          Not(Compare(Status, Eq, IntVal(404L))),
          Compare(Path, Match, StrVal("^/api")),
        ),
      ),
    ),
  )
}

///|
test "parse_query handles parenthesized expressions and in-lists" {
  let plan = match
    parse_query(
      "where (status == 500 or status == 502) and method in (\"GET\", \"POST\") | group by path | top 3 by errors asc",
    ) {
    Ok(p) => p
    Err(e) => fail(format_query_error(e))
  }
  assert_eq(
    plan.filter,
    Some(
      And(
        Or(Compare(Status, Eq, IntVal(500L)), Compare(Status, Eq, IntVal(502L))),
        InList(Method, [StrVal("GET"), StrVal("POST")]),
      ),
    ),
  )
  assert_eq(plan.group_by, [Path])
  assert_eq(plan.top_n, Some(3))
  assert_eq(plan.sort_metric, Errors)
  assert_eq(plan.sort_order, Asc)
}

///|
test "parse_query allows starting directly with group by, sort, or top" {
  let p1 = match
    parse_query("group by status | sort by requests desc | limit 5") {
    Ok(p) => p
    Err(e) => fail(format_query_error(e))
  }
  assert_eq(p1.filter, None)
  assert_eq(p1.group_by, [Status])
  assert_eq(p1.top_n, Some(5))
  assert_eq(p1.sort_metric, Requests)
  assert_eq(p1.sort_order, Desc)
}

///|
test "parse_query reports expected/got diagnostics with line:col" {
  assert_eq(
    parse_query(""),
    Err({
      line: 1,
      col: 1,
      message: "expected query expression, got end of input",
    }),
  )
  assert_eq(
    parse_query("status == 200 | group path"),
    Err({
      line: 1,
      col: 23,
      message: "expected 'by' after 'group', got identifier 'path'",
    }),
  )
  assert_eq(
    parse_query("status == 200 |"),
    Err({
      line: 1,
      col: 16,
      message: "expected pipeline stage after '|', got end of input",
    }),
  )
  assert_eq(
    parse_query("unknown_col == 1"),
    Err({
      line: 1,
      col: 1,
      message: "unknown field 'unknown_col' (expected status, host, path, method, protocol, hour, or bytes)",
    }),
  )
}

///|
test "parse_query rejects type mismatches, duplicate group fields, and invalid regex" {
  assert_eq(parse_query("path > 100") is Err(_), true)
  assert_eq(parse_query("status ~ \"50.*\"") is Err(_), true)
  assert_eq(parse_query("status == \"200\"") is Err(_), true)
  assert_eq(parse_query("path ~ \"[unclosed\"") is Err(_), true)
  assert_eq(parse_query("group by host, host") is Err(_), true)
  assert_eq(parse_query("top -1") is Err(_), true)
}

///|
test "run_query filters, groups, and ranks CLF logs accurately" {
  let table = match
    run_query(
      query_sample_clf, "status >= 200 and path ~ \"/api/*\" | group by path, hour | top 10 by requests",
    ) {
    Ok(t) => t
    Err(e) => fail(format_query_error(e))
  }
  assert_eq(table.columns, [
    "path", "hour", "requests", "bytes", "errors", "error_rate_bps", "avg_bytes",
    "not_found",
  ])
  assert_eq(table.matched_entries, 2)
  assert_eq(table.total_entries, 11)
  assert_eq(table.malformed, 1)
  assert_eq(table.rows, [
    ["/api/users", "10", "2", "4224", "1", "5000", "2112", "0"],
  ])
}

///|
test "run_query returns empty rows cleanly when filter matches nothing" {
  let table = match
    run_query(
      query_sample_clf, "status == 503 | group by host | top 5 by requests",
    ) {
    Ok(t) => t
    Err(e) => fail(format_query_error(e))
  }
  assert_eq(table.matched_entries, 0)
  assert_eq(table.rows, [])
  let ungrouped = match run_query(query_sample_clf, "status == 503") {
    Ok(t) => t
    Err(e) => fail(format_query_error(e))
  }
  assert_eq(ungrouped.matched_entries, 0)
  assert_eq(ungrouped.rows, [])
}

///|
test "run_query handles top 0 and limit 0 without panicking" {
  let table = match run_query(query_sample_clf, "group by status | top 0") {
    Ok(t) => t
    Err(e) => fail(format_query_error(e))
  }
  assert_eq(table.rows, [])
  assert_eq(table.matched_entries, 11)
}

///|
test "run_query ungrouped rows support sorting and limit" {
  let table = match
    run_query(query_sample_clf, "status == 200 | sort by bytes desc | limit 2") {
    Ok(t) => t
    Err(e) => fail(format_query_error(e))
  }
  assert_eq(table.columns, ["host", "method", "path", "status", "bytes", "hour"])
  assert_eq(table.rows, [
    ["10.0.0.1", "GET", "/dashboard", "200", "8192", "10"],
    ["192.168.1.10", "GET", "/api/users", "200", "4096", "10"],
  ])
}

///|
test "run_query tie-breaking sorts equal metric rows by group key ascending" {
  let log =
    #|10.0.0.2 - - [07/Dec/2026:10:00:00 +0800] "GET /b HTTP/1.1" 200 100
    #|10.0.0.1 - - [07/Dec/2026:10:00:01 +0800] "GET /a HTTP/1.1" 200 100
    #|10.0.0.3 - - [07/Dec/2026:10:00:02 +0800] "GET /c HTTP/1.1" 200 100
  let table = match run_query(log, "group by path | top 2 by requests") {
    Ok(t) => t
    Err(e) => fail(format_query_error(e))
  }
  assert_eq(table.rows.length(), 2)
  assert_eq(table.rows[0][0], "/a")
  assert_eq(table.rows[1][0], "/b")
}

///|
test "run_query avoids Int32 overflow on >2.1G bytes and error_rate_bps" {
  let big_log =
    #|10.0.0.1 - - [07/Dec/2026:10:00:00 +0800] "GET /big HTTP/1.1" 200 2000000000
    #|10.0.0.1 - - [07/Dec/2026:10:00:01 +0800] "GET /big HTTP/1.1" 500 2000000000
  let table = match run_query(big_log, "group by path") {
    Ok(t) => t
    Err(e) => fail(format_query_error(e))
  }
  assert_eq(table.rows, [
    ["/big", "2", "4000000000", "1", "5000", "2000000000", "0"],
  ])
}

///|
test "run_query handles zero-byte requests and zero-error groups cleanly" {
  let log =
    #|10.0.0.1 - - [07/Dec/2026:10:00:00 +0800] "GET /ok HTTP/1.1" 304 0
  let table = match run_query(log, "group by path") {
    Ok(t) => t
    Err(e) => fail(format_query_error(e))
  }
  assert_eq(table.rows, [["/ok", "1", "0", "0", "0", "0", "0"]])
}

///|
test "eval_query_on_index matches eval_query_full_scan across complex queries" {
  let index = build_log_index_from_text(query_sample_clf, Some(Clf))
  let queries = [
    "status == 200 | group by path", "status >= 400 and hour == 10 | group by host, status",
    "host == \"192.168.1.10\" or status == 404 | group by status | sort by bytes desc",
    "path ~ \"^/api/.*\" and not status == 500 | group by path", "status in (200, 404, 500) and bytes >= 128 | group by hour | sort by requests asc",
    "method == \"POST\" | group by host", "path == \"/index.html\" | group by host",
  ]
  for q in queries {
    let plan = match parse_query(q) {
      Ok(p) => p
      Err(e) => fail(format_query_error(e))
    }
    let idx_res = eval_query_on_index(index, plan)
    let scan_res = eval_query_full_scan(index.entries, index.malformed, plan)
    assert_eq(idx_res, scan_res)
  }
}

///|
test "plan_index_candidates narrows candidate set for indexed predicates" {
  let index = build_log_index_from_text(query_sample_clf, Some(Clf))
  let p_status = match parse_query("status >= 500") {
    Ok(p) => p
    Err(e) => fail(format_query_error(e))
  }
  assert_eq(plan_index_candidates(index, p_status.filter.unwrap()), Some([9]))
  let p_prefix = match parse_query("path ~ \"^/api/.*\" and status == 200") {
    Ok(p) => p
    Err(e) => fail(format_query_error(e))
  }
  assert_eq(plan_index_candidates(index, p_prefix.filter.unwrap()), Some([4]))
  let p_hour = match parse_query("hour == 11") {
    Ok(p) => p
    Err(e) => fail(format_query_error(e))
  }
  assert_eq(plan_index_candidates(index, p_hour.filter.unwrap()), Some([10]))
}

///|
test "query results match conformance_view metrics for status, path, host, and hour" {
  let stats = analyze_with(query_sample_clf, Clf, 0)
  // status counts
  let q_status = match
    run_query_with(
      query_sample_clf,
      Clf,
      "group by status | sort by requests desc",
    ) {
    Ok(t) => t
    Err(e) => fail(format_query_error(e))
  }
  assert_eq(q_status.matched_entries, stats.total)
  assert_eq(q_status.malformed, stats.malformed)
  let status_pairs : Array[(String, Int32)] = []
  for row in q_status.rows {
    status_pairs.push((row[0], parse_non_negative_int(row[1]).unwrap()))
  }
  assert_eq(status_pairs, stats.status_counts)
  // requested paths
  let q_paths = match
    run_query_with(
      query_sample_clf,
      Clf,
      "group by path | sort by requests desc",
    ) {
    Ok(t) => t
    Err(e) => fail(format_query_error(e))
  }
  let path_pairs : Array[(String, Int32)] = []
  for row in q_paths.rows {
    path_pairs.push((row[0], parse_non_negative_int(row[1]).unwrap()))
  }
  assert_eq(path_pairs, stats.top_paths)
  // hosts
  let q_hosts = match
    run_query_with(
      query_sample_clf,
      Clf,
      "group by host | sort by requests desc",
    ) {
    Ok(t) => t
    Err(e) => fail(format_query_error(e))
  }
  let host_pairs : Array[(String, Int32)] = []
  for row in q_hosts.rows {
    host_pairs.push((row[0], parse_non_negative_int(row[1]).unwrap()))
  }
  assert_eq(host_pairs, stats.top_ips)
  // hours
  let q_hours = match
    run_query_with(
      query_sample_clf,
      Clf,
      "group by hour | sort by requests desc",
    ) {
    Ok(t) => t
    Err(e) => fail(format_query_error(e))
  }
  assert_eq(q_hours.rows.length(), 2)
  assert_eq(q_hours.rows[0][0], "10")
  assert_eq(q_hours.rows[0][1], "10") // 10 requests in hour 10
  assert_eq(q_hours.rows[0][3], "3") // 3 errors (404, 403, 500) in hour 10
  assert_eq(q_hours.rows[1][0], "11")
  assert_eq(q_hours.rows[1][1], "1")
  assert_eq(q_hours.rows[1][3], "0")
}

///|
test "run_query_with supports JSON-lines and multiline nginx-error logs" {
  let json_log =
    #|{"host":"10.0.0.1","status":200,"bytes":100,"request_uri":"/index.html","time_iso8601":"2026-12-07T10:00:01+08:00"}
    #|{"host":"10.0.0.1","status":500,"bytes":250,"request_uri":"/api/orders","time_iso8601":"2026-12-07T10:00:02+08:00"}
    #|{"host":"192.0.2.9","status":404,"request_uri":"/missing","time_iso8601":"2026-12-07T10:00:03+08:00"}
  let jr = match
    run_query_with(json_log, Json, "status >= 400 | group by status") {
    Ok(t) => t
    Err(e) => fail(format_query_error(e))
  }
  assert_eq(jr.matched_entries, 2)
  assert_eq(jr.rows, [
    ["404", "1", "0", "1", "10000", "0", "1"],
    ["500", "1", "250", "1", "10000", "250", "0"],
  ])
  let err_log =
    #|2026/12/07 10:15:30 [error] 1001#0: *88 FastCGI sent in stderr: "PHP message: boom
    #|Stack trace:
    #|#0 {main}" while reading response header from upstream, client: 10.0.0.5, server: example.com, request: "POST /api/orders HTTP/1.1"
    #|2026/12/07 10:42:05 [crit] 1001#0: *109 lua aborted, client: 172.16.0.8, server: example.com, request: "GET /admin HTTP/1.1"
  let er = match run_query(err_log, "method == \"POST\" | group by path") {
    Ok(t) => t
    Err(e) => fail(format_query_error(e))
  }
  assert_eq(er.matched_entries, 1)
  assert_eq(er.rows, [["/api/orders", "1", "0", "1", "10000", "0", "0"]])
}

///|
test "format_query_table and json_query_table escape control characters safely" {
  let tricky = "10.0.0.1 - - [07/Dec/2026:10:00:00 +0800] \"GET /bad\u0001path HTTP/1.1\" 200 10\n"
  let table = match run_query(tricky, "group by path") {
    Ok(t) => t
    Err(e) => fail(format_query_error(e))
  }
  let json_out = json_query_table(table)
  let parsed = @json.parse(json_out) catch {
    err => fail("invalid JSON from json_query_table: \{err}")
  }
  match parsed {
    Json::Object(obj) =>
      assert_eq(obj.get("matched"), Some(Json::number(1.0, repr="1")))
    _ => fail("expected JSON object")
  }
  let text_out = format_query_table(table)
  assert_eq(text_out.contains("-- matched: 1/1 (malformed: 0, rows: 1)"), true)
}

///|
test "query_field_of_label and query_metric_of_label resolve canonical names and aliases" {
  assert_eq(query_field_of_label("IP"), Some(Host))
  assert_eq(query_field_of_label("uri"), Some(Path))
  assert_eq(query_field_of_label("size"), Some(Bytes))
  assert_eq(query_field_of_label("nope"), None)
  assert_eq(query_metric_of_label("hits"), Some(Requests))
  assert_eq(query_metric_of_label("err_bps"), Some(ErrorRateBps))
  assert_eq(query_metric_of_label("avg"), Some(AvgBytes))
  assert_eq(query_metric_of_label("404"), Some(NotFound))
  assert_eq(query_metric_of_label("unknown"), None)
}

///|
test "run_query handles !~ operator and metric-based sorting by error_rate_bps and avg_bytes" {
  let table = match
    run_query(
      query_sample_clf, "path !~ \"^/style\" | group by host | top 2 by error_rate_bps desc",
    ) {
    Ok(t) => t
    Err(e) => fail(format_query_error(e))
  }
  // 203.0.113.7 has 2/2 errors (10000 bps), 192.168.1.10 (excluding /style.css) has 1/3 errors (3333 bps)
  assert_eq(table.rows[0][0], "203.0.113.7")
  assert_eq(table.rows[0][4], "10000")
  assert_eq(table.rows[1][0], "192.168.1.10")
  assert_eq(table.rows[1][4], "3333")
  let avg_t = match
    run_query(query_sample_clf, "group by host | top 1 by avg_bytes desc") {
    Ok(t) => t
    Err(e) => fail(format_query_error(e))
  }
  // 10.0.0.1 has /login (512) + /dashboard (8192) -> avg 4352
  assert_eq(avg_t.rows[0][0], "10.0.0.1")
  assert_eq(avg_t.rows[0][5], "4352")
}

///|
test "lex_query decodes string escapes and comparison operator tokens accurately" {
  let tokens = match
    lex_query("method != 'POST' and path !~ \"\\\\tmp\\t\" and bytes <= 1024") {
    Ok(t) => t
    Err(e) => fail(format_query_error(e))
  }
  assert_eq(tokens[1].kind, Ne)
  assert_eq(tokens[2].kind, StringLit("POST"))
  assert_eq(tokens[5].kind, NotMatch)
  assert_eq(tokens[6].kind, StringLit("\\tmp\t"))
  assert_eq(tokens[9].kind, Le)
  assert_eq(tokens[10].kind, IntLit(1024L))
}

///|
test "compile_regex supports \\d, \\D, \\w, \\W, \\s, \\S, and dot excluding newline" {
  let re_w = compile_regex("^\\w+\\s+\\S+$").unwrap()
  assert_eq(regex_is_match(re_w, "GET /ok"), true)
  assert_eq(regex_is_match(re_w, "GET  /ok"), true)
  assert_eq(regex_is_match(re_w, "GET"), false)
  let re_d = compile_regex("^\\d+\\D+$").unwrap()
  assert_eq(regex_is_match(re_d, "404notfound"), true)
  assert_eq(regex_is_match(re_d, "4041"), false)
  let re_dot = compile_regex("^a.b$").unwrap()
  assert_eq(regex_is_match(re_dot, "axb"), true)
  assert_eq(regex_is_match(re_dot, "a\nb"), false)
}

///|
test "parse_query supports multiline pipeline with filter stage" {
  let q = "status >= 200\n| filter path ~ \"/api/*\"\n| group by method\n| sort by requests asc"
  let table = match run_query(query_sample_clf, q) {
    Ok(t) => t
    Err(e) => fail(format_query_error(e))
  }
  assert_eq(table.matched_entries, 2)
  assert_eq(table.rows, [["GET", "2", "4224", "1", "5000", "2112", "0"]])
}

///|
test "run_query filters by protocol, method, and byte bounds" {
  let table = match
    run_query(
      query_sample_clf, "protocol == \"HTTP/1.1\" and method != \"POST\" and bytes > 2000 and bytes < 5000 | group by path",
    ) {
    Ok(t) => t
    Err(e) => fail(format_query_error(e))
  }
  assert_eq(table.matched_entries, 3)
  assert_eq(table.rows, [
    ["/index.html", "2", "4652", "0", "0", "2326", "0"],
    ["/api/users", "1", "4096", "0", "0", "4096", "0"],
  ])
}

///|
test "run_query handles entries with missing hour consistently across index and full scan" {
  let mixed =
    #|10.0.0.1 - - [bad-date] "GET /no-hour HTTP/1.1" 200 50
    #|10.0.0.2 - - [07/Dec/2026:09:00:00 +0800] "GET /with-hour HTTP/1.1" 200 100
  let index = build_log_index_from_text(mixed, Some(Clf))
  let p_eq = parse_query("hour == 9 | group by path").unwrap()
  assert_eq(
    eval_query_on_index(index, p_eq),
    eval_query_full_scan(index.entries, index.malformed, p_eq),
  )
  assert_eq(eval_query_on_index(index, p_eq).matched_entries, 1)
  let p_all = parse_query("group by hour | sort by requests asc").unwrap()
  assert_eq(eval_query_on_index(index, p_all).rows, [
    ["-", "1", "50", "0", "0", "50", "0"],
    ["09", "1", "100", "0", "0", "100", "0"],
  ])
}

///|
test "run_query ranks by not_found metric accurately" {
  let table = match
    run_query(query_sample_clf, "group by path | top 1 by not_found desc") {
    Ok(t) => t
    Err(e) => fail(format_query_error(e))
  }
  assert_eq(table.rows, [["/missing", "1", "0", "1", "10000", "0", "1"]])
}

///|
test "run_query supports string in-list and negated filter pushdown equivalence" {
  let index = build_log_index_from_text(query_sample_clf, Some(Clf))
  let plan = parse_query(
    "host in (\"10.0.0.1\", \"10.0.0.9\") and not (status == 302) | group by host",
  ).unwrap()
  let idx_res = eval_query_on_index(index, plan)
  let scan_res = eval_query_full_scan(index.entries, index.malformed, plan)
  assert_eq(idx_res, scan_res)
  assert_eq(idx_res.rows, [
    ["10.0.0.1", "1", "8192", "0", "0", "8192", "0"],
    ["10.0.0.9", "1", "1536", "0", "0", "1536", "0"],
  ])
}

///|
test "format_query_error and build_log_index work on direct LogEntry arrays" {
  assert_eq(
    format_query_error({ line: 2, col: 10, message: "bad token", }),
    "line 2:10: bad token",
  )
  let entries : Array[LogEntry] = [
    {
      ip: "127.0.0.1",
      http_method: "GET",
      path: "/ping",
      protocol: "HTTP/1.1",
      status: 200,
      bytes: 4L,
      hour: Some(0),
      referrer: None,
      agent: None,
    },
  ]
  let idx = build_log_index(entries, malformed=2)
  let res = eval_query_on_index(
    idx,
    parse_query("status == 200 | group by host").unwrap(),
  )
  assert_eq(res.malformed, 2)
  assert_eq(res.rows, [["127.0.0.1", "1", "4", "0", "0", "4", "0"]])
}

///|
test "build_log_index_with_limit degrades and clears postings when budget is exceeded" {
  let idx_full = build_log_index_from_text(query_sample_clf, Some(Clf))
  assert_eq(idx_full.degraded, false)
  assert_eq(idx_full.max_index_bytes, DEFAULT_MAX_INDEX_BYTES)
  assert_eq(idx_full.estimated_bytes > 0L, true)
  let idx_small = build_log_index_from_text_with_limit(
    query_sample_clf,
    Some(Clf),
    64L,
  )
  assert_eq(idx_small.degraded, true)
  assert_eq(idx_small.max_index_bytes, 64L)
  assert_eq(idx_small.estimated_bytes, 0L)
  assert_eq(idx_small.by_hour.length(), 0)
  assert_eq(idx_small.by_status.length(), 0)
  assert_eq(idx_small.by_status_class.length(), 0)
  assert_eq(idx_small.by_host.length(), 0)
  assert_eq(idx_small.by_method.length(), 0)
  assert_eq(idx_small.by_path_prefix.length(), 0)
  let plan = parse_query("status == 200 and path ~ \"^/api\"").unwrap()
  assert_eq(plan_index_candidates(idx_small, plan.filter.unwrap()), None)
}

///|
test "run_query_with_limit produces identical results across indexed, degraded, and zero-budget modes" {
  let query = "status >= 200 and path ~ \"/api/*\" | group by path | top 5 by requests"
  let indexed = match
    run_query_with_limit(
      query_sample_clf,
      Some(Clf),
      query,
      DEFAULT_MAX_INDEX_BYTES,
    ) {
    Ok(t) => t
    Err(e) => fail(format_query_error(e))
  }
  let degraded = match
    run_query_with_limit(query_sample_clf, Some(Clf), query, 64L) {
    Ok(t) => t
    Err(e) => fail(format_query_error(e))
  }
  let disabled = match
    run_query_with_limit(query_sample_clf, Some(Clf), query, 0L) {
    Ok(t) => t
    Err(e) => fail(format_query_error(e))
  }
  assert_eq(degraded, indexed)
  assert_eq(disabled, indexed)
  assert_eq(json_query_table(degraded), json_query_table(indexed))
  assert_eq(format_query_table(disabled), format_query_table(indexed))
}

///|
test "build_log_index_with_limit handles zero and negative limits gracefully" {
  let idx_zero = build_log_index_from_text_with_limit(
    query_sample_clf,
    None,
    0L,
  )
  assert_eq(idx_zero.degraded, true)
  assert_eq(idx_zero.max_index_bytes, 0L)
  assert_eq(idx_zero.estimated_bytes, 0L)
  assert_eq(idx_zero.entries.length(), 11)
  assert_eq(idx_zero.malformed, 1)
  let idx_neg = build_log_index_from_text_with_limit(
    query_sample_clf,
    None,
    -50L,
  )
  assert_eq(idx_neg.degraded, true)
  assert_eq(idx_neg.max_index_bytes, 0L)
  assert_eq(idx_neg.estimated_bytes, 0L)
}

///|
test "parse_non_negative_int64 accepts valid bounds and rejects invalid inputs" {
  assert_eq(parse_non_negative_int64("0"), Some(0L))
  assert_eq(parse_non_negative_int64("67108864"), Some(67108864L))
  assert_eq(
    parse_non_negative_int64("9223372036854775807"),
    Some(9223372036854775807L),
  )
  assert_eq(parse_non_negative_int64("9223372036854775808"), None)
  assert_eq(parse_non_negative_int64("-1"), None)
  assert_eq(parse_non_negative_int64("abc"), None)
  assert_eq(parse_non_negative_int64(""), None)
}
