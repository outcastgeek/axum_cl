use bytes::Buf;
use core::ffi::c_void;
use core::mem::size_of;
use core::slice;
use std::collections::{HashMap, HashSet, VecDeque};
use std::fs;
use std::io;
use std::net::SocketAddr;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Condvar, Mutex, OnceLock, RwLock};
use std::time::{Duration, Instant};

use axum::Router;
use axum::body::{Body, Bytes, to_bytes};
use axum::extract::FromRequestParts;
use axum::extract::State;
use axum::extract::ws::{Message as WebSocketAxumMessage, WebSocket, WebSocketUpgrade};
use axum::http::header::{HeaderName, HeaderValue};
use axum::http::request::Parts;
use axum::http::{Request, Response, StatusCode};
use axum::routing::any;
use axum_server::tls_rustls::RustlsConfig;
use futures_util::{SinkExt, StreamExt, stream};
use rustls::pki_types::{CertificateDer, PrivateKeyDer};
use serde_json::{Map as JsonMap, Number as JsonNumber, Value as JsonValue};
use tokio::net::TcpListener;
use tokio::runtime::{Builder, Runtime};
use tokio::sync::{mpsc, oneshot};

mod abi;
mod trace_bridge;
pub use abi::*;

#[derive(Clone, Debug, Eq, Hash, PartialEq)]
struct RouteEntry {
    route_id: u64,
    name: Vec<u8>,
    handler_id: u64,
    methods: Vec<Vec<u8>>,
    path_pattern: Vec<u8>,
    host_pattern: Vec<u8>,
    priority: i32,
}

#[derive(Clone, Debug, Default, Eq, PartialEq)]
struct RouteTable {
    version: u64,
    routes: Vec<RouteEntry>,
}

#[derive(Debug)]
struct RequestRecord {
    request_id: u64,
    method: Vec<u8>,
    uri: Vec<u8>,
    query_string: Vec<u8>,
    protocol: Vec<u8>,
    remote_addr: Vec<u8>,
    server_name: Vec<u8>,
    server_port: u16,
    scheme: u8,
    route_table_version: u64,
    route_id: u64,
    handler_id: u64,
    trace_span_id: u64,
    route_params: Vec<(Vec<u8>, Vec<u8>)>,
    headers: Vec<(Vec<u8>, Vec<u8>)>,
    body_kind: u8,
    body_stream_id: u64,
    body: Vec<u8>,
    json: Option<JsonValue>,
}

#[derive(Clone, Debug, PartialEq)]
enum ResponseBodyData {
    Buffered(Vec<u8>),
    Stream(u64),
    Structured { body_kind: u8, value: JsonValue },
}

#[derive(Debug)]
struct ResponseData {
    status: u16,
    headers: Vec<(Vec<u8>, Vec<u8>)>,
    body: ResponseBodyData,
}

#[derive(Debug)]
struct EventAllocation {
    buffers: Vec<Box<[u8]>>,
    body: Box<[u8]>,
    headers: Vec<HttpHeader>,
    route_params: Vec<HttpRouteParam>,
    json: JsonFfiAllocation,
}

#[derive(Debug)]
struct ServerInner {
    route_table: RwLock<RouteTable>,
    request_queue: Mutex<VecDeque<RequestRecord>>,
    request_available: Condvar,
    responders: Mutex<HashMap<u64, oneshot::Sender<ResponseData>>>,
    next_request_id: AtomicU64,
    running: AtomicBool,
    total_requests: AtomicU64,
    total_responses: AtomicU64,
    total_not_found: AtomicU64,
    total_method_not_allowed: AtomicU64,
}

impl Default for ServerInner {
    fn default() -> Self {
        Self {
            route_table: RwLock::new(RouteTable::default()),
            request_queue: Mutex::new(VecDeque::new()),
            request_available: Condvar::new(),
            responders: Mutex::new(HashMap::new()),
            next_request_id: AtomicU64::new(1),
            running: AtomicBool::new(false),
            total_requests: AtomicU64::new(0),
            total_responses: AtomicU64::new(0),
            total_not_found: AtomicU64::new(0),
            total_method_not_allowed: AtomicU64::new(0),
        }
    }
}

pub struct HttpServer {
    inner: Arc<ServerInner>,
    runtime: Runtime,
    shutdown: Mutex<Vec<oneshot::Sender<()>>>,
}

impl HttpServer {
    fn new() -> Result<Self, i32> {
        ensure_rustls_crypto_provider();

        let runtime = Builder::new_multi_thread()
            .enable_all()
            .build()
            .map_err(|_| HTTP_ERROR_RUNTIME)?;

        tracing::info!(target: "http_lisp.server", "http.server.new");

        Ok(Self {
            inner: Arc::new(ServerInner::default()),
            runtime,
            shutdown: Mutex::new(Vec::new()),
        })
    }
}

#[derive(Debug)]
struct CompletionRecord {
    operation_id: u64,
    completion_kind: u8,
    status: u16,
    headers: Vec<(Vec<u8>, Vec<u8>)>,
    body_kind: u8,
    body_stream_id: u64,
    body: Vec<u8>,
    json: Option<JsonValue>,
    error_code: i32,
    error_message: Vec<u8>,
}

#[derive(Debug)]
struct CompletionAllocation {
    buffers: Vec<Box<[u8]>>,
    body: Box<[u8]>,
    error_message: Box<[u8]>,
    headers: Vec<HttpHeader>,
    json: JsonFfiAllocation,
}

#[derive(Debug, Default)]
struct ClientInner {
    completion_queue: Mutex<VecDeque<CompletionRecord>>,
    completion_available: Condvar,
    next_operation_id: AtomicU64,
}

pub struct HttpClient {
    inner: Arc<ClientInner>,
    runtime: Runtime,
    client: reqwest::Client,
}

impl HttpClient {
    fn new() -> Result<Self, i32> {
        ensure_rustls_crypto_provider();

        let runtime = Builder::new_multi_thread()
            .enable_all()
            .build()
            .map_err(|_| HTTP_ERROR_RUNTIME)?;
        let client = reqwest::Client::builder()
            .http2_keep_alive_interval(Duration::from_secs(30))
            .build()
            .map_err(|_| HTTP_ERROR_RUNTIME)?;

        tracing::info!(target: "http_lisp.client", "http.client.new");

        Ok(Self {
            inner: Arc::new(ClientInner {
                completion_queue: Mutex::new(VecDeque::new()),
                completion_available: Condvar::new(),
                next_operation_id: AtomicU64::new(1),
            }),
            runtime,
            client,
        })
    }
}

#[derive(Debug)]
struct StreamChunkRecord {
    stream_id: u64,
    operation_id: u64,
    chunk_kind: u8,
    data: Vec<u8>,
    error_code: i32,
    error_message: Vec<u8>,
}

#[derive(Debug, Default)]
struct StreamInner {
    queue: Mutex<VecDeque<StreamChunkRecord>>,
    available: Condvar,
}

#[derive(Debug)]
struct StreamChunkAllocation {
    data: Box<[u8]>,
    error_message: Box<[u8]>,
}

#[derive(Debug)]
struct WebSocketMessageRecord {
    websocket_id: u64,
    message_kind: u8,
    data: Vec<u8>,
    error_code: i32,
    error_message: Vec<u8>,
}

#[derive(Debug)]
struct WebSocketMessageAllocation {
    data: Box<[u8]>,
    error_message: Box<[u8]>,
}

#[derive(Debug)]
struct WebSocketOutgoingMessage {
    message_kind: u8,
    data: Vec<u8>,
}

#[derive(Debug)]
struct WebSocketInner {
    queue: Mutex<VecDeque<WebSocketMessageRecord>>,
    available: Condvar,
    outgoing: mpsc::UnboundedSender<WebSocketOutgoingMessage>,
}

#[derive(Debug, Default)]
struct JsonFfiAllocation {
    strings: Vec<Box<[u8]>>,
    arrays: Vec<Box<[HttpJsonValue]>>,
    objects: Vec<Box<[HttpJsonMember]>>,
}

static STREAMS: OnceLock<Mutex<HashMap<u64, Arc<StreamInner>>>> = OnceLock::new();
static WEBSOCKETS: OnceLock<Mutex<HashMap<u64, Arc<WebSocketInner>>>> = OnceLock::new();
static RUSTLS_CRYPTO_PROVIDER: OnceLock<()> = OnceLock::new();
static NEXT_STREAM_ID: AtomicU64 = AtomicU64::new(1);
static NEXT_WEBSOCKET_ID: AtomicU64 = AtomicU64::new(1);

fn ensure_rustls_crypto_provider() {
    let _ = RUSTLS_CRYPTO_PROVIDER.get_or_init(|| {
        if rustls::crypto::CryptoProvider::get_default().is_none() {
            let _ = rustls::crypto::ring::default_provider().install_default();
        }
    });
}

fn streams() -> &'static Mutex<HashMap<u64, Arc<StreamInner>>> {
    STREAMS.get_or_init(|| Mutex::new(HashMap::new()))
}

fn websockets() -> &'static Mutex<HashMap<u64, Arc<WebSocketInner>>> {
    WEBSOCKETS.get_or_init(|| Mutex::new(HashMap::new()))
}

fn get_stream(stream_id: u64) -> Result<Arc<StreamInner>, i32> {
    let streams = streams().lock().map_err(|_| HTTP_ERROR_LOCK_POISONED)?;
    streams
        .get(&stream_id)
        .cloned()
        .ok_or(HTTP_ERROR_INVALID_ARGUMENT)
}

fn queue_stream_chunk(stream_id: u64, record: StreamChunkRecord) -> i32 {
    tracing::trace!(target: "http_lisp.stream", stream_id, chunk_kind = record.chunk_kind, operation_id = record.operation_id, "http.stream.chunk.queue");
    let stream = match get_stream(stream_id) {
        Ok(stream) => stream,
        Err(code) => return code,
    };
    let mut queue = match stream.queue.lock() {
        Ok(queue) => queue,
        Err(_) => return HTTP_ERROR_LOCK_POISONED,
    };
    queue.push_back(record);
    stream.available.notify_one();
    HTTP_SUCCESS
}

fn create_stream() -> Result<u64, i32> {
    let stream_id = NEXT_STREAM_ID.fetch_add(1, Ordering::Relaxed);
    let stream = Arc::new(StreamInner::default());
    let mut streams = streams().lock().map_err(|_| HTTP_ERROR_LOCK_POISONED)?;
    streams.insert(stream_id, stream);
    tracing::debug!(target: "http_lisp.stream", stream_id, "http.stream.created");
    Ok(stream_id)
}

fn get_websocket(websocket_id: u64) -> Result<Arc<WebSocketInner>, i32> {
    let websockets = websockets().lock().map_err(|_| HTTP_ERROR_LOCK_POISONED)?;
    websockets
        .get(&websocket_id)
        .cloned()
        .ok_or(HTTP_ERROR_INVALID_ARGUMENT)
}

fn create_websocket() -> Result<(u64, mpsc::UnboundedReceiver<WebSocketOutgoingMessage>), i32> {
    let websocket_id = NEXT_WEBSOCKET_ID.fetch_add(1, Ordering::Relaxed);
    let (outgoing, incoming_outgoing) = mpsc::unbounded_channel();
    let websocket = Arc::new(WebSocketInner {
        queue: Mutex::new(VecDeque::new()),
        available: Condvar::new(),
        outgoing,
    });
    let mut websockets = websockets().lock().map_err(|_| HTTP_ERROR_LOCK_POISONED)?;
    websockets.insert(websocket_id, websocket);
    Ok((websocket_id, incoming_outgoing))
}

fn queue_websocket_message(websocket_id: u64, record: WebSocketMessageRecord) -> i32 {
    tracing::trace!(target: "http_lisp.websocket", websocket_id, message_kind = record.message_kind, "http.websocket.message.queue");
    let websocket = match get_websocket(websocket_id) {
        Ok(websocket) => websocket,
        Err(code) => return code,
    };
    let mut queue = match websocket.queue.lock() {
        Ok(queue) => queue,
        Err(_) => return HTTP_ERROR_LOCK_POISONED,
    };
    queue.push_back(record);
    websocket.available.notify_one();
    HTTP_SUCCESS
}

fn remove_websocket(websocket_id: u64) {
    if let Ok(mut websockets) = websockets().lock() {
        websockets.remove(&websocket_id);
    }
}

fn websocket_message_from_axum(
    websocket_id: u64,
    message: WebSocketAxumMessage,
) -> WebSocketMessageRecord {
    match message {
        WebSocketAxumMessage::Text(text) => WebSocketMessageRecord {
            websocket_id,
            message_kind: HTTP_WEBSOCKET_MESSAGE_TEXT,
            data: text.as_str().as_bytes().to_vec(),
            error_code: HTTP_SUCCESS,
            error_message: Vec::new(),
        },
        WebSocketAxumMessage::Binary(bytes) => WebSocketMessageRecord {
            websocket_id,
            message_kind: HTTP_WEBSOCKET_MESSAGE_BINARY,
            data: bytes.to_vec(),
            error_code: HTTP_SUCCESS,
            error_message: Vec::new(),
        },
        WebSocketAxumMessage::Ping(bytes) => WebSocketMessageRecord {
            websocket_id,
            message_kind: HTTP_WEBSOCKET_MESSAGE_PING,
            data: bytes.to_vec(),
            error_code: HTTP_SUCCESS,
            error_message: Vec::new(),
        },
        WebSocketAxumMessage::Pong(bytes) => WebSocketMessageRecord {
            websocket_id,
            message_kind: HTTP_WEBSOCKET_MESSAGE_PONG,
            data: bytes.to_vec(),
            error_code: HTTP_SUCCESS,
            error_message: Vec::new(),
        },
        WebSocketAxumMessage::Close(close) => WebSocketMessageRecord {
            websocket_id,
            message_kind: HTTP_WEBSOCKET_MESSAGE_CLOSE,
            data: close
                .map(|frame| frame.reason.as_str().as_bytes().to_vec())
                .unwrap_or_default(),
            error_code: HTTP_SUCCESS,
            error_message: Vec::new(),
        },
    }
}

