use core::ffi::c_void;

pub const HTTP_ABI_VERSION: u32 = 15;

pub const HTTP_SUCCESS: i32 = 0;
pub const HTTP_ERROR_NULL_POINTER: i32 = -1;
pub const HTTP_ERROR_INVALID_ARGUMENT: i32 = -2;
pub const HTTP_ERROR_LOCK_POISONED: i32 = -3;
pub const HTTP_ERROR_DUPLICATE_ROUTE_NAME: i32 = -4;
pub const HTTP_ERROR_DUPLICATE_ROUTE: i32 = -5;
pub const HTTP_ERROR_RUNTIME: i32 = -6;
pub const HTTP_ERROR_ALREADY_RUNNING: i32 = -7;
pub const HTTP_ERROR_NOT_RUNNING: i32 = -8;
pub const HTTP_ERROR_UNSUPPORTED: i32 = -9;
pub const HTTP_ERROR_NO_REQUEST: i32 = 1;
pub const HTTP_STREAM_CHUNK_DATA: u8 = 1;
pub const HTTP_STREAM_CHUNK_END: u8 = 2;
pub const HTTP_STREAM_CHUNK_ERROR: u8 = 3;
pub const HTTP_STREAM_CHUNK_CANCELLED: u8 = 4;

pub const HTTP_BODY_NONE: u8 = 0;
pub const HTTP_BODY_BUFFER: u8 = 1;
pub const HTTP_BODY_STREAM: u8 = 2;
pub const HTTP_BODY_WEBSOCKET: u8 = 3;
pub const HTTP_BODY_JSON: u8 = 4;
pub const HTTP_BODY_CBOR: u8 = 5;
pub const HTTP_BODY_MESSAGEPACK: u8 = 6;
pub const HTTP_BODY_JSONL: u8 = 7;
pub const HTTP_BODY_NDJSON: u8 = 8;

pub const HTTP_JSON_NULL: u8 = 0;
pub const HTTP_JSON_BOOL: u8 = 1;
pub const HTTP_JSON_I64: u8 = 2;
pub const HTTP_JSON_U64: u8 = 3;
pub const HTTP_JSON_F64: u8 = 4;
pub const HTTP_JSON_STRING: u8 = 5;
pub const HTTP_JSON_ARRAY: u8 = 6;
pub const HTTP_JSON_OBJECT: u8 = 7;

pub const HTTP_WEBSOCKET_MESSAGE_TEXT: u8 = 1;
pub const HTTP_WEBSOCKET_MESSAGE_BINARY: u8 = 2;
pub const HTTP_WEBSOCKET_MESSAGE_PING: u8 = 3;
pub const HTTP_WEBSOCKET_MESSAGE_PONG: u8 = 4;
pub const HTTP_WEBSOCKET_MESSAGE_CLOSE: u8 = 5;
pub const HTTP_WEBSOCKET_MESSAGE_ERROR: u8 = 6;

pub const HTTP_FEATURE_HTTP1: u64 = 1 << 0;
pub const HTTP_FEATURE_HTTP2: u64 = 1 << 1;
pub const HTTP_FEATURE_HTTP3: u64 = 1 << 2;
pub const HTTP_FEATURE_STREAMING: u64 = 1 << 3;
pub const HTTP_FEATURE_CLIENT: u64 = 1 << 4;
pub const HTTP_FEATURE_SERVER: u64 = 1 << 5;
pub const HTTP_FEATURE_ROUTE_TABLES: u64 = 1 << 6;
pub const HTTP_FEATURE_NAMED_ROUTES: u64 = 1 << 7;
pub const HTTP_FEATURE_WEBSOCKET: u64 = 1 << 8;
pub const HTTP_FEATURE_JSON: u64 = 1 << 9;
pub const HTTP_FEATURE_CBOR: u64 = 1 << 10;
pub const HTTP_FEATURE_MESSAGEPACK: u64 = 1 << 11;
pub const HTTP_FEATURE_JSONL: u64 = 1 << 12;
pub const HTTP_FEATURE_NDJSON: u64 = 1 << 13;
pub const HTTP_FEATURE_TRACING: u64 = 1 << 14;

