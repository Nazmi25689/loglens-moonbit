///|
/// Queryable fields on a parsed `LogEntry`.
#derive(Eq, Debug)
pub enum QueryField {
  Status
  Host
  Path
  Method
  Protocol
  Hour
  Bytes
}

///|
/// Return the canonical lowercase label for a `QueryField`.
pub fn query_field_label(field : QueryField) -> String {
  match field {
    Status => "status"
    Host => "host"
    Path => "path"
    Method => "method"
    Protocol => "protocol"
    Hour => "hour"
    Bytes => "bytes"
  }
}

///|
/// Resolve a field name (or common alias such as `ip`, `uri`, `size`) to `QueryField`.
pub fn query_field_of_label(name : String) -> QueryField? {
  match ascii_lower(name) {
    "status" | "code" => Some(Status)
    "host" | "ip" | "client" | "remote_addr" => Some(Host)
    "path" | "uri" | "request_uri" => Some(Path)
    "method" | "http_method" => Some(Method)
    "protocol" | "proto" => Some(Protocol)
    "hour" => Some(Hour)
    "bytes" | "size" | "body_bytes_sent" => Some(Bytes)
    _ => None
  }
}

///|
/// Return true if `field` has an integer domain (`status`, `hour`, `bytes`).
pub fn is_numeric_field(field : QueryField) -> Bool {
  match field {
    Status | Hour | Bytes => true
    Host | Path | Method | Protocol => false
  }
}

///|
/// Comparison operators supported in filter predicates.
#derive(Eq, Debug)
pub enum CompareOp {
  Eq
  Ne
  Lt
  Le
  Gt
  Ge
  Match
  NotMatch
}

///|
/// Return the operator spelling for diagnostics.
pub fn compare_op_label(op : CompareOp) -> String {
  match op {
    Eq => "=="
    Ne => "!="
    Lt => "<"
    Le => "<="
    Gt => ">"
    Ge => ">="
    Match => "~"
    NotMatch => "!~"
  }
}

///|
/// Scalar literal value on the right-hand side of a predicate.
#derive(Eq, Debug)
pub enum QueryValue {
  IntVal(Int64)
  StrVal(String)
}

///|
/// Boolean filter expression over `LogEntry` fields.
#derive(Eq, Debug)
pub enum FilterExpr {
  Compare(QueryField, CompareOp, QueryValue)
  InList(QueryField, Array[QueryValue])
  And(FilterExpr, FilterExpr)
  Or(FilterExpr, FilterExpr)
  Not(FilterExpr)
}

///|
/// Aggregation metrics available in `top` and `sort` clauses.
#derive(Eq, Debug)
pub enum QueryMetric {
  Requests
  Bytes
  Errors
  ErrorRateBps
  AvgBytes
  NotFound
}

///|
/// Return the canonical column header for a `QueryMetric`.
pub fn query_metric_label(metric : QueryMetric) -> String {
  match metric {
    Requests => "requests"
    Bytes => "bytes"
    Errors => "errors"
    ErrorRateBps => "error_rate_bps"
    AvgBytes => "avg_bytes"
    NotFound => "not_found"
  }
}

///|
/// Resolve a metric name (including common aliases) to `QueryMetric`.
pub fn query_metric_of_label(name : String) -> QueryMetric? {
  match ascii_lower(name) {
    "requests" | "hits" | "count" => Some(Requests)
    "bytes" | "bandwidth" => Some(Bytes)
    "errors" | "err" | "errors_4xx" => Some(Errors)
    "error_rate_bps" | "error_rate" | "err_bps" => Some(ErrorRateBps)
    "avg_bytes" | "avg" => Some(AvgBytes)
    "not_found" | "404" => Some(NotFound)
    _ => None
  }
}

///|
/// Sort direction for ranked query results.
#derive(Eq, Debug)
pub enum SortOrder {
  Desc
  Asc
}

///|
/// Compiled query plan produced by `parse_query`.
#derive(Eq, Debug)
pub struct QueryPlan {
  filter : FilterExpr?
  group_by : Array[QueryField]
  top_n : Int32?
  sort_metric : QueryMetric
  sort_order : SortOrder
}

///|
/// Generic tabular query result produced by `query_eval`.
#derive(Eq, Debug)
pub struct QueryTable {
  columns : Array[String]
  rows : Array[Array[String]]
  matched_entries : Int32
  total_entries : Int32
  malformed : Int32
}