fn websocket_message_to_axum(
    message: WebSocketOutgoingMessage,
) -> Result<WebSocketAxumMessage, i32> {
    match message.message_kind {
        HTTP_WEBSOCKET_MESSAGE_TEXT => {
            let text = String::from_utf8(message.data).map_err(|_| HTTP_ERROR_INVALID_ARGUMENT)?;
            Ok(WebSocketAxumMessage::Text(text.into()))
        }
        HTTP_WEBSOCKET_MESSAGE_BINARY => Ok(WebSocketAxumMessage::Binary(message.data.into())),
        HTTP_WEBSOCKET_MESSAGE_PING => Ok(WebSocketAxumMessage::Ping(message.data.into())),
        HTTP_WEBSOCKET_MESSAGE_PONG => Ok(WebSocketAxumMessage::Pong(message.data.into())),
        HTTP_WEBSOCKET_MESSAGE_CLOSE => Ok(WebSocketAxumMessage::Close(None)),
        _ => Err(HTTP_ERROR_INVALID_ARGUMENT),
    }
}

async fn run_websocket(
    websocket_id: u64,
    socket: WebSocket,
    mut outgoing: mpsc::UnboundedReceiver<WebSocketOutgoingMessage>,
) {
    let (mut sender, mut receiver) = socket.split();
    loop {
        tokio::select! {
            outbound = outgoing.recv() => {
                let Some(outbound) = outbound else { break; };
                let is_close = outbound.message_kind == HTTP_WEBSOCKET_MESSAGE_CLOSE;
                let message = match websocket_message_to_axum(outbound) {
                    Ok(message) => message,
                    Err(code) => {
                        let _code = queue_websocket_message(websocket_id, WebSocketMessageRecord {
                            websocket_id,
                            message_kind: HTTP_WEBSOCKET_MESSAGE_ERROR,
                            data: Vec::new(),
                            error_code: code,
                            error_message: b"invalid websocket outbound message".to_vec(),
                        });
                        continue;
                    }
                };
                if sender.send(message).await.is_err() {
                    break;
                }
                if is_close {
                    break;
                }
            }
            inbound = receiver.next() => {
                match inbound {
                    Some(Ok(message)) => {
                        let is_close = matches!(message, WebSocketAxumMessage::Close(_));
                        let _code = queue_websocket_message(
                            websocket_id,
                            websocket_message_from_axum(websocket_id, message),
                        );
                        if is_close {
                            break;
                        }
                    }
                    Some(Err(error)) => {
                        let _code = queue_websocket_message(websocket_id, WebSocketMessageRecord {
                            websocket_id,
                            message_kind: HTTP_WEBSOCKET_MESSAGE_ERROR,
                            data: Vec::new(),
                            error_code: HTTP_ERROR_RUNTIME,
                            error_message: error.to_string().into_bytes(),
                        });
                        break;
                    }
                    None => break,
                }
            }
        }
    }
    let _code = queue_websocket_message(
        websocket_id,
        WebSocketMessageRecord {
            websocket_id,
            message_kind: HTTP_WEBSOCKET_MESSAGE_CLOSE,
            data: Vec::new(),
            error_code: HTTP_SUCCESS,
            error_message: Vec::new(),
        },
    );
}

fn wait_stream_body_record(stream_id: u64) -> Option<Result<Bytes, io::Error>> {
    let stream = match get_stream(stream_id) {
        Ok(stream) => stream,
        Err(_) => {
            return Some(Err(io::Error::new(
                io::ErrorKind::NotFound,
                "stream not found",
            )));
        }
    };
    let mut queue = match stream.queue.lock() {
        Ok(queue) => queue,
        Err(_) => return Some(Err(io::Error::other("stream lock poisoned"))),
    };
    while queue.is_empty() {
        queue = match stream.available.wait(queue) {
            Ok(queue) => queue,
            Err(_) => return Some(Err(io::Error::other("stream lock poisoned"))),
        };
    }
    let record = queue.pop_front()?;
    drop(queue);

    match record.chunk_kind {
        HTTP_STREAM_CHUNK_DATA => Some(Ok(Bytes::from(record.data))),
        HTTP_STREAM_CHUNK_END | HTTP_STREAM_CHUNK_CANCELLED => {
            if let Ok(mut streams) = streams().lock() {
                streams.remove(&stream_id);
            }
            None
        }
        HTTP_STREAM_CHUNK_ERROR => Some(Err(io::Error::other(
            String::from_utf8_lossy(&record.error_message).into_owned(),
        ))),
        _ => Some(Err(io::Error::other("unknown stream chunk kind"))),
    }
}

impl HttpAbiInfo {
    fn current() -> Self {
        Self {
            abi_version: HTTP_ABI_VERSION,
            feature_flags: HTTP_FEATURE_FLAGS,
            byte_slice_size: size_of::<ByteSlice>(),
            owned_buffer_size: size_of::<OwnedBuffer>(),
            request_event_size: size_of::<HttpRequestEvent>(),
            response_size: size_of::<HttpResponse>(),
            route_spec_size: size_of::<HttpRouteSpec>(),
            stream_chunk_size: size_of::<HttpStreamChunk>(),
            websocket_message_size: size_of::<HttpWebSocketMessage>(),
            client_request_size: size_of::<HttpClientRequest>(),
            completion_size: size_of::<HttpCompletion>(),
            json_value_size: size_of::<HttpJsonValue>(),
            json_member_size: size_of::<HttpJsonMember>(),
            json_owned_value_size: size_of::<HttpJsonOwnedValue>(),
            trace_value_size: size_of::<HttpTraceValue>(),
            trace_field_size: size_of::<HttpTraceField>(),
            trace_record_size: size_of::<HttpTraceRecord>(),
            trace_owned_record_size: size_of::<HttpTraceOwnedRecord>(),
            trace_config_size: size_of::<HttpTraceConfig>(),
            trace_state_size: size_of::<HttpTraceState>(),
            trace_emit_event_size: size_of::<HttpTraceEmitEvent>(),
            trace_emit_span_size: size_of::<HttpTraceEmitSpan>(),
        }
    }
}

unsafe fn copy_byte_slice(input: ByteSlice) -> Result<Vec<u8>, i32> {
    if input.len == 0 {
        return Ok(Vec::new());
    }

    if input.ptr.is_null() {
        return Err(HTTP_ERROR_INVALID_ARGUMENT);
    }

    let bytes = unsafe { slice::from_raw_parts(input.ptr, input.len) };
    Ok(bytes.to_vec())
}

const JSON_MAX_DEPTH: usize = 128;
const JSON_MAX_COLLECTION_ITEMS: usize = 100_000;

fn json_push_bytes(allocation: &mut JsonFfiAllocation, data: Vec<u8>) -> ByteSlice {
    if data.is_empty() {
        return ByteSlice {
            ptr: core::ptr::null(),
            len: 0,
        };
    }

    let boxed = data.into_boxed_slice();
    let slice = ByteSlice {
        ptr: boxed.as_ptr(),
        len: boxed.len(),
    };
    allocation.strings.push(boxed);
    slice
}

fn json_value_to_ffi(
    value: &JsonValue,
    allocation: &mut JsonFfiAllocation,
    depth: usize,
) -> Result<HttpJsonValue, i32> {
    if depth > JSON_MAX_DEPTH {
        return Err(HTTP_ERROR_INVALID_ARGUMENT);
    }

    let ffi_value = match value {
        JsonValue::Null => HttpJsonValue::null(),
        JsonValue::Bool(bool_value) => HttpJsonValue {
            kind: HTTP_JSON_BOOL,
            bool_value: u8::from(*bool_value),
            ..HttpJsonValue::null()
        },
        JsonValue::Number(number) => {
            if let Some(i64_value) = number.as_i64() {
                HttpJsonValue {
                    kind: HTTP_JSON_I64,
                    i64_value,
                    ..HttpJsonValue::null()
                }
            } else if let Some(u64_value) = number.as_u64() {
                HttpJsonValue {
                    kind: HTTP_JSON_U64,
                    u64_value,
                    ..HttpJsonValue::null()
                }
            } else if let Some(f64_value) = number.as_f64() {
                HttpJsonValue {
                    kind: HTTP_JSON_F64,
                    f64_value,
                    ..HttpJsonValue::null()
                }
            } else {
                HttpJsonValue::null()
            }
        }
        JsonValue::String(string) => HttpJsonValue {
            kind: HTTP_JSON_STRING,
            string_value: json_push_bytes(allocation, string.as_bytes().to_vec()),
            ..HttpJsonValue::null()
        },
        JsonValue::Array(values) => {
            if values.len() > JSON_MAX_COLLECTION_ITEMS {
                return Err(HTTP_ERROR_INVALID_ARGUMENT);
            }
            let mut elements = Vec::with_capacity(values.len());
            for element in values {
                elements.push(json_value_to_ffi(element, allocation, depth + 1)?);
            }
            let boxed = elements.into_boxed_slice();
            let pointer = boxed.as_ptr();
            let count = boxed.len();
            allocation.arrays.push(boxed);
            HttpJsonValue {
                kind: HTTP_JSON_ARRAY,
                elements: pointer,
                element_count: count,
                ..HttpJsonValue::null()
            }
        }
        JsonValue::Object(object) => {
            if object.len() > JSON_MAX_COLLECTION_ITEMS {
                return Err(HTTP_ERROR_INVALID_ARGUMENT);
            }
            let mut members = Vec::with_capacity(object.len());
            for (key, member_value) in object {
                members.push(HttpJsonMember {
                    key: json_push_bytes(allocation, key.as_bytes().to_vec()),
                    value: json_value_to_ffi(member_value, allocation, depth + 1)?,
                });
            }
            let boxed = members.into_boxed_slice();
            let pointer = boxed.as_ptr();
            let count = boxed.len();
            allocation.objects.push(boxed);
            HttpJsonValue {
                kind: HTTP_JSON_OBJECT,
                members: pointer,
                member_count: count,
                ..HttpJsonValue::null()
            }
        }
    };

    Ok(ffi_value)
}

unsafe fn json_value_from_ffi(value: &HttpJsonValue, depth: usize) -> Result<JsonValue, i32> {
    if depth > JSON_MAX_DEPTH {
        return Err(HTTP_ERROR_INVALID_ARGUMENT);
    }

    match value.kind {
        HTTP_JSON_NULL => Ok(JsonValue::Null),
        HTTP_JSON_BOOL => Ok(JsonValue::Bool(value.bool_value != 0)),
        HTTP_JSON_I64 => Ok(JsonValue::Number(JsonNumber::from(value.i64_value))),
        HTTP_JSON_U64 => Ok(JsonValue::Number(JsonNumber::from(value.u64_value))),
        HTTP_JSON_F64 => JsonNumber::from_f64(value.f64_value)
            .map(JsonValue::Number)
            .ok_or(HTTP_ERROR_INVALID_ARGUMENT),
        HTTP_JSON_STRING => {
            let bytes = unsafe { copy_byte_slice(value.string_value) }?;
            let string = String::from_utf8(bytes).map_err(|_| HTTP_ERROR_INVALID_ARGUMENT)?;
            Ok(JsonValue::String(string))
        }
        HTTP_JSON_ARRAY => {
            if value.element_count > JSON_MAX_COLLECTION_ITEMS {
                return Err(HTTP_ERROR_INVALID_ARGUMENT);
            }
            let elements = if value.element_count == 0 {
                &[]
            } else {
                if value.elements.is_null() {
                    return Err(HTTP_ERROR_INVALID_ARGUMENT);
                }
                unsafe { slice::from_raw_parts(value.elements, value.element_count) }
            };
            let mut result = Vec::with_capacity(elements.len());
            for element in elements {
                result.push(unsafe { json_value_from_ffi(element, depth + 1) }?);
            }
            Ok(JsonValue::Array(result))
        }
        HTTP_JSON_OBJECT => {
            if value.member_count > JSON_MAX_COLLECTION_ITEMS {
                return Err(HTTP_ERROR_INVALID_ARGUMENT);
            }
            let members = if value.member_count == 0 {
                &[]
            } else {
                if value.members.is_null() {
                    return Err(HTTP_ERROR_INVALID_ARGUMENT);
                }
                unsafe { slice::from_raw_parts(value.members, value.member_count) }
            };
            let mut result = JsonMap::new();
            for member in members {
                let key_bytes = unsafe { copy_byte_slice(member.key) }?;
                let key = String::from_utf8(key_bytes).map_err(|_| HTTP_ERROR_INVALID_ARGUMENT)?;
                let member_value = unsafe { json_value_from_ffi(&member.value, depth + 1) }?;
                result.insert(key, member_value);
            }
            Ok(JsonValue::Object(result))
        }
        _ => Err(HTTP_ERROR_INVALID_ARGUMENT),
    }
}

fn structured_body_kind_from_content_type(value: &[u8]) -> Option<u8> {
    let Ok(content_type) = std::str::from_utf8(value) else {
        return None;
    };
    let media_type = content_type
        .split(';')
        .next()
        .unwrap_or_default()
        .trim()
        .to_ascii_lowercase();

    match media_type.as_str() {
        "application/json" => Some(HTTP_BODY_JSON),
        "application/cbor" => Some(HTTP_BODY_CBOR),
        "application/msgpack" | "application/x-msgpack" | "application/vnd.msgpack" => {
            Some(HTTP_BODY_MESSAGEPACK)
        }
        "application/jsonl"
        | "application/json-lines"
        | "application/x-jsonl"
        | "application/x-jsonlines" => Some(HTTP_BODY_JSONL),
        "application/x-ndjson" | "application/ndjson" => Some(HTTP_BODY_NDJSON),
        _ if media_type.starts_with("application/") && media_type.ends_with("+json") => {
            Some(HTTP_BODY_JSON)
        }
        _ => None,
    }
}

fn structured_body_kind_from_headers(headers: &[(Vec<u8>, Vec<u8>)]) -> Option<u8> {
    headers.iter().find_map(|(name, value)| {
        if name.eq_ignore_ascii_case(b"content-type") {
            structured_body_kind_from_content_type(value)
        } else {
            None
        }
    })
}