pub const HTTP_FEATURE_FLAGS: u64 = HTTP_FEATURE_HTTP1
    | HTTP_FEATURE_HTTP2
    | HTTP_FEATURE_HTTP3
    | HTTP_FEATURE_STREAMING
    | HTTP_FEATURE_CLIENT
    | HTTP_FEATURE_SERVER
    | HTTP_FEATURE_ROUTE_TABLES
    | HTTP_FEATURE_NAMED_ROUTES
    | HTTP_FEATURE_WEBSOCKET
    | HTTP_FEATURE_JSON
    | HTTP_FEATURE_CBOR
    | HTTP_FEATURE_MESSAGEPACK
    | HTTP_FEATURE_JSONL
    | HTTP_FEATURE_NDJSON
    | HTTP_FEATURE_TRACING;

pub const HTTP_TRACE_RECORD_EVENT: u8 = 1;
pub const HTTP_TRACE_RECORD_SPAN_NEW: u8 = 2;
pub const HTTP_TRACE_RECORD_SPAN_RECORD: u8 = 3;
pub const HTTP_TRACE_RECORD_SPAN_FOLLOWS_FROM: u8 = 4;
pub const HTTP_TRACE_RECORD_SPAN_ENTER: u8 = 5;
pub const HTTP_TRACE_RECORD_SPAN_EXIT: u8 = 6;
pub const HTTP_TRACE_RECORD_SPAN_CLOSE: u8 = 7;

pub const HTTP_TRACE_LEVEL_TRACE: u8 = 1;
pub const HTTP_TRACE_LEVEL_DEBUG: u8 = 2;
pub const HTTP_TRACE_LEVEL_INFO: u8 = 3;
pub const HTTP_TRACE_LEVEL_WARN: u8 = 4;
pub const HTTP_TRACE_LEVEL_ERROR: u8 = 5;

pub const HTTP_TRACE_VALUE_NULL: u8 = 0;
pub const HTTP_TRACE_VALUE_BOOL: u8 = 1;
pub const HTTP_TRACE_VALUE_I64: u8 = 2;
pub const HTTP_TRACE_VALUE_U64: u8 = 3;
pub const HTTP_TRACE_VALUE_I128: u8 = 4;
pub const HTTP_TRACE_VALUE_U128: u8 = 5;
pub const HTTP_TRACE_VALUE_F64: u8 = 6;
pub const HTTP_TRACE_VALUE_STRING: u8 = 7;
pub const HTTP_TRACE_VALUE_BYTES: u8 = 8;
pub const HTTP_TRACE_VALUE_DEBUG: u8 = 9;
pub const HTTP_TRACE_VALUE_ERROR: u8 = 10;
pub const HTTP_TRACE_VALUE_ARRAY: u8 = 11;
pub const HTTP_TRACE_VALUE_OBJECT: u8 = 12;

pub const HTTP_TRACE_OVERFLOW_DROP_NEWEST: u8 = 1;
pub const HTTP_TRACE_OVERFLOW_DROP_OLDEST: u8 = 2;
pub const HTTP_TRACE_OVERFLOW_BLOCK: u8 = 3;

pub const HTTP_TRACE_FMT_OFF: u8 = 0;
pub const HTTP_TRACE_FMT_FULL: u8 = 1;
pub const HTTP_TRACE_FMT_COMPACT: u8 = 2;
pub const HTTP_TRACE_FMT_PRETTY: u8 = 3;
pub const HTTP_TRACE_FMT_JSON: u8 = 4;

pub const HTTP_TRACE_FMT_OUTPUT_STDERR: u8 = 1;
pub const HTTP_TRACE_FMT_OUTPUT_QUEUE: u8 = 2;
pub const HTTP_TRACE_FMT_OUTPUT_BOTH: u8 = 3;