fn has_content_type_header(headers: &[(Vec<u8>, Vec<u8>)]) -> bool {
    headers
        .iter()
        .any(|(name, _)| name.eq_ignore_ascii_case(b"content-type"))
}

fn content_type_for_body_kind(body_kind: u8) -> Option<&'static str> {
    match body_kind {
        HTTP_BODY_JSON => Some("application/json"),
        HTTP_BODY_CBOR => Some("application/cbor"),
        HTTP_BODY_MESSAGEPACK => Some("application/msgpack"),
        HTTP_BODY_JSONL => Some("application/jsonl"),
        HTTP_BODY_NDJSON => Some("application/x-ndjson"),
        _ => None,
    }
}

fn structured_body_label(body_kind: u8) -> &'static str {
    match body_kind {
        HTTP_BODY_JSON => "json",
        HTTP_BODY_CBOR => "cbor",
        HTTP_BODY_MESSAGEPACK => "messagepack",
        HTTP_BODY_JSONL => "jsonl",
        HTTP_BODY_NDJSON => "ndjson",
        _ => "structured",
    }
}

fn parse_json_lines(bytes: &[u8]) -> Result<JsonValue, i32> {
    let text = std::str::from_utf8(bytes).map_err(|_| HTTP_ERROR_INVALID_ARGUMENT)?;
    let mut records = Vec::new();
    for line in text.lines() {
        let line = line.strip_suffix('\r').unwrap_or(line);
        if line.trim().is_empty() {
            continue;
        }
        let value =
            serde_json::from_str::<JsonValue>(line).map_err(|_| HTTP_ERROR_INVALID_ARGUMENT)?;
        records.push(value);
    }
    Ok(JsonValue::Array(records))
}

fn serialize_json_lines(value: &JsonValue) -> Result<Vec<u8>, i32> {
    let JsonValue::Array(records) = value else {
        return Err(HTTP_ERROR_INVALID_ARGUMENT);
    };
    let mut output = Vec::new();
    for record in records {
        let mut bytes = serde_json::to_vec(record).map_err(|_| HTTP_ERROR_INVALID_ARGUMENT)?;
        output.append(&mut bytes);
        output.push(b'\n');
    }
    Ok(output)
}

fn parse_structured_body(body_kind: u8, bytes: &[u8]) -> Result<JsonValue, i32> {
    match body_kind {
        HTTP_BODY_JSON => serde_json::from_slice(bytes).map_err(|_| HTTP_ERROR_INVALID_ARGUMENT),
        HTTP_BODY_CBOR => serde_cbor::from_slice(bytes).map_err(|_| HTTP_ERROR_INVALID_ARGUMENT),
        HTTP_BODY_MESSAGEPACK => {
            rmp_serde::from_slice(bytes).map_err(|_| HTTP_ERROR_INVALID_ARGUMENT)
        }
        HTTP_BODY_JSONL | HTTP_BODY_NDJSON => parse_json_lines(bytes),
        _ => Err(HTTP_ERROR_INVALID_ARGUMENT),
    }
}

fn serialize_structured_body(body_kind: u8, value: &JsonValue) -> Result<Vec<u8>, i32> {
    match body_kind {
        HTTP_BODY_JSON => serde_json::to_vec(value).map_err(|_| HTTP_ERROR_INVALID_ARGUMENT),
        HTTP_BODY_CBOR => serde_cbor::to_vec(value).map_err(|_| HTTP_ERROR_INVALID_ARGUMENT),
        HTTP_BODY_MESSAGEPACK => rmp_serde::to_vec(value).map_err(|_| HTTP_ERROR_INVALID_ARGUMENT),
        HTTP_BODY_JSONL | HTTP_BODY_NDJSON => serialize_json_lines(value),
        _ => Err(HTTP_ERROR_INVALID_ARGUMENT),
    }
}

unsafe fn copy_methods(ptr: *const ByteSlice, count: usize) -> Result<Vec<Vec<u8>>, i32> {
    if count == 0 {
        return Err(HTTP_ERROR_INVALID_ARGUMENT);
    }

    if ptr.is_null() {
        return Err(HTTP_ERROR_INVALID_ARGUMENT);
    }

    let method_slices = unsafe { slice::from_raw_parts(ptr, count) };
    let mut methods = Vec::with_capacity(count);
    for method in method_slices {
        let copied = unsafe { copy_byte_slice(*method) }?;
        if copied.is_empty() {
            return Err(HTTP_ERROR_INVALID_ARGUMENT);
        }
        methods.push(copied);
    }

    Ok(methods)
}

unsafe fn copy_route_specs(
    routes: *const HttpRouteSpec,
    route_count: usize,
) -> Result<Vec<RouteEntry>, i32> {
    if route_count == 0 {
        return Ok(Vec::new());
    }

    if routes.is_null() {
        return Err(HTTP_ERROR_NULL_POINTER);
    }

    let specs = unsafe { slice::from_raw_parts(routes, route_count) };
    let mut entries = Vec::with_capacity(route_count);
    let mut names = HashSet::with_capacity(route_count);
    let mut signatures = HashSet::new();

    for spec in specs {
        if spec.route_id == 0 || spec.handler_id == 0 {
            return Err(HTTP_ERROR_INVALID_ARGUMENT);
        }

        let name = unsafe { copy_byte_slice(spec.name) }?;
        let path_pattern = unsafe { copy_byte_slice(spec.path_pattern) }?;
        let host_pattern = unsafe { copy_byte_slice(spec.host_pattern) }?;
        let methods = unsafe { copy_methods(spec.methods, spec.method_count) }?;

        if name.is_empty() || path_pattern.is_empty() {
            return Err(HTTP_ERROR_INVALID_ARGUMENT);
        }

        if !names.insert(name.clone()) {
            return Err(HTTP_ERROR_DUPLICATE_ROUTE_NAME);
        }

        for method in &methods {
            let signature = (
                method.clone(),
                host_pattern.clone(),
                path_pattern.clone(),
                spec.priority,
            );
            if !signatures.insert(signature) {
                return Err(HTTP_ERROR_DUPLICATE_ROUTE);
            }
        }

        entries.push(RouteEntry {
            route_id: spec.route_id,
            name,
            handler_id: spec.handler_id,
            methods,
            path_pattern,
            host_pattern,
            priority: spec.priority,
        });
    }

    Ok(entries)
}

fn split_path(path: &[u8]) -> Vec<&[u8]> {
    path.split(|byte| *byte == b'/')
        .filter(|segment| !segment.is_empty())
        .collect()
}

fn match_path(pattern: &[u8], path: &[u8]) -> Option<(Vec<(Vec<u8>, Vec<u8>)>, i32)> {
    let pattern_segments = split_path(pattern);
    let path_segments = split_path(path);
    let mut params = Vec::new();
    let mut specificity = 0;
    let mut path_index = 0;

    for pattern_segment in &pattern_segments {
        if pattern_segment.first() == Some(&b'*') {
            let name = pattern_segment.get(1..)?.to_vec();
            let value = path_segments
                .get(path_index..)
                .unwrap_or_default()
                .join(&b'/');
            params.push((name, value));
            return Some((params, specificity));
        }

        let path_segment = path_segments.get(path_index)?;
        if pattern_segment.first() == Some(&b':') {
            let name = pattern_segment.get(1..)?.to_vec();
            params.push((name, (*path_segment).to_vec()));
            specificity += 1;
        } else if *pattern_segment == *path_segment {
            specificity += 2;
        } else {
            return None;
        }

        path_index += 1;
    }

    if path_index == path_segments.len() {
        Some((params, specificity))
    } else {
        None
    }
}

fn match_route(
    table: &RouteTable,
    method: &[u8],
    path: &[u8],
    host: &[u8],
) -> Option<(RouteEntry, Vec<(Vec<u8>, Vec<u8>)>)> {
    let mut best: Option<(RouteEntry, Vec<(Vec<u8>, Vec<u8>)>, i32, i32)> = None;

    for route in &table.routes {
        if !route.methods.iter().any(|candidate| candidate == method) {
            continue;
        }

        if !route.host_pattern.is_empty() && route.host_pattern != host {
            continue;
        }

        let Some((params, specificity)) = match_path(&route.path_pattern, path) else {
            continue;
        };

        let replace = match &best {
            Some((_, _, best_priority, best_specificity)) => {
                route.priority > *best_priority
                    || (route.priority == *best_priority && specificity > *best_specificity)
            }
            None => true,
        };

        if replace {
            best = Some((route.clone(), params, route.priority, specificity));
        }
    }

    best.map(|(route, params, _, _)| (route, params))
}

fn allowed_methods(table: &RouteTable, path: &[u8], host: &[u8]) -> Vec<Vec<u8>> {
    let mut methods = Vec::new();
    let mut seen = HashSet::new();

    for route in &table.routes {
        if !route.host_pattern.is_empty() && route.host_pattern != host {
            continue;
        }
        if match_path(&route.path_pattern, path).is_none() {
            continue;
        }
        for method in &route.methods {
            if seen.insert(method.clone()) {
                methods.push(method.clone());
            }
            if method == b"GET" && seen.insert(b"HEAD".to_vec()) {
                methods.push(b"HEAD".to_vec());
            }
        }
    }

    if !methods.is_empty() && seen.insert(b"OPTIONS".to_vec()) {
        methods.push(b"OPTIONS".to_vec());
    }

    methods
}

fn allow_header_value(methods: &[Vec<u8>]) -> String {
    methods
        .iter()
        .filter_map(|method| String::from_utf8(method.clone()).ok())
        .collect::<Vec<_>>()
        .join(", ")
}

fn push_event_buffer(buffers: &mut Vec<Box<[u8]>>, data: Vec<u8>) -> ByteSlice {
    let boxed = data.into_boxed_slice();
    let slice = ByteSlice {
        ptr: boxed.as_ptr(),
        len: boxed.len(),
    };
    buffers.push(boxed);
    slice
}

fn record_to_event(record: RequestRecord, out: *mut HttpRequestEvent) -> i32 {
    if out.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }

    let mut allocation = Box::new(EventAllocation {
        buffers: Vec::new(),
        body: record.body.into_boxed_slice(),
        headers: Vec::with_capacity(record.headers.len()),
        route_params: Vec::with_capacity(record.route_params.len()),
        json: JsonFfiAllocation::default(),
    });

    let method = push_event_buffer(&mut allocation.buffers, record.method);
    let uri = push_event_buffer(&mut allocation.buffers, record.uri);
    let query_string = push_event_buffer(&mut allocation.buffers, record.query_string);
    let protocol = push_event_buffer(&mut allocation.buffers, record.protocol);
    let remote_addr = push_event_buffer(&mut allocation.buffers, record.remote_addr);
    let server_name = push_event_buffer(&mut allocation.buffers, record.server_name);

    for (name, value) in record.headers {
        let name = push_event_buffer(&mut allocation.buffers, name);
        let value = push_event_buffer(&mut allocation.buffers, value);
        allocation.headers.push(HttpHeader { name, value });
    }

    for (name, value) in record.route_params {
        let name = push_event_buffer(&mut allocation.buffers, name);
        let value = push_event_buffer(&mut allocation.buffers, value);
        allocation.route_params.push(HttpRouteParam { name, value });
    }

    let body_kind = record.body_kind;
    let body = OwnedBuffer {
        ptr: allocation.body.as_mut_ptr(),
        len: allocation.body.len(),
        owner: (&mut *allocation) as *mut EventAllocation as *mut c_void,
    };
    let json = if let Some(value) = record.json.as_ref() {
        HttpJsonOwnedValue {
            value: match json_value_to_ffi(value, &mut allocation.json, 0) {
                Ok(value) => value,
                Err(code) => return code,
            },
            owner: core::ptr::null_mut(),
        }
    } else {
        HttpJsonOwnedValue::null()
    };

    let event = HttpRequestEvent {
        request_id: record.request_id,
        method: method.clone(),
        uri,
        query_string,
        protocol,
        remote_addr,
        server_name,
        server_port: record.server_port,
        scheme: record.scheme,
        route_table_version: record.route_table_version,
        route_id: record.route_id,
        handler_id: record.handler_id,
        trace_span_id: record.trace_span_id,
        route_params: allocation.route_params.as_ptr(),
        route_param_count: allocation.route_params.len(),
        headers: allocation.headers.as_ptr(),
        header_count: allocation.headers.len(),
        body_kind,
        body_stream_id: record.body_stream_id,
        body,
        json,
    };

    unsafe {
        out.write(event);
    }
    let _leaked = Box::into_raw(allocation);

    HTTP_SUCCESS
}

unsafe fn copy_response(response: *const HttpResponse) -> Result<ResponseData, i32> {
    if response.is_null() {
        return Err(HTTP_ERROR_NULL_POINTER);
    }

    let response = unsafe { &*response };
    let headers = if response.header_count == 0 {
        Vec::new()
    } else {
        if response.headers.is_null() {
            return Err(HTTP_ERROR_INVALID_ARGUMENT);
        }
        let header_slices =
            unsafe { slice::from_raw_parts(response.headers, response.header_count) };
        let mut headers = Vec::with_capacity(response.header_count);
        for header in header_slices {
            headers.push((unsafe { copy_byte_slice(header.name) }?, unsafe {
                copy_byte_slice(header.value)
            }?));
        }
        headers
    };

    let body = match response.body_kind {
        HTTP_BODY_NONE => ResponseBodyData::Buffered(Vec::new()),
        HTTP_BODY_BUFFER => ResponseBodyData::Buffered(unsafe { copy_byte_slice(response.body) }?),
        HTTP_BODY_STREAM => {
            if response.body_stream_id == 0 {
                return Err(HTTP_ERROR_INVALID_ARGUMENT);
            }
            ResponseBodyData::Stream(response.body_stream_id)
        }
        HTTP_BODY_JSON
        | HTTP_BODY_CBOR
        | HTTP_BODY_MESSAGEPACK
        | HTTP_BODY_JSONL
        | HTTP_BODY_NDJSON => ResponseBodyData::Structured {
            body_kind: response.body_kind,
            value: unsafe { json_value_from_ffi(&response.json, 0) }?,
        },
        _ => return Err(HTTP_ERROR_INVALID_ARGUMENT),
    };

    Ok(ResponseData {
        status: response.status,
        headers,
        body,
    })
}

#[derive(Debug)]
struct ClientRequestData {
    method: Vec<u8>,
    url: Vec<u8>,
    headers: Vec<(Vec<u8>, Vec<u8>)>,
    body: ResponseBodyData,
    response_body_mode: u8,
    timeout_ms: u64,
}

unsafe fn copy_client_request(request: *const HttpClientRequest) -> Result<ClientRequestData, i32> {
    if request.is_null() {
        return Err(HTTP_ERROR_NULL_POINTER);
    }

    let request = unsafe { &*request };
    let method = unsafe { copy_byte_slice(request.method) }?;
    let url = unsafe { copy_byte_slice(request.url) }?;
    if method.is_empty() || url.is_empty() {
        return Err(HTTP_ERROR_INVALID_ARGUMENT);
    }

    let headers = if request.header_count == 0 {
        Vec::new()
    } else {
        if request.headers.is_null() {
            return Err(HTTP_ERROR_INVALID_ARGUMENT);
        }
        let header_slices = unsafe { slice::from_raw_parts(request.headers, request.header_count) };
        let mut headers = Vec::with_capacity(request.header_count);
        for header in header_slices {
            headers.push((unsafe { copy_byte_slice(header.name) }?, unsafe {
                copy_byte_slice(header.value)
            }?));
        }
        headers
    };

    let body = match request.body_kind {
        HTTP_BODY_NONE => ResponseBodyData::Buffered(Vec::new()),
        HTTP_BODY_BUFFER => ResponseBodyData::Buffered(unsafe { copy_byte_slice(request.body) }?),
        HTTP_BODY_STREAM => {
            if request.body_stream_id == 0 {
                return Err(HTTP_ERROR_INVALID_ARGUMENT);
            }
            ResponseBodyData::Stream(request.body_stream_id)
        }
        HTTP_BODY_JSON
        | HTTP_BODY_CBOR
        | HTTP_BODY_MESSAGEPACK
        | HTTP_BODY_JSONL
        | HTTP_BODY_NDJSON => ResponseBodyData::Structured {
            body_kind: request.body_kind,
            value: unsafe { json_value_from_ffi(&request.json, 0) }?,
        },
        _ => return Err(HTTP_ERROR_UNSUPPORTED),
    };

    Ok(ClientRequestData {
        method: method.clone(),
        url,
        headers,
        body,
        response_body_mode: request.response_body_mode,
        timeout_ms: request.timeout_ms,
    })
}

fn queue_completion(inner: &ClientInner, record: CompletionRecord) {
    if let Ok(mut queue) = inner.completion_queue.lock() {
        queue.push_back(record);
        inner.completion_available.notify_one();
    }
}

fn completion_to_ffi(record: CompletionRecord, out: *mut HttpCompletion) -> i32 {
    if out.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }

    let mut allocation = Box::new(CompletionAllocation {
        buffers: Vec::new(),
        body: record.body.into_boxed_slice(),
        error_message: record.error_message.into_boxed_slice(),
        headers: Vec::with_capacity(record.headers.len()),
        json: JsonFfiAllocation::default(),
    });

    for (name, value) in record.headers {
        let name = push_event_buffer(&mut allocation.buffers, name);
        let value = push_event_buffer(&mut allocation.buffers, value);
        allocation.headers.push(HttpHeader { name, value });
    }

    let owner = (&mut *allocation) as *mut CompletionAllocation as *mut c_void;
    let body = OwnedBuffer {
        ptr: allocation.body.as_mut_ptr(),
        len: allocation.body.len(),
        owner,
    };
    let message = OwnedBuffer {
        ptr: allocation.error_message.as_mut_ptr(),
        len: allocation.error_message.len(),
        owner: core::ptr::null_mut(),
    };
    let json = if let Some(value) = record.json.as_ref() {
        HttpJsonOwnedValue {
            value: match json_value_to_ffi(value, &mut allocation.json, 0) {
                Ok(value) => value,
                Err(code) => return code,
            },
            owner: core::ptr::null_mut(),
        }
    } else {
        HttpJsonOwnedValue::null()
    };
    let completion = HttpCompletion {
        operation_id: record.operation_id,
        completion_kind: record.completion_kind,
        status: record.status,
        headers: allocation.headers.as_ptr(),
        header_count: allocation.headers.len(),
        body_kind: record.body_kind,
        body_stream_id: record.body_stream_id,
        body,
        json,
        error: HttpError {
            code: record.error_code,
            message,
        },
    };

    unsafe {
        out.write(completion);
    }
    let _leaked = Box::into_raw(allocation);
    HTTP_SUCCESS
}

fn stream_chunk_to_ffi(record: StreamChunkRecord, out: *mut HttpStreamChunk) -> i32 {
    if out.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }

    let mut allocation = Box::new(StreamChunkAllocation {
        data: record.data.into_boxed_slice(),
        error_message: record.error_message.into_boxed_slice(),
    });
    let owner = (&mut *allocation) as *mut StreamChunkAllocation as *mut c_void;
    let data = OwnedBuffer {
        ptr: allocation.data.as_mut_ptr(),
        len: allocation.data.len(),
        owner,
    };
    let message = OwnedBuffer {
        ptr: allocation.error_message.as_mut_ptr(),
        len: allocation.error_message.len(),
        owner: core::ptr::null_mut(),
    };
    let chunk = HttpStreamChunk {
        stream_id: record.stream_id,
        operation_id: record.operation_id,
        chunk_kind: record.chunk_kind,
        data,
        error: HttpError {
            code: record.error_code,
            message,
        },
    };

    unsafe {
        out.write(chunk);
    }
    let _leaked = Box::into_raw(allocation);
    HTTP_SUCCESS
}

fn websocket_message_to_ffi(record: WebSocketMessageRecord, out: *mut HttpWebSocketMessage) -> i32 {
    if out.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }

    let mut allocation = Box::new(WebSocketMessageAllocation {
        data: record.data.into_boxed_slice(),
        error_message: record.error_message.into_boxed_slice(),
    });
    let owner = (&mut *allocation) as *mut WebSocketMessageAllocation as *mut c_void;
    let data = OwnedBuffer {
        ptr: allocation.data.as_mut_ptr(),
        len: allocation.data.len(),
        owner,
    };
    let message = OwnedBuffer {
        ptr: allocation.error_message.as_mut_ptr(),
        len: allocation.error_message.len(),
        owner: core::ptr::null_mut(),
    };
    let websocket_message = HttpWebSocketMessage {
        websocket_id: record.websocket_id,
        message_kind: record.message_kind,
        data,
        error: HttpError {
            code: record.error_code,
            message,
        },
    };

    unsafe {
        out.write(websocket_message);
    }
    let _leaked = Box::into_raw(allocation);
    HTTP_SUCCESS
}

fn response_from_data(data: ResponseData) -> Response<Body> {
    let status = match StatusCode::from_u16(data.status) {
        Ok(status) => status,
        Err(_) => StatusCode::INTERNAL_SERVER_ERROR,
    };
    let body = match data.body {
        ResponseBodyData::Buffered(body) => Body::from(body),
        ResponseBodyData::Stream(stream_id) => {
            let body_stream = stream::unfold(stream_id, |stream_id| async move {
                let next = tokio::task::spawn_blocking(move || wait_stream_body_record(stream_id))
                    .await
                    .ok()
                    .flatten();
                next.map(|chunk| (chunk, stream_id))
            });
            Body::from_stream(body_stream)
        }
        ResponseBodyData::Structured { body_kind, value } => {
            match serialize_structured_body(body_kind, &value) {
                Ok(bytes) => Body::from(bytes),
                Err(_) => Body::from(format!(
                    "invalid {} response",
                    structured_body_label(body_kind)
                )),
            }
        }
    };
    let mut response = Response::new(body);
    *response.status_mut() = status;

    for (name, value) in data.headers {
        let Ok(header_name) = HeaderName::from_bytes(&name) else {
            continue;
        };
        let Ok(header_value) = HeaderValue::from_bytes(&value) else {
            continue;
        };
        response.headers_mut().append(header_name, header_value);
    }

    response
}

fn response_from_data_for_method(data: ResponseData, method: &[u8]) -> Response<Body> {
    if method == b"HEAD" {
        let mut response = response_from_data(ResponseData {
            status: data.status,
            headers: data.headers,
            body: ResponseBodyData::Buffered(Vec::new()),
        });
        response.headers_mut().remove("content-length");
        response
    } else {
        response_from_data(data)
    }
}

fn simple_response(status: StatusCode, body: &'static str) -> Response<Body> {
    let mut response = Response::new(Body::from(body));
    *response.status_mut() = status;
    response
}

fn simple_response_with_allow(
    status: StatusCode,
    body: &'static str,
    allow: String,
) -> Response<Body> {
    let mut response = simple_response(status, body);
    if let Ok(value) = HeaderValue::from_str(&allow) {
        response.headers_mut().insert("allow", value);
    }
    response
}

fn websocket_protocols_from_response(response: &ResponseData) -> Vec<String> {
    response
        .headers
        .iter()
        .filter(|(name, _)| name.eq_ignore_ascii_case(b"sec-websocket-protocol"))
        .flat_map(|(_, value)| {
            String::from_utf8_lossy(value)
                .split(',')
                .map(str::trim)
                .filter(|protocol| !protocol.is_empty())
                .map(ToOwned::to_owned)
                .collect::<Vec<_>>()
        })
        .collect()
}

#[derive(Clone)]
struct AppState {
    inner: Arc<ServerInner>,
    request_timeout_ms: u64,
    max_body_bytes: usize,
    stream_request_bodies: bool,
    server_name: Vec<u8>,
    server_port: u16,
    scheme: u8,
}

async fn handle_websocket_request(
    state: Arc<AppState>,
    parts: Parts,
    upgrade: WebSocketUpgrade,
) -> Response<Body> {
    let request_id = state.inner.next_request_id.fetch_add(1, Ordering::Relaxed);
    state.inner.total_requests.fetch_add(1, Ordering::Relaxed);
    let method = parts.method.as_str().as_bytes().to_vec();
    let uri_string = parts.uri.to_string();
    let path = parts.uri.path().as_bytes().to_vec();
    let query_string = parts.uri.query().unwrap_or_default().as_bytes().to_vec();
    let host = parts
        .headers
        .get("host")
        .and_then(|value| value.to_str().ok())
        .unwrap_or_default()
        .as_bytes()
        .to_vec();
    let headers = parts
        .headers
        .iter()
        .map(|(name, value)| (name.as_str().as_bytes().to_vec(), value.as_bytes().to_vec()))
        .collect::<Vec<_>>();

    let (route_table_version, route_match, allow) = {
        let route_table = match state.inner.route_table.read() {
            Ok(route_table) => route_table,
            Err(_) => {
                return simple_response(StatusCode::INTERNAL_SERVER_ERROR, "route table error");
            }
        };
        let route_table_version = route_table.version;
        let route_match = match_route(&route_table, b"GET", &path, &host);
        let allow = if route_match.is_none() {
            allowed_methods(&route_table, &path, &host)
        } else {
            Vec::new()
        };
        (route_table_version, route_match, allow)
    };
    let Some((route, route_params)) = route_match else {
        if allow.is_empty() {
            state.inner.total_not_found.fetch_add(1, Ordering::Relaxed);
            return simple_response(StatusCode::NOT_FOUND, "not found");
        }
        state
            .inner
            .total_method_not_allowed
            .fetch_add(1, Ordering::Relaxed);
        return simple_response_with_allow(
            StatusCode::METHOD_NOT_ALLOWED,
            "method not allowed",
            allow_header_value(&allow),
        );
    };

    let (websocket_id, outgoing) = match create_websocket() {
        Ok(created) => created,
        Err(_) => return simple_response(StatusCode::INTERNAL_SERVER_ERROR, "websocket error"),
    };

    let (sender, receiver) = oneshot::channel();
    if let Ok(mut responders) = state.inner.responders.lock() {
        responders.insert(request_id, sender);
    } else {
        remove_websocket(websocket_id);
        return simple_response(StatusCode::INTERNAL_SERVER_ERROR, "responder error");
    }

    let websocket_scheme = if state.scheme == 1 { 3 } else { 2 };
    let record = RequestRecord {
        request_id,
        method,
        uri: uri_string.into_bytes(),
        query_string,
        protocol: b"HTTP/1.1".to_vec(),
        remote_addr: Vec::new(),
        server_name: state.server_name.clone(),
        server_port: state.server_port,
        scheme: websocket_scheme,
        route_table_version,
        route_id: route.route_id,
        handler_id: route.handler_id,
        trace_span_id: 0,
        route_params,
        headers,
        body_kind: HTTP_BODY_WEBSOCKET,
        body_stream_id: websocket_id,
        body: Vec::new(),
        json: None,
    };
    if let Ok(mut queue) = state.inner.request_queue.lock() {
        queue.push_back(record);
        state.inner.request_available.notify_one();
    } else {
        remove_websocket(websocket_id);
        return simple_response(StatusCode::INTERNAL_SERVER_ERROR, "queue error");
    }

    let timeout = Duration::from_millis(state.request_timeout_ms.max(1));
    match tokio::time::timeout(timeout, receiver).await {
        Ok(Ok(response)) if response.status == 101 => {
            let protocols = websocket_protocols_from_response(&response);
            let upgrade = if protocols.is_empty() {
                upgrade
            } else {
                upgrade.protocols(protocols)
            };
            state.inner.total_responses.fetch_add(1, Ordering::Relaxed);
            upgrade.on_upgrade(move |socket| run_websocket(websocket_id, socket, outgoing))
        }
        Ok(Ok(response)) => {
            remove_websocket(websocket_id);
            state.inner.total_responses.fetch_add(1, Ordering::Relaxed);
            response_from_data(response)
        }
        Ok(Err(_)) => {
            remove_websocket(websocket_id);
            simple_response(StatusCode::INTERNAL_SERVER_ERROR, "response cancelled")
        }
        Err(_) => {
            remove_websocket(websocket_id);
            if let Ok(mut responders) = state.inner.responders.lock() {
                responders.remove(&request_id);
            }
            simple_response(StatusCode::GATEWAY_TIMEOUT, "request timed out")
        }
    }
}