pub const HTTP_TRACE_CAPTURE_EVENTS: u64 = 1 << 0;
pub const HTTP_TRACE_CAPTURE_SPAN_NEW: u64 = 1 << 1;
pub const HTTP_TRACE_CAPTURE_SPAN_RECORD: u64 = 1 << 2;
pub const HTTP_TRACE_CAPTURE_FOLLOWS_FROM: u64 = 1 << 3;
pub const HTTP_TRACE_CAPTURE_ENTER: u64 = 1 << 4;
pub const HTTP_TRACE_CAPTURE_EXIT: u64 = 1 << 5;
pub const HTTP_TRACE_CAPTURE_CLOSE: u64 = 1 << 6;

pub const HTTP_TRACE_CAPTURE_ALL: u64 = HTTP_TRACE_CAPTURE_EVENTS
    | HTTP_TRACE_CAPTURE_SPAN_NEW
    | HTTP_TRACE_CAPTURE_SPAN_RECORD
    | HTTP_TRACE_CAPTURE_FOLLOWS_FROM
    | HTTP_TRACE_CAPTURE_ENTER
    | HTTP_TRACE_CAPTURE_EXIT
    | HTTP_TRACE_CAPTURE_CLOSE;

#[repr(C)]
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct ByteSlice {
    pub ptr: *const u8,
    pub len: usize,
}

#[repr(C)]
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct OwnedBuffer {
    pub ptr: *mut u8,
    pub len: usize,
    pub owner: *mut c_void,
}

#[repr(C)]
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct HttpHeader {
    pub name: ByteSlice,
    pub value: ByteSlice,
}

#[repr(C)]
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct HttpError {
    pub code: i32,
    pub message: OwnedBuffer,
}

#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct HttpJsonValue {
    pub kind: u8,
    pub bool_value: u8,
    pub i64_value: i64,
    pub u64_value: u64,
    pub f64_value: f64,
    pub string_value: ByteSlice,
    pub elements: *const HttpJsonValue,
    pub element_count: usize,
    pub members: *const HttpJsonMember,
    pub member_count: usize,
}

impl HttpJsonValue {
    pub const fn null() -> Self {
        Self {
            kind: HTTP_JSON_NULL,
            bool_value: 0,
            i64_value: 0,
            u64_value: 0,
            f64_value: 0.0,
            string_value: ByteSlice {
                ptr: core::ptr::null(),
                len: 0,
            },
            elements: core::ptr::null(),
            element_count: 0,
            members: core::ptr::null(),
            member_count: 0,
        }
    }
}

#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct HttpJsonMember {
    pub key: ByteSlice,
    pub value: HttpJsonValue,
}

#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct HttpJsonOwnedValue {
    pub value: HttpJsonValue,
    pub owner: *mut c_void,
}

impl HttpJsonOwnedValue {
    pub const fn null() -> Self {
        Self {
            value: HttpJsonValue::null(),
            owner: core::ptr::null_mut(),
        }
    }
}

#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct HttpTraceValue {
    pub kind: u8,
    pub bool_value: u8,
    pub i64_value: i64,
    pub u64_value: u64,
    pub i128_high: u64,
    pub i128_low: u64,
    pub u128_high: u64,
    pub u128_low: u64,
    pub f64_value: f64,
    pub bytes: ByteSlice,
    pub elements: *const HttpTraceValue,
    pub element_count: usize,
    pub members: *const HttpTraceField,
    pub member_count: usize,
}

impl HttpTraceValue {
    pub const fn null() -> Self {
        Self {
            kind: HTTP_TRACE_VALUE_NULL,
            bool_value: 0,
            i64_value: 0,
            u64_value: 0,
            i128_high: 0,
            i128_low: 0,
            u128_high: 0,
            u128_low: 0,
            f64_value: 0.0,
            bytes: ByteSlice {
                ptr: core::ptr::null(),
                len: 0,
            },
            elements: core::ptr::null(),
            element_count: 0,
            members: core::ptr::null(),
            member_count: 0,
        }
    }
}