async fn handle_http_request(
    State(state): State<Arc<AppState>>,
    request: Request<Body>,
) -> Response<Body> {
    let (mut parts, body) = request.into_parts();
    match WebSocketUpgrade::from_request_parts(&mut parts, &()).await {
        Ok(upgrade) => return handle_websocket_request(Arc::clone(&state), parts, upgrade).await,
        Err(_rejection) => {}
    }
    let request = Request::from_parts(parts, body);
    let request_id = state.inner.next_request_id.fetch_add(1, Ordering::Relaxed);
    state.inner.total_requests.fetch_add(1, Ordering::Relaxed);
    let method_string = request.method().as_str().to_owned();
    let method = method_string.as_bytes().to_vec();
    let match_method = if method == b"HEAD" {
        b"GET".to_vec()
    } else {
        method.clone()
    };
    let uri_string = request.uri().to_string();
    let request_span = tracing::info_span!(
        target: "http_lisp.server",
        "http.request",
        request_id,
        method = %method_string,
        uri = %uri_string,
    );
    let trace_span_id = request_span
        .id()
        .map(|id| id.into_u64())
        .unwrap_or_default();
    tracing::info!(target: "http_lisp.server", parent: &request_span, "http.request.received");
    let path = request.uri().path().as_bytes().to_vec();
    let query_string = request
        .uri()
        .query()
        .unwrap_or_default()
        .as_bytes()
        .to_vec();
    let host = request
        .headers()
        .get("host")
        .and_then(|value| value.to_str().ok())
        .unwrap_or_default()
        .as_bytes()
        .to_vec();
    let headers = request
        .headers()
        .iter()
        .map(|(name, value)| (name.as_str().as_bytes().to_vec(), value.as_bytes().to_vec()))
        .collect::<Vec<_>>();

    let (route_table_version, route, route_params) = {
        let route_table = match state.inner.route_table.read() {
            Ok(route_table) => route_table,
            Err(_) => {
                return simple_response(StatusCode::INTERNAL_SERVER_ERROR, "route table error");
            }
        };
        let route_table_version = route_table.version;
        if method == b"OPTIONS" {
            let allow = allowed_methods(&route_table, &path, &host);
            if allow.is_empty() {
                state.inner.total_not_found.fetch_add(1, Ordering::Relaxed);
                tracing::warn!(target: "http_lisp.routes", parent: &request_span, path = %String::from_utf8_lossy(&path), "http.route.not_found");
                return simple_response(StatusCode::NOT_FOUND, "not found");
            }
            return simple_response_with_allow(
                StatusCode::NO_CONTENT,
                "",
                allow_header_value(&allow),
            );
        }
        let Some((route, route_params)) = match_route(&route_table, &match_method, &path, &host)
        else {
            let allow = allowed_methods(&route_table, &path, &host);
            if allow.is_empty() {
                state.inner.total_not_found.fetch_add(1, Ordering::Relaxed);
                return simple_response(StatusCode::NOT_FOUND, "not found");
            }
            state
                .inner
                .total_method_not_allowed
                .fetch_add(1, Ordering::Relaxed);
            return simple_response_with_allow(
                StatusCode::METHOD_NOT_ALLOWED,
                "method not allowed",
                allow_header_value(&allow),
            );
        };
        (route_table_version, route, route_params)
    };

    let (body_kind, body_stream_id, body_bytes, json) = if state.stream_request_bodies {
        let stream_id = match create_stream() {
            Ok(stream_id) => stream_id,
            Err(_) => return simple_response(StatusCode::INTERNAL_SERVER_ERROR, "stream error"),
        };
        let mut data_stream = request.into_body().into_data_stream();
        tokio::spawn(async move {
            while let Some(next) = data_stream.next().await {
                match next {
                    Ok(bytes) => {
                        let _code = queue_stream_chunk(
                            stream_id,
                            StreamChunkRecord {
                                stream_id,
                                operation_id: 0,
                                chunk_kind: HTTP_STREAM_CHUNK_DATA,
                                data: bytes.to_vec(),
                                error_code: HTTP_SUCCESS,
                                error_message: Vec::new(),
                            },
                        );
                    }
                    Err(error) => {
                        let _code = queue_stream_chunk(
                            stream_id,
                            StreamChunkRecord {
                                stream_id,
                                operation_id: 0,
                                chunk_kind: HTTP_STREAM_CHUNK_ERROR,
                                data: Vec::new(),
                                error_code: HTTP_ERROR_RUNTIME,
                                error_message: error.to_string().into_bytes(),
                            },
                        );
                        return;
                    }
                }
            }
            let _code = queue_stream_chunk(
                stream_id,
                StreamChunkRecord {
                    stream_id,
                    operation_id: 0,
                    chunk_kind: HTTP_STREAM_CHUNK_END,
                    data: Vec::new(),
                    error_code: HTTP_SUCCESS,
                    error_message: Vec::new(),
                },
            );
        });
        (HTTP_BODY_STREAM, stream_id, Vec::new(), None)
    } else {
        let body_bytes = match to_bytes(request.into_body(), state.max_body_bytes).await {
            Ok(bytes) => bytes.to_vec(),
            Err(_) => {
                return simple_response(StatusCode::PAYLOAD_TOO_LARGE, "invalid request body");
            }
        };
        if !body_bytes.is_empty() {
            if let Some(body_kind) = structured_body_kind_from_headers(&headers) {
                match parse_structured_body(body_kind, &body_bytes) {
                    Ok(value) => (body_kind, 0, Vec::new(), Some(value)),
                    Err(_) => {
                        tracing::warn!(target: "http_lisp.server", parent: &request_span, body_kind, "http.request.body.parse_error");
                        return simple_response(
                            StatusCode::BAD_REQUEST,
                            match body_kind {
                                HTTP_BODY_CBOR => "invalid cbor body",
                                HTTP_BODY_MESSAGEPACK => "invalid messagepack body",
                                HTTP_BODY_JSONL => "invalid jsonl body",
                                HTTP_BODY_NDJSON => "invalid ndjson body",
                                _ => "invalid json body",
                            },
                        );
                    }
                }
            } else {
                (HTTP_BODY_BUFFER, 0, body_bytes, None)
            }
        } else {
            (HTTP_BODY_NONE, 0, body_bytes, None)
        }
    };

    let (sender, receiver) = oneshot::channel();
    {
        let mut responders = match state.inner.responders.lock() {
            Ok(responders) => responders,
            Err(_) => return simple_response(StatusCode::INTERNAL_SERVER_ERROR, "responder error"),
        };
        responders.insert(request_id, sender);
    }

    let record = RequestRecord {
        request_id,
        method: method.clone(),
        uri: uri_string.into_bytes(),
        query_string,
        protocol: b"HTTP/1.1".to_vec(),
        remote_addr: Vec::new(),
        server_name: state.server_name.clone(),
        server_port: state.server_port,
        scheme: state.scheme,
        route_table_version,
        route_id: route.route_id,
        handler_id: route.handler_id,
        trace_span_id,
        route_params,
        headers,
        body_kind,
        body_stream_id,
        body: body_bytes,
        json,
    };

    {
        let mut queue = match state.inner.request_queue.lock() {
            Ok(queue) => queue,
            Err(_) => return simple_response(StatusCode::INTERNAL_SERVER_ERROR, "queue error"),
        };
        queue.push_back(record);
        state.inner.request_available.notify_one();
    }

    let timeout = Duration::from_millis(state.request_timeout_ms.max(1));
    match tokio::time::timeout(timeout, receiver).await {
        Ok(Ok(response)) => {
            let status = response.status;
            tracing::info!(target: "http_lisp.server", parent: &request_span, status, "http.response.sent");
            state.inner.total_responses.fetch_add(1, Ordering::Relaxed);
            response_from_data_for_method(response, &method)
        }
        Ok(Err(_)) => {
            tracing::error!(target: "http_lisp.server", parent: &request_span, "http.response.cancelled");
            simple_response(StatusCode::INTERNAL_SERVER_ERROR, "response cancelled")
        }
        Err(_) => {
            if let Ok(mut responders) = state.inner.responders.lock() {
                responders.remove(&request_id);
            }
            tracing::warn!(target: "http_lisp.server", parent: &request_span, "http.request.timeout");
            simple_response(StatusCode::GATEWAY_TIMEOUT, "request timed out")
        }
    }
}

fn parse_bind_addr(config: HttpServerConfig) -> Result<(String, SocketAddr), i32> {
    let bind_addr = unsafe { copy_byte_slice(config.bind_addr) }?;
    let bind_addr = String::from_utf8(bind_addr).map_err(|_| HTTP_ERROR_INVALID_ARGUMENT)?;
    let socket_addr = bind_addr
        .parse::<SocketAddr>()
        .map_err(|_| HTTP_ERROR_INVALID_ARGUMENT)?;
    Ok((bind_addr, socket_addr))
}

fn byte_slice_to_string(input: ByteSlice) -> Result<String, i32> {
    let bytes = unsafe { copy_byte_slice(input) }?;
    String::from_utf8(bytes).map_err(|_| HTTP_ERROR_INVALID_ARGUMENT)
}

fn load_quinn_server_config(cert_path: &str, key_path: &str) -> Result<quinn::ServerConfig, i32> {
    let cert_bytes = fs::read(cert_path).map_err(|_| HTTP_ERROR_INVALID_ARGUMENT)?;
    let key_bytes = fs::read(key_path).map_err(|_| HTTP_ERROR_INVALID_ARGUMENT)?;
    let certs: Vec<CertificateDer<'static>> = rustls_pemfile::certs(&mut &*cert_bytes)
        .collect::<Result<Vec<_>, _>>()
        .map_err(|_| HTTP_ERROR_INVALID_ARGUMENT)?;
    let key: PrivateKeyDer<'static> = rustls_pemfile::private_key(&mut &*key_bytes)
        .map_err(|_| HTTP_ERROR_INVALID_ARGUMENT)?
        .ok_or(HTTP_ERROR_INVALID_ARGUMENT)?;

    let mut crypto = rustls::ServerConfig::builder()
        .with_no_client_auth()
        .with_single_cert(certs, key)
        .map_err(|_| HTTP_ERROR_INVALID_ARGUMENT)?;
    crypto.alpn_protocols = vec![b"h3".to_vec()];

    let mut server_config = quinn::ServerConfig::with_crypto(Arc::new(
        quinn::crypto::rustls::QuicServerConfig::try_from(crypto)
            .map_err(|_| HTTP_ERROR_INVALID_ARGUMENT)?,
    ));
    if let Some(transport) = Arc::get_mut(&mut server_config.transport) {
        transport.max_concurrent_uni_streams(100_u32.into());
    }
    Ok(server_config)
}

async fn send_h3_response(
    mut stream: h3::server::RequestStream<h3_quinn::BidiStream<Bytes>, Bytes>,
    data: ResponseData,
    method: &[u8],
) {
    let status = match StatusCode::from_u16(data.status) {
        Ok(status) => status,
        Err(_) => StatusCode::INTERNAL_SERVER_ERROR,
    };
    let mut builder = Response::builder().status(status);
    for (name, value) in data.headers {
        if let (Ok(header_name), Ok(header_value)) = (
            HeaderName::from_bytes(&name),
            HeaderValue::from_bytes(&value),
        ) {
            builder = builder.header(header_name, header_value);
        }
    }
    let Ok(response) = builder.body(()) else {
        return;
    };
    if stream.send_response(response).await.is_err() {
        return;
    }
    if method != b"HEAD" {
        match data.body {
            ResponseBodyData::Buffered(body) => {
                if !body.is_empty() && stream.send_data(Bytes::from(body)).await.is_err() {
                    return;
                }
            }
            ResponseBodyData::Stream(stream_id) => loop {
                let next = tokio::task::spawn_blocking(move || wait_stream_body_record(stream_id))
                    .await
                    .ok()
                    .flatten();
                match next {
                    Some(Ok(bytes)) => {
                        if stream.send_data(bytes).await.is_err() {
                            return;
                        }
                    }
                    Some(Err(_)) | None => break,
                }
            },
            ResponseBodyData::Structured { body_kind, value } => {
                let Ok(bytes) = serialize_structured_body(body_kind, &value) else {
                    return;
                };
                if !bytes.is_empty() && stream.send_data(Bytes::from(bytes)).await.is_err() {
                    return;
                }
            }
        }
    }
    let _finish = stream.finish().await;
}