#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct HttpTraceField {
    pub name: ByteSlice,
    pub value: HttpTraceValue,
}

#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct HttpTraceRecord {
    pub record_id: u64,
    pub record_kind: u8,
    pub level: u8,
    pub unix_time_nanos: u64,
    pub monotonic_nanos: u64,
    pub elapsed_nanos: u64,
    pub thread_id: u64,
    pub thread_name: ByteSlice,
    pub target: ByteSlice,
    pub name: ByteSlice,
    pub module_path: ByteSlice,
    pub file: ByteSlice,
    pub line: u32,
    pub span_id: u64,
    pub parent_span_id: u64,
    pub follows_span_id: u64,
    pub fields: *const HttpTraceField,
    pub field_count: usize,
    pub current_spans: *const u64,
    pub current_span_count: usize,
}

impl HttpTraceRecord {
    pub const fn null() -> Self {
        Self {
            record_id: 0,
            record_kind: 0,
            level: 0,
            unix_time_nanos: 0,
            monotonic_nanos: 0,
            elapsed_nanos: 0,
            thread_id: 0,
            thread_name: ByteSlice {
                ptr: core::ptr::null(),
                len: 0,
            },
            target: ByteSlice {
                ptr: core::ptr::null(),
                len: 0,
            },
            name: ByteSlice {
                ptr: core::ptr::null(),
                len: 0,
            },
            module_path: ByteSlice {
                ptr: core::ptr::null(),
                len: 0,
            },
            file: ByteSlice {
                ptr: core::ptr::null(),
                len: 0,
            },
            line: 0,
            span_id: 0,
            parent_span_id: 0,
            follows_span_id: 0,
            fields: core::ptr::null(),
            field_count: 0,
            current_spans: core::ptr::null(),
            current_span_count: 0,
        }
    }
}

#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct HttpTraceOwnedRecord {
    pub record: HttpTraceRecord,
    pub owner: *mut c_void,
}

impl HttpTraceOwnedRecord {
    pub const fn null() -> Self {
        Self {
            record: HttpTraceRecord::null(),
            owner: core::ptr::null_mut(),
        }
    }
}

#[repr(C)]
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct HttpTraceConfig {
    pub filter: ByteSlice,
    pub env_var: ByteSlice,
    pub regex: u8,
    pub capacity: usize,
    pub overflow_policy: u8,
    pub capture_mask: u64,
    pub include_current_spans: u8,
    pub fmt_mode: u8,
    pub fmt_output: u8,
}

#[repr(C)]
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct HttpTraceState {
    pub installed: u8,
    pub running: u8,
    pub queued_records: usize,
    pub capacity: usize,
    pub overflow_policy: u8,
    pub fmt_mode: u8,
    pub fmt_output: u8,
    pub total_records: u64,
    pub dropped_records: u64,
    pub dropped_newest: u64,
    pub dropped_oldest: u64,
}

#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct HttpTraceEmitEvent {
    pub level: u8,
    pub target: ByteSlice,
    pub name: ByteSlice,
    pub parent_span_id: u64,
    pub fields: *const HttpTraceField,
    pub field_count: usize,
}

#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct HttpTraceEmitSpan {
    pub level: u8,
    pub target: ByteSlice,
    pub name: ByteSlice,
    pub parent_span_id: u64,
    pub follows_span_id: u64,
    pub fields: *const HttpTraceField,
    pub field_count: usize,
}