async fn handle_h3_request(
    state: Arc<AppState>,
    resolver: h3::server::RequestResolver<h3_quinn::Connection, Bytes>,
) {
    let request_id = state.inner.next_request_id.fetch_add(1, Ordering::Relaxed);
    state.inner.total_requests.fetch_add(1, Ordering::Relaxed);
    let Ok((request, mut stream)) = resolver.resolve_request().await else {
        return;
    };
    let method = request.method().as_str().as_bytes().to_vec();
    let match_method = if method == b"HEAD" {
        b"GET".to_vec()
    } else {
        method.clone()
    };
    let uri_string = request.uri().to_string();
    let path = request.uri().path().as_bytes().to_vec();
    let query_string = request
        .uri()
        .query()
        .unwrap_or_default()
        .as_bytes()
        .to_vec();
    let host = request
        .headers()
        .get("host")
        .and_then(|value| value.to_str().ok())
        .unwrap_or_default()
        .as_bytes()
        .to_vec();
    let headers = request
        .headers()
        .iter()
        .map(|(name, value)| (name.as_str().as_bytes().to_vec(), value.as_bytes().to_vec()))
        .collect::<Vec<_>>();

    let (route_table_version, route_match) = {
        let route_table = match state.inner.route_table.read() {
            Ok(route_table) => route_table,
            Err(_) => return,
        };
        let route_table_version = route_table.version;
        (
            route_table_version,
            match_route(&route_table, &match_method, &path, &host),
        )
    };
    let Some((route, route_params)) = route_match else {
        state.inner.total_not_found.fetch_add(1, Ordering::Relaxed);
        send_h3_response(
            stream,
            ResponseData {
                status: 404,
                headers: Vec::new(),
                body: ResponseBodyData::Buffered(b"not found".to_vec()),
            },
            &method,
        )
        .await;
        return;
    };

    let mut body_bytes = Vec::new();
    while let Ok(Some(mut chunk)) = stream.recv_data().await {
        let bytes = chunk.copy_to_bytes(chunk.remaining());
        if body_bytes.len() + bytes.len() > state.max_body_bytes {
            send_h3_response(
                stream,
                ResponseData {
                    status: 413,
                    headers: Vec::new(),
                    body: ResponseBodyData::Buffered(b"payload too large".to_vec()),
                },
                &method,
            )
            .await;
            return;
        }
        body_bytes.extend_from_slice(&bytes);
    }

    let (body_kind, body_bytes, json) = if !body_bytes.is_empty() {
        if let Some(body_kind) = structured_body_kind_from_headers(&headers) {
            match parse_structured_body(body_kind, &body_bytes) {
                Ok(value) => (body_kind, Vec::new(), Some(value)),
                Err(_) => {
                    send_h3_response(
                        stream,
                        ResponseData {
                            status: 400,
                            headers: Vec::new(),
                            body: ResponseBodyData::Buffered(
                                format!("invalid {} body", structured_body_label(body_kind))
                                    .into_bytes(),
                            ),
                        },
                        &method,
                    )
                    .await;
                    return;
                }
            }
        } else {
            (HTTP_BODY_BUFFER, body_bytes, None)
        }
    } else {
        (HTTP_BODY_NONE, body_bytes, None)
    };
    let (sender, receiver) = oneshot::channel();
    if let Ok(mut responders) = state.inner.responders.lock() {
        responders.insert(request_id, sender);
    } else {
        return;
    }
    let record = RequestRecord {
        request_id,
        method: method.clone(),
        uri: uri_string.into_bytes(),
        query_string,
        protocol: b"HTTP/3".to_vec(),
        remote_addr: Vec::new(),
        server_name: state.server_name.clone(),
        server_port: state.server_port,
        scheme: 1,
        route_table_version,
        route_id: route.route_id,
        handler_id: route.handler_id,
        trace_span_id: 0,
        route_params,
        headers,
        body_kind,
        body_stream_id: 0,
        body: body_bytes,
        json,
    };
    if let Ok(mut queue) = state.inner.request_queue.lock() {
        queue.push_back(record);
        state.inner.request_available.notify_one();
    } else {
        return;
    }
    let timeout = Duration::from_millis(state.request_timeout_ms.max(1));
    match tokio::time::timeout(timeout, receiver).await {
        Ok(Ok(response)) => {
            state.inner.total_responses.fetch_add(1, Ordering::Relaxed);
            send_h3_response(stream, response, &method).await;
        }
        Ok(Err(_)) => {
            send_h3_response(
                stream,
                ResponseData {
                    status: 500,
                    headers: Vec::new(),
                    body: ResponseBodyData::Buffered(b"response cancelled".to_vec()),
                },
                &method,
            )
            .await;
        }
        Err(_) => {
            if let Ok(mut responders) = state.inner.responders.lock() {
                responders.remove(&request_id);
            }
            send_h3_response(
                stream,
                ResponseData {
                    status: 504,
                    headers: Vec::new(),
                    body: ResponseBodyData::Buffered(b"request timed out".to_vec()),
                },
                &method,
            )
            .await;
        }
    }
}

async fn run_h3_server(
    socket_addr: SocketAddr,
    tls_cert_path: String,
    tls_key_path: String,
    app_state: Arc<AppState>,
    inner: Arc<ServerInner>,
    mut shutdown_receiver: oneshot::Receiver<()>,
) {
    let server_config = match load_quinn_server_config(&tls_cert_path, &tls_key_path) {
        Ok(config) => config,
        Err(_) => {
            inner.running.store(false, Ordering::SeqCst);
            inner.request_available.notify_all();
            return;
        }
    };
    let Ok(endpoint) = quinn::Endpoint::server(server_config, socket_addr) else {
        inner.running.store(false, Ordering::SeqCst);
        inner.request_available.notify_all();
        return;
    };
    loop {
        tokio::select! {
            _ = &mut shutdown_receiver => {
                endpoint.close(0_u32.into(), b"shutdown");
                break;
            }
            incoming = endpoint.accept() => {
                let Some(incoming) = incoming else { break; };
                let state = Arc::clone(&app_state);
                tokio::spawn(async move {
                    let Ok(connection) = incoming.await else { return; };
                    let quic_connection = h3_quinn::Connection::new(connection);
                    let Ok(mut h3_connection) = h3::server::builder().build(quic_connection).await else { return; };
                    loop {
                        match h3_connection.accept().await {
                            Ok(Some(resolver)) => {
                                let state = Arc::clone(&state);
                                tokio::spawn(async move {
                                    handle_h3_request(state, resolver).await;
                                });
                            }
                            Ok(None) | Err(_) => break,
                        }
                    }
                });
            }
        }
    }
    inner.request_available.notify_all();
}