#[repr(C)]
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct HttpAbiInfo {
    pub abi_version: u32,
    pub feature_flags: u64,
    pub byte_slice_size: usize,
    pub owned_buffer_size: usize,
    pub request_event_size: usize,
    pub response_size: usize,
    pub route_spec_size: usize,
    pub stream_chunk_size: usize,
    pub websocket_message_size: usize,
    pub client_request_size: usize,
    pub completion_size: usize,
    pub json_value_size: usize,
    pub json_member_size: usize,
    pub json_owned_value_size: usize,
    pub trace_value_size: usize,
    pub trace_field_size: usize,
    pub trace_record_size: usize,
    pub trace_owned_record_size: usize,
    pub trace_config_size: usize,
    pub trace_state_size: usize,
    pub trace_emit_event_size: usize,
    pub trace_emit_span_size: usize,
}

#[repr(C)]
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct HttpRouteParam {
    pub name: ByteSlice,
    pub value: ByteSlice,
}

#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct HttpRequestEvent {
    pub request_id: u64,
    pub method: ByteSlice,
    pub uri: ByteSlice,
    pub query_string: ByteSlice,
    pub protocol: ByteSlice,
    pub remote_addr: ByteSlice,
    pub server_name: ByteSlice,
    pub server_port: u16,
    pub scheme: u8,
    pub route_table_version: u64,
    pub route_id: u64,
    pub handler_id: u64,
    pub trace_span_id: u64,
    pub route_params: *const HttpRouteParam,
    pub route_param_count: usize,
    pub headers: *const HttpHeader,
    pub header_count: usize,
    pub body_kind: u8,
    pub body_stream_id: u64,
    pub body: OwnedBuffer,
    pub json: HttpJsonOwnedValue,
}

#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct HttpResponse {
    pub status: u16,
    pub headers: *const HttpHeader,
    pub header_count: usize,
    pub body_kind: u8,
    pub body_stream_id: u64,
    pub body: ByteSlice,
    pub json: HttpJsonValue,
}

#[repr(C)]
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct HttpStreamChunk {
    pub stream_id: u64,
    pub operation_id: u64,
    pub chunk_kind: u8,
    pub data: OwnedBuffer,
    pub error: HttpError,
}

#[repr(C)]
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct HttpWebSocketMessage {
    pub websocket_id: u64,
    pub message_kind: u8,
    pub data: OwnedBuffer,
    pub error: HttpError,
}

#[repr(C)]
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct HttpRouteSpec {
    pub route_id: u64,
    pub name: ByteSlice,
    pub handler_id: u64,
    pub methods: *const ByteSlice,
    pub method_count: usize,
    pub path_pattern: ByteSlice,
    pub host_pattern: ByteSlice,
    pub priority: i32,
}

#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct HttpClientRequest {
    pub method: ByteSlice,
    pub url: ByteSlice,
    pub headers: *const HttpHeader,
    pub header_count: usize,
    pub body_kind: u8,
    pub body_stream_id: u64,
    pub body: ByteSlice,
    pub json: HttpJsonValue,
    pub response_body_mode: u8,
    pub timeout_ms: u64,
}

#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct HttpCompletion {
    pub operation_id: u64,
    pub completion_kind: u8,
    pub status: u16,
    pub headers: *const HttpHeader,
    pub header_count: usize,
    pub body_kind: u8,
    pub body_stream_id: u64,
    pub body: OwnedBuffer,
    pub json: HttpJsonOwnedValue,
    pub error: HttpError,
}

#[repr(C)]
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct HttpServerConfig {
    pub bind_addr: ByteSlice,
    pub tls_cert_path: ByteSlice,
    pub tls_key_path: ByteSlice,
    pub request_timeout_ms: u64,
    pub max_body_bytes: usize,
    pub stream_request_bodies: u8,
    pub enable_http3: u8,
}

#[repr(C)]
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct HttpServerState {
    pub running: u8,
    pub route_table_version: u64,
    pub queued_requests: usize,
    pub active_requests: usize,
    pub total_requests: u64,
    pub total_responses: u64,
    pub total_not_found: u64,
    pub total_method_not_allowed: u64,
}