fn wait_for_server_shutdown(inner: &ServerInner, timeout_ms: u64) -> Result<(), i32> {
    if !inner.running.load(Ordering::SeqCst) {
        return Ok(());
    }
    if timeout_ms == 0 {
        return Ok(());
    }

    let timeout = Duration::from_millis(timeout_ms);
    let started = Instant::now();
    let mut queue = inner
        .request_queue
        .lock()
        .map_err(|_| HTTP_ERROR_LOCK_POISONED)?;
    while inner.running.load(Ordering::SeqCst) {
        let elapsed = started.elapsed();
        if elapsed >= timeout {
            return Err(HTTP_ERROR_RUNTIME);
        }
        let remaining = timeout.saturating_sub(elapsed);
        let wait_result = inner.request_available.wait_timeout(queue, remaining);
        let (new_queue, result) = wait_result.map_err(|_| HTTP_ERROR_LOCK_POISONED)?;
        queue = new_queue;
        if result.timed_out() && inner.running.load(Ordering::SeqCst) {
            return Err(HTTP_ERROR_RUNTIME);
        }
    }
    Ok(())
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_abi_info(out: *mut HttpAbiInfo) -> i32 {
    if out.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }

    unsafe {
        out.write(HttpAbiInfo::current());
    }

    HTTP_SUCCESS
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_server_new(out: *mut *mut HttpServer) -> i32 {
    if out.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }

    let server = match HttpServer::new() {
        Ok(server) => Box::new(server),
        Err(code) => return code,
    };
    unsafe {
        out.write(Box::into_raw(server));
    }

    HTTP_SUCCESS
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_server_free(server: *mut HttpServer) {
    if server.is_null() {
        return;
    }

    unsafe {
        let server_ref = &*server;
        if let Ok(mut shutdown) = server_ref.shutdown.lock() {
            for sender in shutdown.drain(..) {
                let _send_result = sender.send(());
            }
        }
        let _shutdown_result = wait_for_server_shutdown(&server_ref.inner, 30_000);
        drop(Box::from_raw(server));
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_server_start(
    server: *mut HttpServer,
    config: *const HttpServerConfig,
) -> i32 {
    if server.is_null() || config.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }

    let config = unsafe { *config };
    let (bind_addr, socket_addr) = match parse_bind_addr(config) {
        Ok(parsed) => parsed,
        Err(code) => return code,
    };
    tracing::info!(target: "http_lisp.server", bind = %bind_addr, "http.server.start");

    let server_ref = unsafe { &*server };
    if server_ref.inner.running.swap(true, Ordering::SeqCst) {
        return HTTP_ERROR_ALREADY_RUNNING;
    }

    let tls_cert_path = match byte_slice_to_string(config.tls_cert_path) {
        Ok(path) => path,
        Err(code) => {
            server_ref.inner.running.store(false, Ordering::SeqCst);
            return code;
        }
    };
    let tls_key_path = match byte_slice_to_string(config.tls_key_path) {
        Ok(path) => path,
        Err(code) => {
            server_ref.inner.running.store(false, Ordering::SeqCst);
            return code;
        }
    };
    let tls_enabled = !tls_cert_path.is_empty() || !tls_key_path.is_empty();
    if tls_enabled && (tls_cert_path.is_empty() || tls_key_path.is_empty()) {
        server_ref.inner.running.store(false, Ordering::SeqCst);
        return HTTP_ERROR_INVALID_ARGUMENT;
    }

    let server_name = bind_addr
        .split(':')
        .next()
        .unwrap_or_default()
        .as_bytes()
        .to_vec();
    let app_state = Arc::new(AppState {
        inner: Arc::clone(&server_ref.inner),
        request_timeout_ms: config.request_timeout_ms.max(30_000),
        max_body_bytes: if config.max_body_bytes == 0 {
            1_048_576
        } else {
            config.max_body_bytes
        },
        stream_request_bodies: config.stream_request_bodies != 0,
        server_name,
        server_port: socket_addr.port(),
        scheme: u8::from(tls_enabled),
    });
    let app_state_for_h3 = Arc::clone(&app_state);
    let app = Router::new()
        .fallback(any(handle_http_request))
        .with_state(app_state);
    let inner = Arc::clone(&server_ref.inner);

    let (shutdown_sender, shutdown_receiver) = oneshot::channel();
    {
        let mut shutdown = match server_ref.shutdown.lock() {
            Ok(shutdown) => shutdown,
            Err(_) => {
                server_ref.inner.running.store(false, Ordering::SeqCst);
                return HTTP_ERROR_LOCK_POISONED;
            }
        };
        shutdown.push(shutdown_sender);
    }

    if config.enable_http3 != 0 {
        if !tls_enabled {
            server_ref.inner.running.store(false, Ordering::SeqCst);
            return HTTP_ERROR_INVALID_ARGUMENT;
        }
        tracing::info!(target: "http_lisp.http3", bind = %bind_addr, "http.http3.server.start");
        let (h3_shutdown_sender, h3_shutdown_receiver) = oneshot::channel();
        {
            let mut shutdown = match server_ref.shutdown.lock() {
                Ok(shutdown) => shutdown,
                Err(_) => {
                    server_ref.inner.running.store(false, Ordering::SeqCst);
                    return HTTP_ERROR_LOCK_POISONED;
                }
            };
            shutdown.push(h3_shutdown_sender);
        }
        server_ref.runtime.spawn(run_h3_server(
            socket_addr,
            tls_cert_path.clone(),
            tls_key_path.clone(),
            app_state_for_h3,
            Arc::clone(&server_ref.inner),
            h3_shutdown_receiver,
        ));
    }

    if tls_enabled {
        server_ref.runtime.spawn(async move {
            let tls_config = match RustlsConfig::from_pem_file(tls_cert_path, tls_key_path).await {
                Ok(config) => config,
                Err(_) => {
                    inner.running.store(false, Ordering::SeqCst);
                    inner.request_available.notify_all();
                    return;
                }
            };
            let handle = axum_server::Handle::new();
            let shutdown_handle = handle.clone();
            tokio::spawn(async move {
                let _receive_result = shutdown_receiver.await;
                shutdown_handle.graceful_shutdown(Some(Duration::from_secs(30)));
            });
            let serve_result = axum_server::bind_rustls(socket_addr, tls_config)
                .handle(handle)
                .serve(app.into_make_service())
                .await;
            inner.running.store(false, Ordering::SeqCst);
            inner.request_available.notify_all();
            if serve_result.is_err() {}
        });
    } else {
        let listener = match server_ref.runtime.block_on(TcpListener::bind(socket_addr)) {
            Ok(listener) => listener,
            Err(_) => {
                server_ref.inner.running.store(false, Ordering::SeqCst);
                return HTTP_ERROR_RUNTIME;
            }
        };
        server_ref.runtime.spawn(async move {
            let serve_result = axum::serve(listener, app)
                .with_graceful_shutdown(async {
                    let _receive_result = shutdown_receiver.await;
                })
                .await;
            inner.running.store(false, Ordering::SeqCst);
            inner.request_available.notify_all();
            if serve_result.is_err() {}
        });
    }

    HTTP_SUCCESS
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_server_shutdown(
    server: *mut HttpServer,
    _mode: u8,
    timeout_ms: u64,
) -> i32 {
    if server.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }

    let server_ref = unsafe { &*server };
    let senders = {
        let mut shutdown = match server_ref.shutdown.lock() {
            Ok(shutdown) => shutdown,
            Err(_) => return HTTP_ERROR_LOCK_POISONED,
        };

        if shutdown.is_empty() {
            return HTTP_ERROR_NOT_RUNNING;
        }

        shutdown.drain(..).collect::<Vec<_>>()
    };

    for sender in senders {
        let _send_result = sender.send(());
    }

    match wait_for_server_shutdown(&server_ref.inner, timeout_ms) {
        Ok(()) => HTTP_SUCCESS,
        Err(code) => code,
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_server_state(
    server: *mut HttpServer,
    out: *mut HttpServerState,
) -> i32 {
    if server.is_null() || out.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }

    let server_ref = unsafe { &*server };
    let route_table = match server_ref.inner.route_table.read() {
        Ok(route_table) => route_table,
        Err(_) => return HTTP_ERROR_LOCK_POISONED,
    };
    let queue = match server_ref.inner.request_queue.lock() {
        Ok(queue) => queue,
        Err(_) => return HTTP_ERROR_LOCK_POISONED,
    };
    let responders = match server_ref.inner.responders.lock() {
        Ok(responders) => responders,
        Err(_) => return HTTP_ERROR_LOCK_POISONED,
    };

    unsafe {
        out.write(HttpServerState {
            running: u8::from(server_ref.inner.running.load(Ordering::SeqCst)),
            route_table_version: route_table.version,
            queued_requests: queue.len(),
            active_requests: responders.len(),
            total_requests: server_ref.inner.total_requests.load(Ordering::Relaxed),
            total_responses: server_ref.inner.total_responses.load(Ordering::Relaxed),
            total_not_found: server_ref.inner.total_not_found.load(Ordering::Relaxed),
            total_method_not_allowed: server_ref
                .inner
                .total_method_not_allowed
                .load(Ordering::Relaxed),
        });
    }

    HTTP_SUCCESS
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_server_poll_request(
    server: *mut HttpServer,
    out: *mut HttpRequestEvent,
) -> i32 {
    if server.is_null() || out.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }

    let server_ref = unsafe { &*server };
    let mut queue = match server_ref.inner.request_queue.lock() {
        Ok(queue) => queue,
        Err(_) => return HTTP_ERROR_LOCK_POISONED,
    };

    let Some(record) = queue.pop_front() else {
        return HTTP_ERROR_NO_REQUEST;
    };
    drop(queue);

    record_to_event(record, out)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_server_wait_request(
    server: *mut HttpServer,
    timeout_ms: u64,
    out: *mut HttpRequestEvent,
) -> i32 {
    if server.is_null() || out.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }

    let server_ref = unsafe { &*server };
    let mut queue = match server_ref.inner.request_queue.lock() {
        Ok(queue) => queue,
        Err(_) => return HTTP_ERROR_LOCK_POISONED,
    };

    if queue.is_empty() {
        let wait_duration = Duration::from_millis(timeout_ms);
        let wait_result = server_ref
            .inner
            .request_available
            .wait_timeout(queue, wait_duration);
        let (new_queue, _timeout) = match wait_result {
            Ok(result) => result,
            Err(_) => return HTTP_ERROR_LOCK_POISONED,
        };
        queue = new_queue;
    }

    let Some(record) = queue.pop_front() else {
        return HTTP_ERROR_NO_REQUEST;
    };
    drop(queue);

    record_to_event(record, out)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_request_event_free(event: *mut HttpRequestEvent) {
    if event.is_null() {
        return;
    }

    let owner = unsafe { (*event).body.owner };
    if owner.is_null() {
        return;
    }

    unsafe {
        drop(Box::from_raw(owner as *mut EventAllocation));
        (*event).body.owner = core::ptr::null_mut();
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_server_respond(
    server: *mut HttpServer,
    request_id: u64,
    response: *const HttpResponse,
) -> i32 {
    if server.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }

    let response = match unsafe { copy_response(response) } {
        Ok(response) => response,
        Err(code) => return code,
    };

    let server_ref = unsafe { &*server };
    let mut responders = match server_ref.inner.responders.lock() {
        Ok(responders) => responders,
        Err(_) => return HTTP_ERROR_LOCK_POISONED,
    };
    let Some(sender) = responders.remove(&request_id) else {
        return HTTP_ERROR_INVALID_ARGUMENT;
    };

    if sender.send(response).is_err() {
        return HTTP_ERROR_INVALID_ARGUMENT;
    }

    HTTP_SUCCESS
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_routes_swap(
    server: *mut HttpServer,
    routes: *const HttpRouteSpec,
    route_count: usize,
    route_table_version: u64,
) -> i32 {
    if server.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }

    if route_table_version == 0 {
        return HTTP_ERROR_INVALID_ARGUMENT;
    }

    let entries = match unsafe { copy_route_specs(routes, route_count) } {
        Ok(entries) => entries,
        Err(code) => return code,
    };

    let server_ref = unsafe { &*server };
    let mut route_table = match server_ref.inner.route_table.write() {
        Ok(route_table) => route_table,
        Err(_) => return HTTP_ERROR_LOCK_POISONED,
    };

    *route_table = RouteTable {
        version: route_table_version,
        routes: entries,
    };

    HTTP_SUCCESS
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_routes_current_version(
    server: *mut HttpServer,
    out_version: *mut u64,
) -> i32 {
    if server.is_null() || out_version.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }

    let server_ref = unsafe { &*server };
    let route_table = match server_ref.inner.route_table.read() {
        Ok(route_table) => route_table,
        Err(_) => return HTTP_ERROR_LOCK_POISONED,
    };

    unsafe {
        out_version.write(route_table.version);
    }

    HTTP_SUCCESS
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_client_new(out: *mut *mut HttpClient) -> i32 {
    if out.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }

    let client = match HttpClient::new() {
        Ok(client) => Box::new(client),
        Err(code) => return code,
    };

    unsafe {
        out.write(Box::into_raw(client));
    }

    HTTP_SUCCESS
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_client_free(client: *mut HttpClient) {
    if client.is_null() {
        return;
    }

    unsafe {
        drop(Box::from_raw(client));
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_client_request_start(
    client: *mut HttpClient,
    request: *const HttpClientRequest,
    out_operation_id: *mut u64,
) -> i32 {
    if client.is_null() || out_operation_id.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }

    let request = match unsafe { copy_client_request(request) } {
        Ok(request) => request,
        Err(code) => return code,
    };
    let client_ref = unsafe { &*client };
    let operation_id = client_ref
        .inner
        .next_operation_id
        .fetch_add(1, Ordering::Relaxed);
    tracing::info!(target: "http_lisp.client", operation_id, "http.client.request.start");
    unsafe {
        out_operation_id.write(operation_id);
    }

    let inner = Arc::clone(&client_ref.inner);
    let reqwest_client = client_ref.client.clone();
    client_ref.runtime.spawn(async move {
        let method = match String::from_utf8(request.method) {
            Ok(method) => method,
            Err(_) => {
                queue_completion(
                    &inner,
                    CompletionRecord {
                        operation_id,
                        completion_kind: 2,
                        status: 0,
                        headers: Vec::new(),
                        body_kind: 0,
                        body_stream_id: 0,
                        body: Vec::new(),
                        json: None,
                        error_code: HTTP_ERROR_INVALID_ARGUMENT,
                        error_message: b"invalid method encoding".to_vec(),
                    },
                );
                return;
            }
        };
        let url = match String::from_utf8(request.url) {
            Ok(url) => url,
            Err(_) => {
                queue_completion(
                    &inner,
                    CompletionRecord {
                        operation_id,
                        completion_kind: 2,
                        status: 0,
                        headers: Vec::new(),
                        body_kind: 0,
                        body_stream_id: 0,
                        body: Vec::new(),
                        json: None,
                        error_code: HTTP_ERROR_INVALID_ARGUMENT,
                        error_message: b"invalid url encoding".to_vec(),
                    },
                );
                return;
            }
        };

        let method = match reqwest::Method::from_bytes(method.as_bytes()) {
            Ok(method) => method,
            Err(_) => {
                queue_completion(
                    &inner,
                    CompletionRecord {
                        operation_id,
                        completion_kind: 2,
                        status: 0,
                        headers: Vec::new(),
                        body_kind: 0,
                        body_stream_id: 0,
                        body: Vec::new(),
                        json: None,
                        error_code: HTTP_ERROR_INVALID_ARGUMENT,
                        error_message: b"invalid method".to_vec(),
                    },
                );
                return;
            }
        };

        let client_span = tracing::info_span!(
            target: "http_lisp.client",
            "http.client.request",
            operation_id,
            method = %method,
            url = %url,
        );
        let request_content_type_set = has_content_type_header(&request.headers);
        let mut builder = reqwest_client.request(method, url);
        if request.timeout_ms > 0 {
            builder = builder.timeout(Duration::from_millis(request.timeout_ms));
        }
        for (name, value) in request.headers {
            if let (Ok(header_name), Ok(header_value)) = (
                reqwest::header::HeaderName::from_bytes(&name),
                reqwest::header::HeaderValue::from_bytes(&value),
            ) {
                builder = builder.header(header_name, header_value);
            }
        }
        match request.body {
            ResponseBodyData::Buffered(body) => {
                if !body.is_empty() {
                    builder = builder.body(body);
                }
            }
            ResponseBodyData::Stream(stream_id) => {
                let body_stream = stream::unfold(stream_id, |stream_id| async move {
                    let next =
                        tokio::task::spawn_blocking(move || wait_stream_body_record(stream_id))
                            .await
                            .ok()
                            .flatten();
                    next.map(|chunk| (chunk, stream_id))
                });
                builder = builder.body(reqwest::Body::wrap_stream(body_stream));
            }
            ResponseBodyData::Structured { body_kind, value } => {
                tracing::debug!(target: "http_lisp.client", parent: &client_span, body_kind, "http.client.request.body.serialize");
                match serialize_structured_body(body_kind, &value) {
                    Ok(body) => {
                        if !request_content_type_set {
                            if let Some(content_type) = content_type_for_body_kind(body_kind) {
                                builder =
                                    builder.header(reqwest::header::CONTENT_TYPE, content_type);
                            }
                        }
                        builder = builder.body(body);
                    }
                    Err(_) => {
                        queue_completion(
                            &inner,
                            CompletionRecord {
                                operation_id,
                                completion_kind: 2,
                                status: 0,
                                headers: Vec::new(),
                                body_kind: 0,
                                body_stream_id: 0,
                                body: Vec::new(),
                                json: None,
                                error_code: HTTP_ERROR_INVALID_ARGUMENT,
                                error_message: format!(
                                    "invalid {} request body",
                                    structured_body_label(body_kind)
                                )
                                .into_bytes(),
                            },
                        );
                        return;
                    }
                }
            }
        }

        let result = builder.send().await;
        let response = match result {
            Ok(response) => response,
            Err(error) => {
                tracing::warn!(target: "http_lisp.client", parent: &client_span, error = %error, "http.client.request.error");
                queue_completion(
                    &inner,
                    CompletionRecord {
                        operation_id,
                        completion_kind: 2,
                        status: 0,
                        headers: Vec::new(),
                        body_kind: 0,
                        body_stream_id: 0,
                        body: Vec::new(),
                        json: None,
                        error_code: HTTP_ERROR_RUNTIME,
                        error_message: error.to_string().into_bytes(),
                    },
                );
                return;
            }
        };

        let status = response.status().as_u16();
        tracing::info!(target: "http_lisp.client", parent: &client_span, status, "http.client.response.received");
        let headers = response
            .headers()
            .iter()
            .map(|(name, value)| (name.as_str().as_bytes().to_vec(), value.as_bytes().to_vec()))
            .collect::<Vec<_>>();
        let structured_response_kind = structured_body_kind_from_headers(&headers);
        if request.response_body_mode == 1 {
            let stream_id = match create_stream() {
                Ok(stream_id) => stream_id,
                Err(code) => {
                    queue_completion(
                        &inner,
                        CompletionRecord {
                            operation_id,
                            completion_kind: 2,
                            status,
                            headers,
                            body_kind: 0,
                            body_stream_id: 0,
                            body: Vec::new(),
                            json: None,
                            error_code: code,
                            error_message: b"failed to create response stream".to_vec(),
                        },
                    );
                    return;
                }
            };
            queue_completion(
                &inner,
                CompletionRecord {
                    operation_id,
                    completion_kind: 1,
                    status,
                    headers,
                    body_kind: 2,
                    body_stream_id: stream_id,
                    body: Vec::new(),
                    json: None,
                    error_code: HTTP_SUCCESS,
                    error_message: Vec::new(),
                },
            );
            let mut byte_stream = response.bytes_stream();
            while let Some(next) = byte_stream.next().await {
                match next {
                    Ok(bytes) => {
                        let _code = queue_stream_chunk(
                            stream_id,
                            StreamChunkRecord {
                                stream_id,
                                operation_id,
                                chunk_kind: HTTP_STREAM_CHUNK_DATA,
                                data: bytes.to_vec(),
                                error_code: HTTP_SUCCESS,
                                error_message: Vec::new(),
                            },
                        );
                    }
                    Err(error) => {
                        let _code = queue_stream_chunk(
                            stream_id,
                            StreamChunkRecord {
                                stream_id,
                                operation_id,
                                chunk_kind: HTTP_STREAM_CHUNK_ERROR,
                                data: Vec::new(),
                                error_code: HTTP_ERROR_RUNTIME,
                                error_message: error.to_string().into_bytes(),
                            },
                        );
                        return;
                    }
                }
            }
            let _code = queue_stream_chunk(
                stream_id,
                StreamChunkRecord {
                    stream_id,
                    operation_id,
                    chunk_kind: HTTP_STREAM_CHUNK_END,
                    data: Vec::new(),
                    error_code: HTTP_SUCCESS,
                    error_message: Vec::new(),
                },
            );
        } else {
            match response.bytes().await {
                Ok(body) => {
                    if let Some(body_kind) = structured_response_kind {
                        tracing::debug!(target: "http_lisp.client", parent: &client_span, body_kind, "http.client.response.body.parse");
                        match parse_structured_body(body_kind, &body) {
                            Ok(value) => queue_completion(
                                &inner,
                                CompletionRecord {
                                    operation_id,
                                    completion_kind: 1,
                                    status,
                                    headers,
                                    body_kind,
                                    body_stream_id: 0,
                                    body: Vec::new(),
                                    json: Some(value),
                                    error_code: HTTP_SUCCESS,
                                    error_message: Vec::new(),
                                },
                            ),
                            Err(_) => queue_completion(
                                &inner,
                                CompletionRecord {
                                    operation_id,
                                    completion_kind: 2,
                                    status,
                                    headers,
                                    body_kind: HTTP_BODY_NONE,
                                    body_stream_id: 0,
                                    body: Vec::new(),
                                    json: None,
                                    error_code: HTTP_ERROR_RUNTIME,
                                    error_message: format!(
                                        "invalid {} response body",
                                        structured_body_label(body_kind)
                                    )
                                    .into_bytes(),
                                },
                            ),
                        }
                    } else {
                        queue_completion(
                            &inner,
                            CompletionRecord {
                                operation_id,
                                completion_kind: 1,
                                status,
                                headers,
                                body_kind: HTTP_BODY_BUFFER,
                                body_stream_id: 0,
                                body: body.to_vec(),
                                json: None,
                                error_code: HTTP_SUCCESS,
                                error_message: Vec::new(),
                            },
                        )
                    }
                }
                Err(error) => queue_completion(
                    &inner,
                    CompletionRecord {
                        operation_id,
                        completion_kind: 2,
                        status,
                        headers,
                        body_kind: 0,
                        body_stream_id: 0,
                        body: Vec::new(),
                        json: None,
                        error_code: HTTP_ERROR_RUNTIME,
                        error_message: error.to_string().into_bytes(),
                    },
                ),
            }
        }
    });

    HTTP_SUCCESS
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_completion_poll(
    client: *mut HttpClient,
    out: *mut HttpCompletion,
) -> i32 {
    if client.is_null() || out.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }

    let client_ref = unsafe { &*client };
    let mut queue = match client_ref.inner.completion_queue.lock() {
        Ok(queue) => queue,
        Err(_) => return HTTP_ERROR_LOCK_POISONED,
    };
    let Some(record) = queue.pop_front() else {
        return HTTP_ERROR_NO_REQUEST;
    };
    drop(queue);

    completion_to_ffi(record, out)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_completion_wait(
    client: *mut HttpClient,
    timeout_ms: u64,
    out: *mut HttpCompletion,
) -> i32 {
    if client.is_null() || out.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }

    let client_ref = unsafe { &*client };
    let mut queue = match client_ref.inner.completion_queue.lock() {
        Ok(queue) => queue,
        Err(_) => return HTTP_ERROR_LOCK_POISONED,
    };
    if queue.is_empty() {
        let wait_result = client_ref
            .inner
            .completion_available
            .wait_timeout(queue, Duration::from_millis(timeout_ms));
        let (new_queue, _timeout) = match wait_result {
            Ok(result) => result,
            Err(_) => return HTTP_ERROR_LOCK_POISONED,
        };
        queue = new_queue;
    }
    let Some(record) = queue.pop_front() else {
        return HTTP_ERROR_NO_REQUEST;
    };
    drop(queue);

    completion_to_ffi(record, out)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_completion_free(completion: *mut HttpCompletion) {
    if completion.is_null() {
        return;
    }

    let owner = unsafe { (*completion).body.owner };
    if owner.is_null() {
        return;
    }

    unsafe {
        drop(Box::from_raw(owner as *mut CompletionAllocation));
        (*completion).body.owner = core::ptr::null_mut();
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_json_owned_value_free(value: *mut HttpJsonOwnedValue) {
    if value.is_null() {
        return;
    }

    let owner = unsafe { (*value).owner };
    if owner.is_null() {
        return;
    }

    unsafe {
        drop(Box::from_raw(owner as *mut JsonFfiAllocation));
        (*value).owner = core::ptr::null_mut();
        (*value).value = HttpJsonValue::null();
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_stream_new(out_stream_id: *mut u64) -> i32 {
    if out_stream_id.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }

    let stream_id = match create_stream() {
        Ok(stream_id) => stream_id,
        Err(code) => return code,
    };
    unsafe {
        out_stream_id.write(stream_id);
    }
    HTTP_SUCCESS
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_stream_write(stream_id: u64, chunk: *const ByteSlice) -> i32 {
    if chunk.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }
    let data = match unsafe { copy_byte_slice(*chunk) } {
        Ok(data) => data,
        Err(code) => return code,
    };

    queue_stream_chunk(
        stream_id,
        StreamChunkRecord {
            stream_id,
            operation_id: 0,
            chunk_kind: HTTP_STREAM_CHUNK_DATA,
            data,
            error_code: HTTP_SUCCESS,
            error_message: Vec::new(),
        },
    )
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_stream_finish(stream_id: u64) -> i32 {
    queue_stream_chunk(
        stream_id,
        StreamChunkRecord {
            stream_id,
            operation_id: 0,
            chunk_kind: HTTP_STREAM_CHUNK_END,
            data: Vec::new(),
            error_code: HTTP_SUCCESS,
            error_message: Vec::new(),
        },
    )
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_stream_cancel(stream_id: u64) -> i32 {
    queue_stream_chunk(
        stream_id,
        StreamChunkRecord {
            stream_id,
            operation_id: 0,
            chunk_kind: HTTP_STREAM_CHUNK_CANCELLED,
            data: Vec::new(),
            error_code: HTTP_ERROR_INVALID_ARGUMENT,
            error_message: b"stream cancelled".to_vec(),
        },
    )
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_stream_poll(stream_id: u64, out: *mut HttpStreamChunk) -> i32 {
    if out.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }
    let stream = match get_stream(stream_id) {
        Ok(stream) => stream,
        Err(code) => return code,
    };
    let mut queue = match stream.queue.lock() {
        Ok(queue) => queue,
        Err(_) => return HTTP_ERROR_LOCK_POISONED,
    };
    let Some(record) = queue.pop_front() else {
        return HTTP_ERROR_NO_REQUEST;
    };
    drop(queue);
    stream_chunk_to_ffi(record, out)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_stream_wait(
    stream_id: u64,
    timeout_ms: u64,
    out: *mut HttpStreamChunk,
) -> i32 {
    if out.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }
    let stream = match get_stream(stream_id) {
        Ok(stream) => stream,
        Err(code) => return code,
    };
    let mut queue = match stream.queue.lock() {
        Ok(queue) => queue,
        Err(_) => return HTTP_ERROR_LOCK_POISONED,
    };
    if queue.is_empty() {
        let wait_result = stream
            .available
            .wait_timeout(queue, Duration::from_millis(timeout_ms));
        let (new_queue, _timeout) = match wait_result {
            Ok(result) => result,
            Err(_) => return HTTP_ERROR_LOCK_POISONED,
        };
        queue = new_queue;
    }
    let Some(record) = queue.pop_front() else {
        return HTTP_ERROR_NO_REQUEST;
    };
    drop(queue);
    stream_chunk_to_ffi(record, out)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_stream_chunk_free(chunk: *mut HttpStreamChunk) {
    if chunk.is_null() {
        return;
    }

    let owner = unsafe { (*chunk).data.owner };
    if owner.is_null() {
        return;
    }

    unsafe {
        drop(Box::from_raw(owner as *mut StreamChunkAllocation));
        (*chunk).data.owner = core::ptr::null_mut();
    }
}

fn websocket_pop_message(
    websocket_id: u64,
    timeout_ms: Option<u64>,
) -> Result<WebSocketMessageRecord, i32> {
    let websocket = get_websocket(websocket_id)?;
    let mut queue = websocket
        .queue
        .lock()
        .map_err(|_| HTTP_ERROR_LOCK_POISONED)?;
    if queue.is_empty() {
        if let Some(timeout_ms) = timeout_ms {
            let wait_result = websocket
                .available
                .wait_timeout(queue, Duration::from_millis(timeout_ms));
            let (new_queue, _timeout) = wait_result.map_err(|_| HTTP_ERROR_LOCK_POISONED)?;
            queue = new_queue;
        }
    }
    let record = queue.pop_front().ok_or(HTTP_ERROR_NO_REQUEST)?;
    if matches!(
        record.message_kind,
        HTTP_WEBSOCKET_MESSAGE_CLOSE | HTTP_WEBSOCKET_MESSAGE_ERROR
    ) {
        remove_websocket(websocket_id);
    }
    Ok(record)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_websocket_send(
    websocket_id: u64,
    message_kind: u8,
    data: *const ByteSlice,
) -> i32 {
    if data.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }
    let bytes = match unsafe { copy_byte_slice(*data) } {
        Ok(bytes) => bytes,
        Err(code) => return code,
    };
    let websocket = match get_websocket(websocket_id) {
        Ok(websocket) => websocket,
        Err(code) => return code,
    };
    let outbound = WebSocketOutgoingMessage {
        message_kind,
        data: bytes,
    };
    if websocket.outgoing.send(outbound).is_err() {
        return HTTP_ERROR_INVALID_ARGUMENT;
    }
    HTTP_SUCCESS
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_websocket_close(websocket_id: u64) -> i32 {
    let websocket = match get_websocket(websocket_id) {
        Ok(websocket) => websocket,
        Err(code) => return code,
    };
    let outbound = WebSocketOutgoingMessage {
        message_kind: HTTP_WEBSOCKET_MESSAGE_CLOSE,
        data: Vec::new(),
    };
    if websocket.outgoing.send(outbound).is_err() {
        return HTTP_ERROR_INVALID_ARGUMENT;
    }
    HTTP_SUCCESS
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_websocket_poll(
    websocket_id: u64,
    out: *mut HttpWebSocketMessage,
) -> i32 {
    if out.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }
    let record = match websocket_pop_message(websocket_id, None) {
        Ok(record) => record,
        Err(code) => return code,
    };
    websocket_message_to_ffi(record, out)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_websocket_wait(
    websocket_id: u64,
    timeout_ms: u64,
    out: *mut HttpWebSocketMessage,
) -> i32 {
    if out.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }
    let record = match websocket_pop_message(websocket_id, Some(timeout_ms)) {
        Ok(record) => record,
        Err(code) => return code,
    };
    websocket_message_to_ffi(record, out)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_websocket_message_free(message: *mut HttpWebSocketMessage) {
    if message.is_null() {
        return;
    }

    let owner = unsafe { (*message).data.owner };
    if owner.is_null() {
        return;
    }

    unsafe {
        drop(Box::from_raw(owner as *mut WebSocketMessageAllocation));
        (*message).data.owner = core::ptr::null_mut();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reports_current_abi_info() {
        let mut info = HttpAbiInfo {
            abi_version: 0,
            feature_flags: 0,
            byte_slice_size: 0,
            owned_buffer_size: 0,
            request_event_size: 0,
            response_size: 0,
            route_spec_size: 0,
            stream_chunk_size: 0,
            websocket_message_size: 0,
            client_request_size: 0,
            completion_size: 0,
            json_value_size: 0,
            json_member_size: 0,
            json_owned_value_size: 0,
            trace_value_size: 0,
            trace_field_size: 0,
            trace_record_size: 0,
            trace_owned_record_size: 0,
            trace_config_size: 0,
            trace_state_size: 0,
            trace_emit_event_size: 0,
            trace_emit_span_size: 0,
        };

        let code = unsafe { http_abi_info(&mut info) };

        assert_eq!(code, HTTP_SUCCESS);
        assert_eq!(info.abi_version, HTTP_ABI_VERSION);
        assert_eq!(info.byte_slice_size, size_of::<ByteSlice>());
        assert_eq!(info.owned_buffer_size, size_of::<OwnedBuffer>());
        assert_eq!(info.request_event_size, size_of::<HttpRequestEvent>());
        assert_eq!(info.response_size, size_of::<HttpResponse>());
        assert_eq!(info.route_spec_size, size_of::<HttpRouteSpec>());
        assert_eq!(info.stream_chunk_size, size_of::<HttpStreamChunk>());
        assert_eq!(
            info.websocket_message_size,
            size_of::<HttpWebSocketMessage>()
        );
        assert_eq!(info.client_request_size, size_of::<HttpClientRequest>());
        assert_eq!(info.completion_size, size_of::<HttpCompletion>());
        assert_eq!(info.json_value_size, size_of::<HttpJsonValue>());
        assert_eq!(info.json_member_size, size_of::<HttpJsonMember>());
        assert_eq!(info.json_owned_value_size, size_of::<HttpJsonOwnedValue>());
        assert_eq!(info.trace_value_size, size_of::<HttpTraceValue>());
        assert_eq!(info.trace_field_size, size_of::<HttpTraceField>());
        assert_eq!(info.trace_record_size, size_of::<HttpTraceRecord>());
        assert_eq!(
            info.trace_owned_record_size,
            size_of::<HttpTraceOwnedRecord>()
        );
        assert_eq!(info.trace_config_size, size_of::<HttpTraceConfig>());
        assert_eq!(info.trace_state_size, size_of::<HttpTraceState>());
        assert_eq!(info.trace_emit_event_size, size_of::<HttpTraceEmitEvent>());
        assert_eq!(info.trace_emit_span_size, size_of::<HttpTraceEmitSpan>());
    }

    #[test]
    fn rejects_null_abi_info_pointer() {
        let code = unsafe { http_abi_info(core::ptr::null_mut()) };

        assert_eq!(code, HTTP_ERROR_NULL_POINTER);
    }

    fn byte_slice(bytes: &[u8]) -> ByteSlice {
        ByteSlice {
            ptr: bytes.as_ptr(),
            len: bytes.len(),
        }
    }

    #[test]
    fn swaps_route_table_and_reports_version() {
        let mut server = core::ptr::null_mut();
        let new_code = unsafe { http_server_new(&mut server) };
        assert_eq!(new_code, HTTP_SUCCESS);

        let method = byte_slice(b"GET");
        let methods = [method];
        let route = HttpRouteSpec {
            route_id: 1,
            name: byte_slice(b"users-show"),
            handler_id: 1,
            methods: methods.as_ptr(),
            method_count: methods.len(),
            path_pattern: byte_slice(b"/users/:id"),
            host_pattern: byte_slice(b""),
            priority: 0,
        };

        let swap_code = unsafe { http_routes_swap(server, &route, 1, 7) };
        assert_eq!(swap_code, HTTP_SUCCESS);

        let mut version = 0;
        let version_code = unsafe { http_routes_current_version(server, &mut version) };
        assert_eq!(version_code, HTTP_SUCCESS);
        assert_eq!(version, 7);

        unsafe {
            http_server_free(server);
        }
    }

    #[test]
    fn rejects_duplicate_route_names_without_swapping() {
        let mut server = core::ptr::null_mut();
        let new_code = unsafe { http_server_new(&mut server) };
        assert_eq!(new_code, HTTP_SUCCESS);

        let method = byte_slice(b"GET");
        let methods = [method];
        let routes = [
            HttpRouteSpec {
                route_id: 1,
                name: byte_slice(b"duplicate"),
                handler_id: 1,
                methods: methods.as_ptr(),
                method_count: methods.len(),
                path_pattern: byte_slice(b"/one"),
                host_pattern: byte_slice(b""),
                priority: 0,
            },
            HttpRouteSpec {
                route_id: 2,
                name: byte_slice(b"duplicate"),
                handler_id: 2,
                methods: methods.as_ptr(),
                method_count: methods.len(),
                path_pattern: byte_slice(b"/two"),
                host_pattern: byte_slice(b""),
                priority: 0,
            },
        ];

        let swap_code = unsafe { http_routes_swap(server, routes.as_ptr(), routes.len(), 8) };
        assert_eq!(swap_code, HTTP_ERROR_DUPLICATE_ROUTE_NAME);

        let mut version = 99;
        let version_code = unsafe { http_routes_current_version(server, &mut version) };
        assert_eq!(version_code, HTTP_SUCCESS);
        assert_eq!(version, 0);

        unsafe {
            http_server_free(server);
        }
    }
}
