use core::ffi::c_void;
use core::fmt;
use core::slice;
use std::collections::{HashMap, VecDeque, hash_map::DefaultHasher};
use std::env;
use std::hash::{Hash, Hasher};
use std::io::{self, Write};
use std::sync::atomic::{AtomicBool, AtomicPtr, AtomicU8, AtomicU64, AtomicUsize, Ordering};
use std::sync::{Arc, Condvar, Mutex, OnceLock};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use tracing::field::{Field, Visit};
use tracing::span::{Attributes, Id, Record};
use tracing::{Event, Metadata, Subscriber};
use tracing_subscriber::filter::EnvFilter;
use tracing_subscriber::fmt::MakeWriter as TraceMakeWriter;
use tracing_subscriber::layer::{Context, SubscriberExt};
use tracing_subscriber::registry::LookupSpan;
use tracing_subscriber::{Layer, Registry, reload};

use crate::abi::*;

const DEFAULT_TRACE_CAPACITY: usize = 16_384;
const LISP_TARGET: &str = "http_lisp.lisp";

type FilterHandle = reload::Handle<EnvFilter, Registry>;

#[derive(Clone, Debug, PartialEq)]
pub(crate) enum TraceValueData {
    Null,
    Bool(bool),
    I64(i64),
    U64(u64),
    I128(i128),
    U128(u128),
    F64(f64),
    String(Vec<u8>),
    Bytes(Vec<u8>),
    Debug(Vec<u8>),
    Error(Vec<u8>),
    Array(Vec<TraceValueData>),
    Object(Vec<TraceFieldData>),
}

#[derive(Clone, Debug, PartialEq)]
pub(crate) struct TraceFieldData {
    name: Vec<u8>,
    value: TraceValueData,
}

#[derive(Clone, Debug, PartialEq)]
pub(crate) struct TraceRecordData {
    record_id: u64,
    record_kind: u8,
    level: u8,
    unix_time_nanos: u64,
    monotonic_nanos: u64,
    elapsed_nanos: u64,
    thread_id: u64,
    thread_name: Vec<u8>,
    target: Vec<u8>,
    name: Vec<u8>,
    module_path: Vec<u8>,
    file: Vec<u8>,
    line: u32,
    span_id: u64,
    parent_span_id: u64,
    follows_span_id: u64,
    fields: Vec<TraceFieldData>,
    current_spans: Vec<u64>,
}

#[derive(Debug, Default)]
struct TraceQueue {
    records: VecDeque<TraceRecordData>,
}

#[derive(Debug, Default)]
struct TraceOutputQueue {
    chunks: VecDeque<Vec<u8>>,
}

#[derive(Debug)]
struct TraceBridgeState {
    started: Instant,
    queue: Mutex<TraceQueue>,
    available: Condvar,
    output_queue: Mutex<TraceOutputQueue>,
    output_available: Condvar,
    next_record_id: AtomicU64,
    next_lisp_span_id: AtomicU64,
    installed: AtomicBool,
    running: AtomicBool,
    capacity: AtomicUsize,
    overflow_policy: AtomicU8,
    fmt_mode: AtomicU8,
    fmt_output: AtomicU8,
    capture_mask: AtomicU64,
    include_current_spans: AtomicBool,
    total_records: AtomicU64,
    dropped_records: AtomicU64,
    dropped_newest: AtomicU64,
    dropped_oldest: AtomicU64,
}

impl Default for TraceBridgeState {
    fn default() -> Self {
        Self {
            started: Instant::now(),
            queue: Mutex::new(TraceQueue::default()),
            available: Condvar::new(),
            output_queue: Mutex::new(TraceOutputQueue::default()),
            output_available: Condvar::new(),
            next_record_id: AtomicU64::new(1),
            next_lisp_span_id: AtomicU64::new(1_u64 << 63),
            installed: AtomicBool::new(false),
            running: AtomicBool::new(false),
            capacity: AtomicUsize::new(DEFAULT_TRACE_CAPACITY),
            overflow_policy: AtomicU8::new(HTTP_TRACE_OVERFLOW_DROP_NEWEST),
            fmt_mode: AtomicU8::new(HTTP_TRACE_FMT_OFF),
            fmt_output: AtomicU8::new(HTTP_TRACE_FMT_OUTPUT_STDERR),
            capture_mask: AtomicU64::new(HTTP_TRACE_CAPTURE_ALL),
            include_current_spans: AtomicBool::new(false),
            total_records: AtomicU64::new(0),
            dropped_records: AtomicU64::new(0),
            dropped_newest: AtomicU64::new(0),
            dropped_oldest: AtomicU64::new(0),
        }
    }
}

#[derive(Clone, Debug)]
struct HttpLispLayer {
    state: Arc<TraceBridgeState>,
}

#[derive(Clone, Debug)]
struct TraceFmtMakeWriter {
    state: Arc<TraceBridgeState>,
    mode: u8,
}

#[derive(Debug)]
struct TraceFmtWriter {
    state: Arc<TraceBridgeState>,
    mode: u8,
    stderr: io::Stderr,
    bytes: Vec<u8>,
}

impl<'writer> TraceMakeWriter<'writer> for TraceFmtMakeWriter {
    type Writer = TraceFmtWriter;

    fn make_writer(&'writer self) -> Self::Writer {
        TraceFmtWriter {
            state: Arc::clone(&self.state),
            mode: self.mode,
            stderr: io::stderr(),
            bytes: Vec::new(),
        }
    }
}

impl Write for TraceFmtWriter {
    fn write(&mut self, buf: &[u8]) -> io::Result<usize> {
        if self.state.fmt_mode.load(Ordering::Relaxed) != self.mode {
            return Ok(buf.len());
        }
        let output = self.state.fmt_output.load(Ordering::Relaxed);
        if output & HTTP_TRACE_FMT_OUTPUT_QUEUE != 0 {
            self.bytes.extend_from_slice(buf);
        }
        if output & HTTP_TRACE_FMT_OUTPUT_STDERR != 0 {
            self.stderr.write_all(buf)?;
        }
        Ok(buf.len())
    }

    fn flush(&mut self) -> io::Result<()> {
        self.stderr.flush()
    }
}

impl Drop for TraceFmtWriter {
    fn drop(&mut self) {
        if !self.bytes.is_empty() {
            let bytes = core::mem::take(&mut self.bytes);
            queue_trace_output(&self.state, bytes);
        }
    }
}

#[derive(Clone, Copy, Debug)]
struct SpanTiming {
    started: Instant,
}

#[derive(Debug, Default)]
struct TraceFfiAllocation {
    buffers: Vec<Box<[u8]>>,
    value_arrays: Vec<Box<[HttpTraceValue]>>,
    field_arrays: Vec<Box<[HttpTraceField]>>,
    span_arrays: Vec<Box<[u64]>>,
}

#[derive(Debug)]
struct TraceConfigData {
    filter: String,
    regex: bool,
    capacity: usize,
    overflow_policy: u8,
    fmt_mode: u8,
    fmt_output: u8,
    capture_mask: u64,
    include_current_spans: bool,
}

#[derive(Debug)]
pub struct HttpTraceSpanHandle {
    id: u64,
    span: tracing::Span,
    target: Vec<u8>,
    name: Vec<u8>,
    level: u8,
    fields: Vec<TraceFieldData>,
    started: Instant,
}

#[derive(Debug)]
struct HttpTraceSpanEntry {
    span_id: u64,
    target: Vec<u8>,
    name: Vec<u8>,
    level: u8,
    _entered: tracing::span::EnteredSpan,
}

#[derive(Clone, Debug, Eq, Hash, PartialEq)]
struct DynamicCallsiteKey {
    kind: u8,
    level: u8,
    target: Vec<u8>,
    name: Vec<u8>,
    field_names: Vec<Vec<u8>>,
}

#[derive(Debug)]
struct DynamicTraceCallsite {
    metadata: AtomicPtr<Metadata<'static>>,
}

impl tracing::callsite::Callsite for DynamicTraceCallsite {
    fn set_interest(&self, _interest: tracing::subscriber::Interest) {}

    fn metadata(&self) -> &Metadata<'_> {
        let metadata = self.metadata.load(Ordering::Acquire);
        // Dynamic callsites are initialized before they are registered or used.
        unsafe { &*metadata }
    }
}

#[derive(Clone)]
struct TraceValueDebug(TraceValueData);

impl fmt::Debug for TraceValueDebug {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        fmt_trace_value(&self.0, formatter)
    }
}

static TRACE_STATE: OnceLock<Arc<TraceBridgeState>> = OnceLock::new();
static FILTER_HANDLE: OnceLock<Mutex<Option<FilterHandle>>> = OnceLock::new();
static DYNAMIC_CALLSITES: OnceLock<Mutex<HashMap<DynamicCallsiteKey, &'static Metadata<'static>>>> =
    OnceLock::new();

fn trace_state() -> Arc<TraceBridgeState> {
    Arc::clone(TRACE_STATE.get_or_init(|| Arc::new(TraceBridgeState::default())))
}

fn filter_handle() -> &'static Mutex<Option<FilterHandle>> {
    FILTER_HANDLE.get_or_init(|| Mutex::new(None))
}

fn dynamic_callsites() -> &'static Mutex<HashMap<DynamicCallsiteKey, &'static Metadata<'static>>> {
    DYNAMIC_CALLSITES.get_or_init(|| Mutex::new(HashMap::new()))
}

fn duration_nanos_u64(duration: Duration) -> u64 {
    match u64::try_from(duration.as_nanos()) {
        Ok(value) => value,
        Err(_) => u64::MAX,
    }
}

fn unix_time_nanos() -> u64 {
    match SystemTime::now().duration_since(UNIX_EPOCH) {
        Ok(duration) => duration_nanos_u64(duration),
        Err(_) => 0,
    }
}

fn thread_id_u64() -> u64 {
    let mut hasher = DefaultHasher::new();
    std::thread::current().id().hash(&mut hasher);
    hasher.finish()
}

fn current_thread_name() -> Vec<u8> {
    std::thread::current()
        .name()
        .unwrap_or_default()
        .as_bytes()
        .to_vec()
}

fn level_to_code(level: &tracing::Level) -> u8 {
    match *level {
        tracing::Level::TRACE => HTTP_TRACE_LEVEL_TRACE,
        tracing::Level::DEBUG => HTTP_TRACE_LEVEL_DEBUG,
        tracing::Level::INFO => HTTP_TRACE_LEVEL_INFO,
        tracing::Level::WARN => HTTP_TRACE_LEVEL_WARN,
        tracing::Level::ERROR => HTTP_TRACE_LEVEL_ERROR,
    }
}

fn code_to_level(level: u8) -> tracing::Level {
    match level {
        HTTP_TRACE_LEVEL_TRACE => tracing::Level::TRACE,
        HTTP_TRACE_LEVEL_DEBUG => tracing::Level::DEBUG,
        HTTP_TRACE_LEVEL_WARN => tracing::Level::WARN,
        HTTP_TRACE_LEVEL_ERROR => tracing::Level::ERROR,
        _ => tracing::Level::INFO,
    }
}

fn metadata_kind(kind: u8) -> tracing::metadata::Kind {
    match kind {
        HTTP_TRACE_RECORD_EVENT => tracing::metadata::Kind::EVENT,
        _ => tracing::metadata::Kind::SPAN,
    }
}

fn metadata_from_lisp_bridge(metadata: &Metadata<'_>) -> bool {
    metadata.module_path() == Some(module_path!()) && metadata.file() == Some(file!())
}

fn capture_bit(record_kind: u8) -> u64 {
    match record_kind {
        HTTP_TRACE_RECORD_EVENT => HTTP_TRACE_CAPTURE_EVENTS,
        HTTP_TRACE_RECORD_SPAN_NEW => HTTP_TRACE_CAPTURE_SPAN_NEW,
        HTTP_TRACE_RECORD_SPAN_RECORD => HTTP_TRACE_CAPTURE_SPAN_RECORD,
        HTTP_TRACE_RECORD_SPAN_FOLLOWS_FROM => HTTP_TRACE_CAPTURE_FOLLOWS_FROM,
        HTTP_TRACE_RECORD_SPAN_ENTER => HTTP_TRACE_CAPTURE_ENTER,
        HTTP_TRACE_RECORD_SPAN_EXIT => HTTP_TRACE_CAPTURE_EXIT,
        HTTP_TRACE_RECORD_SPAN_CLOSE => HTTP_TRACE_CAPTURE_CLOSE,
        _ => 0,
    }
}

fn span_id_to_u64(id: &Id) -> u64 {
    id.clone().into_u64()
}

fn metadata_record_base(metadata: &Metadata<'_>, record_kind: u8) -> TraceRecordData {
    TraceRecordData {
        record_id: 0,
        record_kind,
        level: level_to_code(metadata.level()),
        unix_time_nanos: 0,
        monotonic_nanos: 0,
        elapsed_nanos: 0,
        thread_id: 0,
        thread_name: Vec::new(),
        target: metadata.target().as_bytes().to_vec(),
        name: metadata.name().as_bytes().to_vec(),
        module_path: metadata
            .module_path()
            .unwrap_or_default()
            .as_bytes()
            .to_vec(),
        file: metadata.file().unwrap_or_default().as_bytes().to_vec(),
        line: metadata.line().unwrap_or_default(),
        span_id: 0,
        parent_span_id: 0,
        follows_span_id: 0,
        fields: Vec::new(),
        current_spans: Vec::new(),
    }
}

fn fill_record_runtime_fields(state: &TraceBridgeState, record: &mut TraceRecordData) {
    record.record_id = state.next_record_id.fetch_add(1, Ordering::Relaxed);
    record.unix_time_nanos = unix_time_nanos();
    record.monotonic_nanos = duration_nanos_u64(state.started.elapsed());
    record.thread_id = thread_id_u64();
    record.thread_name = current_thread_name();
}

fn drop_newest(state: &TraceBridgeState) {
    state.dropped_records.fetch_add(1, Ordering::Relaxed);
    state.dropped_newest.fetch_add(1, Ordering::Relaxed);
}

fn queue_trace_record(state: &TraceBridgeState, mut record: TraceRecordData) {
    if !state.running.load(Ordering::SeqCst) {
        return;
    }
    if capture_bit(record.record_kind) & state.capture_mask.load(Ordering::Relaxed) == 0 {
        return;
    }
    fill_record_runtime_fields(state, &mut record);
    let capacity = state.capacity.load(Ordering::Relaxed).max(1);
    let mut queue = match state.queue.lock() {
        Ok(queue) => queue,
        Err(_) => return,
    };
    while queue.records.len() >= capacity {
        match state.overflow_policy.load(Ordering::Relaxed) {
            HTTP_TRACE_OVERFLOW_DROP_OLDEST => {
                let _dropped = queue.records.pop_front();
                state.dropped_records.fetch_add(1, Ordering::Relaxed);
                state.dropped_oldest.fetch_add(1, Ordering::Relaxed);
                break;
            }
            HTTP_TRACE_OVERFLOW_BLOCK => {
                if !state.running.load(Ordering::SeqCst) {
                    return;
                }
                queue = match state.available.wait(queue) {
                    Ok(queue) => queue,
                    Err(_) => return,
                };
            }
            _ => {
                drop_newest(state);
                return;
            }
        }
    }
    queue.records.push_back(record);
    state.total_records.fetch_add(1, Ordering::Relaxed);
    state.available.notify_one();
}

fn queue_global_trace_record(record: TraceRecordData) {
    let state = trace_state();
    queue_trace_record(&state, record);
}

fn queue_trace_output(state: &TraceBridgeState, bytes: Vec<u8>) {
    if bytes.is_empty() || !state.running.load(Ordering::SeqCst) {
        return;
    }
    let capacity = state.capacity.load(Ordering::Relaxed).max(1);
    let mut queue = match state.output_queue.lock() {
        Ok(queue) => queue,
        Err(_) => return,
    };
    while queue.chunks.len() >= capacity {
        let _dropped = queue.chunks.pop_front();
    }
    queue.chunks.push_back(bytes);
    state.output_available.notify_one();
}

fn fmt_utf8_bytes(bytes: &[u8], formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
    match core::str::from_utf8(bytes) {
        Ok(value) => fmt::Debug::fmt(value, formatter),
        Err(_) => formatter.debug_list().entries(bytes).finish(),
    }
}

fn fmt_trace_value(value: &TraceValueData, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
    match value {
        TraceValueData::Null => formatter.write_str("null"),
        TraceValueData::Bool(value) => fmt::Debug::fmt(value, formatter),
        TraceValueData::I64(value) => fmt::Debug::fmt(value, formatter),
        TraceValueData::U64(value) => fmt::Debug::fmt(value, formatter),
        TraceValueData::I128(value) => fmt::Debug::fmt(value, formatter),
        TraceValueData::U128(value) => fmt::Debug::fmt(value, formatter),
        TraceValueData::F64(value) => fmt::Debug::fmt(value, formatter),
        TraceValueData::String(bytes)
        | TraceValueData::Debug(bytes)
        | TraceValueData::Error(bytes) => fmt_utf8_bytes(bytes, formatter),
        TraceValueData::Bytes(bytes) => formatter.debug_list().entries(bytes).finish(),
        TraceValueData::Array(values) => {
            let mut list = formatter.debug_list();
            for value in values {
                list.entry(&TraceValueDebug(value.clone()));
            }
            list.finish()
        }
        TraceValueData::Object(fields) => {
            let mut map = formatter.debug_map();
            for field in fields {
                let name = String::from_utf8_lossy(&field.name);
                map.entry(&name, &TraceValueDebug(field.value.clone()));
            }
            map.finish()
        }
    }
}

fn trace_value_to_tracing_value(value: &TraceValueData) -> Box<dyn tracing::field::Value> {
    match value {
        TraceValueData::Bool(value) => Box::new(*value),
        TraceValueData::I64(value) => Box::new(*value),
        TraceValueData::U64(value) => Box::new(*value),
        TraceValueData::I128(value) => Box::new(*value),
        TraceValueData::U128(value) => Box::new(*value),
        TraceValueData::F64(value) => Box::new(*value),
        TraceValueData::String(bytes)
        | TraceValueData::Debug(bytes)
        | TraceValueData::Error(bytes) => Box::new(String::from_utf8_lossy(bytes).into_owned()),
        TraceValueData::Bytes(_) | TraceValueData::Array(_) | TraceValueData::Object(_) => {
            Box::new(tracing::field::debug(TraceValueDebug(value.clone())))
        }
        TraceValueData::Null => Box::new(String::from("null")),
    }
}

fn push_unique_field_name(names: &mut Vec<Vec<u8>>, name: &[u8]) -> Vec<u8> {
    let mut candidate = if name.is_empty() {
        b"field".to_vec()
    } else {
        name.to_vec()
    };
    if !names.iter().any(|existing| existing == &candidate) {
        names.push(candidate.clone());
        return candidate;
    }
    let base = candidate.clone();
    let mut suffix = 2_u64;
    loop {
        candidate = base.clone();
        candidate.extend_from_slice(b"_");
        candidate.extend_from_slice(suffix.to_string().as_bytes());
        if !names.iter().any(|existing| existing == &candidate) {
            names.push(candidate.clone());
            return candidate;
        }
        suffix += 1;
    }
}

fn tracing_field_values(
    message: Option<&str>,
    fields: &[TraceFieldData],
) -> (Vec<Vec<u8>>, Vec<Box<dyn tracing::field::Value>>) {
    let mut names = Vec::with_capacity(fields.len() + usize::from(message.is_some()));
    let mut values: Vec<Box<dyn tracing::field::Value>> =
        Vec::with_capacity(fields.len() + usize::from(message.is_some()));
    if let Some(message) = message {
        push_unique_field_name(&mut names, b"message");
        values.push(Box::new(message.to_owned()));
    }
    for field in fields {
        push_unique_field_name(&mut names, &field.name);
        values.push(trace_value_to_tracing_value(&field.value));
    }
    (names, values)
}

fn leak_string(bytes: &[u8], default: &str) -> &'static str {
    let value = String::from_utf8_lossy(bytes);
    if value.is_empty() {
        Box::leak(default.to_owned().into_boxed_str())
    } else {
        Box::leak(value.into_owned().into_boxed_str())
    }
}

fn dynamic_metadata(
    kind: u8,
    level: u8,
    target: &[u8],
    name: &[u8],
    field_names: &[Vec<u8>],
) -> Result<&'static Metadata<'static>, i32> {
    let key = DynamicCallsiteKey {
        kind,
        level,
        target: target.to_vec(),
        name: name.to_vec(),
        field_names: field_names.to_vec(),
    };
    let mut cache = dynamic_callsites()
        .lock()
        .map_err(|_| HTTP_ERROR_LOCK_POISONED)?;
    if let Some(metadata) = cache.get(&key) {
        return Ok(*metadata);
    }
    let callsite = Box::leak(Box::new(DynamicTraceCallsite {
        metadata: AtomicPtr::new(core::ptr::null_mut()),
    }));
    let callsite_ref: &'static dyn tracing::callsite::Callsite = callsite;
    let static_field_names: Vec<&'static str> = field_names
        .iter()
        .map(|name| leak_string(name, "field"))
        .collect();
    let field_set = tracing::field::FieldSet::new(
        Box::leak(static_field_names.into_boxed_slice()),
        tracing::callsite::Identifier(callsite_ref),
    );
    let default_name = if kind == HTTP_TRACE_RECORD_EVENT {
        "lisp.event"
    } else {
        "lisp.span"
    };
    let metadata = Box::leak(Box::new(Metadata::new(
        leak_string(name, default_name),
        leak_string(target, LISP_TARGET),
        code_to_level(level),
        Some(file!()),
        Some(line!()),
        Some(module_path!()),
        field_set,
        metadata_kind(kind),
    )));
    callsite
        .metadata
        .store(metadata as *mut Metadata<'static>, Ordering::Release);
    tracing::callsite::register(callsite_ref);
    cache.insert(key, metadata);
    Ok(metadata)
}

fn dispatch_lisp_event_to_tracing(
    level: u8,
    target: &[u8],
    name: &[u8],
    parent_span_id: u64,
    fields: &[TraceFieldData],
) -> Result<(), i32> {
    let message = String::from_utf8_lossy(name);
    let (field_names, values) = tracing_field_values(Some(&message), fields);
    let metadata = dynamic_metadata(HTTP_TRACE_RECORD_EVENT, level, target, name, &field_names)?;
    let value_refs: Vec<Option<&dyn tracing::field::Value>> = values
        .iter()
        .map(|value| Some(&**value as &dyn tracing::field::Value))
        .collect();
    let value_set = metadata.fields().value_set_all(&value_refs);
    if parent_span_id == 0 {
        Event::dispatch(metadata, &value_set);
    } else {
        Event::child_of(Id::from_u64(parent_span_id), metadata, &value_set);
    }
    Ok(())
}

fn create_lisp_span(
    level: u8,
    target: &[u8],
    name: &[u8],
    parent_span_id: u64,
    follows_span_id: u64,
    fields: &[TraceFieldData],
) -> Result<tracing::Span, i32> {
    let (field_names, values) = tracing_field_values(None, fields);
    let metadata = dynamic_metadata(
        HTTP_TRACE_RECORD_SPAN_NEW,
        level,
        target,
        name,
        &field_names,
    )?;
    let value_refs: Vec<Option<&dyn tracing::field::Value>> = values
        .iter()
        .map(|value| Some(&**value as &dyn tracing::field::Value))
        .collect();
    let value_set = metadata.fields().value_set_all(&value_refs);
    let span = if parent_span_id == 0 {
        tracing::Span::new(metadata, &value_set)
    } else {
        tracing::Span::child_of(Id::from_u64(parent_span_id), metadata, &value_set)
    };
    if follows_span_id != 0 {
        span.follows_from(Id::from_u64(follows_span_id));
    }
    Ok(span)
}

fn record_lisp_span_to_tracing(span: &tracing::Span, fields: &[TraceFieldData]) -> Result<(), i32> {
    if fields.is_empty() {
        return Ok(());
    }
    let (field_names, values) = tracing_field_values(None, fields);
    let (level, target, name) = match span.metadata() {
        Some(metadata) => (
            level_to_code(metadata.level()),
            metadata.target().as_bytes().to_vec(),
            metadata.name().as_bytes().to_vec(),
        ),
        None => (HTTP_TRACE_LEVEL_INFO, Vec::new(), b"lisp.span".to_vec()),
    };
    let metadata = dynamic_metadata(
        HTTP_TRACE_RECORD_SPAN_RECORD,
        level,
        &target,
        &name,
        &field_names,
    )?;
    let value_refs: Vec<Option<&dyn tracing::field::Value>> = values
        .iter()
        .map(|value| Some(&**value as &dyn tracing::field::Value))
        .collect();
    let value_set = metadata.fields().value_set_all(&value_refs);
    span.record_all(&value_set);
    Ok(())
}

fn lisp_record_base(record_kind: u8, level: u8, target: Vec<u8>, name: Vec<u8>) -> TraceRecordData {
    TraceRecordData {
        record_id: 0,
        record_kind,
        level,
        unix_time_nanos: 0,
        monotonic_nanos: 0,
        elapsed_nanos: 0,
        thread_id: 0,
        thread_name: Vec::new(),
        target,
        name,
        module_path: b"http_lisp".to_vec(),
        file: Vec::new(),
        line: 0,
        span_id: 0,
        parent_span_id: 0,
        follows_span_id: 0,
        fields: Vec::new(),
        current_spans: Vec::new(),
    }
}

#[derive(Debug, Default)]
struct TraceFieldVisitor {
    fields: Vec<TraceFieldData>,
}

impl TraceFieldVisitor {
    fn push(&mut self, field: &Field, value: TraceValueData) {
        self.fields.push(TraceFieldData {
            name: field.name().as_bytes().to_vec(),
            value,
        });
    }

    fn take_message_name(&mut self) -> Option<Vec<u8>> {
        let position = self
            .fields
            .iter()
            .position(|field| field.name == b"message")?;
        let name = match &self.fields[position].value {
            TraceValueData::String(bytes)
            | TraceValueData::Debug(bytes)
            | TraceValueData::Error(bytes) => Some(bytes.clone()),
            _ => None,
        }?;
        self.fields.remove(position);
        Some(name)
    }
}

impl Visit for TraceFieldVisitor {
    fn record_debug(&mut self, field: &Field, value: &dyn fmt::Debug) {
        self.push(
            field,
            TraceValueData::Debug(format!("{value:?}").into_bytes()),
        );
    }

    fn record_bool(&mut self, field: &Field, value: bool) {
        self.push(field, TraceValueData::Bool(value));
    }

    fn record_i64(&mut self, field: &Field, value: i64) {
        self.push(field, TraceValueData::I64(value));
    }

    fn record_u64(&mut self, field: &Field, value: u64) {
        self.push(field, TraceValueData::U64(value));
    }

    fn record_i128(&mut self, field: &Field, value: i128) {
        self.push(field, TraceValueData::I128(value));
    }

    fn record_u128(&mut self, field: &Field, value: u128) {
        self.push(field, TraceValueData::U128(value));
    }

    fn record_f64(&mut self, field: &Field, value: f64) {
        self.push(field, TraceValueData::F64(value));
    }

    fn record_str(&mut self, field: &Field, value: &str) {
        self.push(field, TraceValueData::String(value.as_bytes().to_vec()));
    }

    fn record_bytes(&mut self, field: &Field, value: &[u8]) {
        self.push(field, TraceValueData::Bytes(value.to_vec()));
    }

    fn record_error(&mut self, field: &Field, value: &(dyn std::error::Error + 'static)) {
        self.push(field, TraceValueData::Error(value.to_string().into_bytes()));
    }
}

impl<S> Layer<S> for HttpLispLayer
where
    S: Subscriber + for<'lookup> LookupSpan<'lookup>,
{
    fn on_new_span(&self, attrs: &Attributes<'_>, id: &Id, ctx: Context<'_, S>) {
        let metadata = attrs.metadata();
        if metadata.target() == LISP_TARGET || metadata_from_lisp_bridge(metadata) {
            return;
        }
        let mut visitor = TraceFieldVisitor::default();
        attrs.record(&mut visitor);
        let mut record = metadata_record_base(metadata, HTTP_TRACE_RECORD_SPAN_NEW);
        record.span_id = span_id_to_u64(id);
        record.parent_span_id = attrs
            .parent()
            .map(span_id_to_u64)
            .or_else(|| {
                if attrs.is_contextual() {
                    ctx.current_span().id().map(span_id_to_u64)
                } else {
                    None
                }
            })
            .unwrap_or_default();
        record.fields = visitor.fields;
        if let Some(span) = ctx.span(id) {
            span.extensions_mut().insert(SpanTiming {
                started: Instant::now(),
            });
            if self.state.include_current_spans.load(Ordering::Relaxed) {
                record.current_spans = span
                    .scope()
                    .from_root()
                    .map(|span| span_id_to_u64(&span.id()))
                    .collect();
            }
        }
        queue_trace_record(&self.state, record);
    }

    fn on_record(&self, span: &Id, values: &Record<'_>, ctx: Context<'_, S>) {
        let Some(span_ref) = ctx.span(span) else {
            return;
        };
        let metadata = span_ref.metadata();
        if metadata.target() == LISP_TARGET || metadata_from_lisp_bridge(metadata) {
            return;
        }
        let mut visitor = TraceFieldVisitor::default();
        values.record(&mut visitor);
        let mut record = metadata_record_base(metadata, HTTP_TRACE_RECORD_SPAN_RECORD);
        record.span_id = span_id_to_u64(span);
        record.fields = visitor.fields;
        if self.state.include_current_spans.load(Ordering::Relaxed) {
            record.current_spans = span_ref
                .scope()
                .from_root()
                .map(|span| span_id_to_u64(&span.id()))
                .collect();
        }
        queue_trace_record(&self.state, record);
    }

    fn on_follows_from(&self, span: &Id, follows: &Id, ctx: Context<'_, S>) {
        let Some(span_ref) = ctx.span(span) else {
            return;
        };
        let metadata = span_ref.metadata();
        if metadata.target() == LISP_TARGET || metadata_from_lisp_bridge(metadata) {
            return;
        }
        let mut record = metadata_record_base(metadata, HTTP_TRACE_RECORD_SPAN_FOLLOWS_FROM);
        record.span_id = span_id_to_u64(span);
        record.follows_span_id = span_id_to_u64(follows);
        if self.state.include_current_spans.load(Ordering::Relaxed) {
            record.current_spans = span_ref
                .scope()
                .from_root()
                .map(|span| span_id_to_u64(&span.id()))
                .collect();
        }
        queue_trace_record(&self.state, record);
    }

    fn on_event(&self, event: &Event<'_>, ctx: Context<'_, S>) {
        let metadata = event.metadata();
        if metadata.target() == LISP_TARGET || metadata_from_lisp_bridge(metadata) {
            return;
        }
        let mut visitor = TraceFieldVisitor::default();
        event.record(&mut visitor);
        let event_name = visitor.take_message_name();
        let scoped_span_ids = ctx
            .event_scope(event)
            .map(|scope| {
                scope
                    .from_root()
                    .map(|span| span_id_to_u64(&span.id()))
                    .collect::<Vec<_>>()
            })
            .unwrap_or_default();
        let mut record = metadata_record_base(metadata, HTTP_TRACE_RECORD_EVENT);
        if let Some(event_name) = event_name {
            record.name = event_name;
        }
        record.parent_span_id = event
            .parent()
            .map(span_id_to_u64)
            .or_else(|| scoped_span_ids.last().copied())
            .unwrap_or_default();
        record.fields = visitor.fields;
        if self.state.include_current_spans.load(Ordering::Relaxed) {
            record.current_spans = scoped_span_ids;
        }
        queue_trace_record(&self.state, record);
    }

    fn on_enter(&self, id: &Id, ctx: Context<'_, S>) {
        let Some(span_ref) = ctx.span(id) else {
            return;
        };
        let metadata = span_ref.metadata();
        if metadata.target() == LISP_TARGET || metadata_from_lisp_bridge(metadata) {
            return;
        }
        let mut record = metadata_record_base(metadata, HTTP_TRACE_RECORD_SPAN_ENTER);
        record.span_id = span_id_to_u64(id);
        if self.state.include_current_spans.load(Ordering::Relaxed) {
            record.current_spans = span_ref
                .scope()
                .from_root()
                .map(|span| span_id_to_u64(&span.id()))
                .collect();
        }
        queue_trace_record(&self.state, record);
    }

    fn on_exit(&self, id: &Id, ctx: Context<'_, S>) {
        let Some(span_ref) = ctx.span(id) else {
            return;
        };
        let metadata = span_ref.metadata();
        if metadata.target() == LISP_TARGET || metadata_from_lisp_bridge(metadata) {
            return;
        }
        let mut record = metadata_record_base(metadata, HTTP_TRACE_RECORD_SPAN_EXIT);
        record.span_id = span_id_to_u64(id);
        if self.state.include_current_spans.load(Ordering::Relaxed) {
            record.current_spans = span_ref
                .scope()
                .from_root()
                .map(|span| span_id_to_u64(&span.id()))
                .collect();
        }
        queue_trace_record(&self.state, record);
    }

    fn on_close(&self, id: Id, ctx: Context<'_, S>) {
        let Some(span_ref) = ctx.span(&id) else {
            return;
        };
        let metadata = span_ref.metadata();
        if metadata.target() == LISP_TARGET || metadata_from_lisp_bridge(metadata) {
            return;
        }
        let elapsed_nanos = span_ref
            .extensions()
            .get::<SpanTiming>()
            .map(|timing| duration_nanos_u64(timing.started.elapsed()))
            .unwrap_or_default();
        let mut record = metadata_record_base(metadata, HTTP_TRACE_RECORD_SPAN_CLOSE);
        record.span_id = span_id_to_u64(&id);
        record.elapsed_nanos = elapsed_nanos;
        if self.state.include_current_spans.load(Ordering::Relaxed) {
            record.current_spans = span_ref
                .scope()
                .from_root()
                .map(|span| span_id_to_u64(&span.id()))
                .collect();
        }
        queue_trace_record(&self.state, record);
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

unsafe fn byte_slice_to_string(input: ByteSlice) -> Result<String, i32> {
    let bytes = unsafe { copy_byte_slice(input) }?;
    String::from_utf8(bytes).map_err(|_| HTTP_ERROR_INVALID_ARGUMENT)
}

unsafe fn trace_config_from_ffi(config: *const HttpTraceConfig) -> Result<TraceConfigData, i32> {
    if config.is_null() {
        return Err(HTTP_ERROR_NULL_POINTER);
    }
    let config = unsafe { *config };
    let filter = unsafe { byte_slice_to_string(config.filter) }?;
    let env_var = unsafe { byte_slice_to_string(config.env_var) }?;
    let filter = if filter.is_empty() && !env_var.is_empty() {
        match env::var(env_var) {
            Ok(value) if !value.is_empty() => value,
            _ => String::from("info"),
        }
    } else if filter.is_empty() {
        String::from("info")
    } else {
        filter
    };
    let overflow_policy = match config.overflow_policy {
        HTTP_TRACE_OVERFLOW_DROP_NEWEST
        | HTTP_TRACE_OVERFLOW_DROP_OLDEST
        | HTTP_TRACE_OVERFLOW_BLOCK => config.overflow_policy,
        _ => HTTP_TRACE_OVERFLOW_DROP_NEWEST,
    };
    let fmt_mode = match config.fmt_mode {
        HTTP_TRACE_FMT_OFF
        | HTTP_TRACE_FMT_FULL
        | HTTP_TRACE_FMT_COMPACT
        | HTTP_TRACE_FMT_PRETTY
        | HTTP_TRACE_FMT_JSON => config.fmt_mode,
        _ => HTTP_TRACE_FMT_OFF,
    };
    let fmt_output = match config.fmt_output {
        HTTP_TRACE_FMT_OUTPUT_STDERR | HTTP_TRACE_FMT_OUTPUT_QUEUE | HTTP_TRACE_FMT_OUTPUT_BOTH => {
            config.fmt_output
        }
        _ => HTTP_TRACE_FMT_OUTPUT_STDERR,
    };
    Ok(TraceConfigData {
        filter,
        regex: config.regex != 0,
        capacity: config.capacity.max(1),
        overflow_policy,
        capture_mask: config.capture_mask,
        include_current_spans: config.include_current_spans != 0,
        fmt_mode,
        fmt_output,
    })
}

fn build_filter(config: &TraceConfigData) -> Result<EnvFilter, i32> {
    tracing_subscriber::filter::EnvFilter::builder()
        .with_regex(config.regex)
        .parse(&config.filter)
        .map_err(|_| HTTP_ERROR_INVALID_ARGUMENT)
}

fn apply_config(state: &TraceBridgeState, config: &TraceConfigData) -> Result<(), i32> {
    let filter = build_filter(config)?;
    let mut handle = filter_handle()
        .lock()
        .map_err(|_| HTTP_ERROR_LOCK_POISONED)?;
    if let Some(handle) = handle.as_mut() {
        handle.reload(filter).map_err(|_| HTTP_ERROR_RUNTIME)?;
    }
    state.capacity.store(config.capacity, Ordering::Relaxed);
    state
        .overflow_policy
        .store(config.overflow_policy, Ordering::Relaxed);
    state
        .capture_mask
        .store(config.capture_mask, Ordering::Relaxed);
    state
        .include_current_spans
        .store(config.include_current_spans, Ordering::Relaxed);
    state.fmt_mode.store(config.fmt_mode, Ordering::Relaxed);
    state.fmt_output.store(config.fmt_output, Ordering::Relaxed);
    state.running.store(true, Ordering::SeqCst);
    state.available.notify_all();
    Ok(())
}

fn install_or_configure(config: TraceConfigData) -> i32 {
    let state = trace_state();
    if state.installed.load(Ordering::SeqCst) {
        return match apply_config(&state, &config) {
            Ok(()) => HTTP_SUCCESS,
            Err(code) => code,
        };
    }

    let filter = match build_filter(&config) {
        Ok(filter) => filter,
        Err(code) => return code,
    };
    let (filter_layer, handle) = reload::Layer::new(filter);
    let lisp_layer = HttpLispLayer {
        state: Arc::clone(&state),
    };
    let set_result =
        match config.fmt_mode {
            HTTP_TRACE_FMT_FULL => tracing::subscriber::set_global_default(
                tracing_subscriber::registry()
                    .with(filter_layer)
                    .with(lisp_layer)
                    .with(
                        tracing_subscriber::fmt::layer()
                            .with_ansi(false)
                            .with_writer(TraceFmtMakeWriter {
                                state: Arc::clone(&state),
                                mode: HTTP_TRACE_FMT_FULL,
                            }),
                    ),
            ),
            HTTP_TRACE_FMT_COMPACT => tracing::subscriber::set_global_default(
                tracing_subscriber::registry()
                    .with(filter_layer)
                    .with(lisp_layer)
                    .with(
                        tracing_subscriber::fmt::layer()
                            .compact()
                            .with_ansi(false)
                            .with_writer(TraceFmtMakeWriter {
                                state: Arc::clone(&state),
                                mode: HTTP_TRACE_FMT_COMPACT,
                            }),
                    ),
            ),
            HTTP_TRACE_FMT_PRETTY => tracing::subscriber::set_global_default(
                tracing_subscriber::registry()
                    .with(filter_layer)
                    .with(lisp_layer)
                    .with(
                        tracing_subscriber::fmt::layer()
                            .pretty()
                            .with_ansi(false)
                            .with_writer(TraceFmtMakeWriter {
                                state: Arc::clone(&state),
                                mode: HTTP_TRACE_FMT_PRETTY,
                            }),
                    ),
            ),
            HTTP_TRACE_FMT_JSON => tracing::subscriber::set_global_default(
                tracing_subscriber::registry()
                    .with(filter_layer)
                    .with(lisp_layer)
                    .with(tracing_subscriber::fmt::layer().json().with_writer(
                        TraceFmtMakeWriter {
                            state: Arc::clone(&state),
                            mode: HTTP_TRACE_FMT_JSON,
                        },
                    )),
            ),
            _ => tracing::subscriber::set_global_default(
                tracing_subscriber::registry()
                    .with(filter_layer)
                    .with(lisp_layer),
            ),
        };
    if set_result.is_err() {
        return HTTP_ERROR_ALREADY_RUNNING;
    }
    {
        let mut stored = match filter_handle().lock() {
            Ok(stored) => stored,
            Err(_) => return HTTP_ERROR_LOCK_POISONED,
        };
        *stored = Some(handle);
    }
    state.installed.store(true, Ordering::SeqCst);
    state.capacity.store(config.capacity, Ordering::Relaxed);
    state
        .overflow_policy
        .store(config.overflow_policy, Ordering::Relaxed);
    state
        .capture_mask
        .store(config.capture_mask, Ordering::Relaxed);
    state
        .include_current_spans
        .store(config.include_current_spans, Ordering::Relaxed);
    state.fmt_mode.store(config.fmt_mode, Ordering::Relaxed);
    state.fmt_output.store(config.fmt_output, Ordering::Relaxed);
    state.running.store(true, Ordering::SeqCst);
    state.available.notify_all();
    HTTP_SUCCESS
}

fn push_ffi_bytes(allocation: &mut TraceFfiAllocation, data: &[u8]) -> ByteSlice {
    if data.is_empty() {
        return ByteSlice {
            ptr: core::ptr::null(),
            len: 0,
        };
    }
    let boxed = data.to_vec().into_boxed_slice();
    let slice = ByteSlice {
        ptr: boxed.as_ptr(),
        len: boxed.len(),
    };
    allocation.buffers.push(boxed);
    slice
}

fn split_u128(value: u128) -> (u64, u64) {
    ((value >> 64) as u64, value as u64)
}

fn trace_value_to_ffi(
    value: &TraceValueData,
    allocation: &mut TraceFfiAllocation,
    depth: usize,
) -> Result<HttpTraceValue, i32> {
    if depth > 128 {
        return Err(HTTP_ERROR_INVALID_ARGUMENT);
    }
    let ffi_value = match value {
        TraceValueData::Null => HttpTraceValue::null(),
        TraceValueData::Bool(bool_value) => HttpTraceValue {
            kind: HTTP_TRACE_VALUE_BOOL,
            bool_value: u8::from(*bool_value),
            ..HttpTraceValue::null()
        },
        TraceValueData::I64(i64_value) => HttpTraceValue {
            kind: HTTP_TRACE_VALUE_I64,
            i64_value: *i64_value,
            ..HttpTraceValue::null()
        },
        TraceValueData::U64(u64_value) => HttpTraceValue {
            kind: HTTP_TRACE_VALUE_U64,
            u64_value: *u64_value,
            ..HttpTraceValue::null()
        },
        TraceValueData::I128(i128_value) => {
            let (high, low) = split_u128(*i128_value as u128);
            HttpTraceValue {
                kind: HTTP_TRACE_VALUE_I128,
                i128_high: high,
                i128_low: low,
                ..HttpTraceValue::null()
            }
        }
        TraceValueData::U128(u128_value) => {
            let (high, low) = split_u128(*u128_value);
            HttpTraceValue {
                kind: HTTP_TRACE_VALUE_U128,
                u128_high: high,
                u128_low: low,
                ..HttpTraceValue::null()
            }
        }
        TraceValueData::F64(f64_value) => HttpTraceValue {
            kind: HTTP_TRACE_VALUE_F64,
            f64_value: *f64_value,
            ..HttpTraceValue::null()
        },
        TraceValueData::String(bytes) => HttpTraceValue {
            kind: HTTP_TRACE_VALUE_STRING,
            bytes: push_ffi_bytes(allocation, bytes),
            ..HttpTraceValue::null()
        },
        TraceValueData::Bytes(bytes) => HttpTraceValue {
            kind: HTTP_TRACE_VALUE_BYTES,
            bytes: push_ffi_bytes(allocation, bytes),
            ..HttpTraceValue::null()
        },
        TraceValueData::Debug(bytes) => HttpTraceValue {
            kind: HTTP_TRACE_VALUE_DEBUG,
            bytes: push_ffi_bytes(allocation, bytes),
            ..HttpTraceValue::null()
        },
        TraceValueData::Error(bytes) => HttpTraceValue {
            kind: HTTP_TRACE_VALUE_ERROR,
            bytes: push_ffi_bytes(allocation, bytes),
            ..HttpTraceValue::null()
        },
        TraceValueData::Array(values) => {
            let mut elements = Vec::with_capacity(values.len());
            for element in values {
                elements.push(trace_value_to_ffi(element, allocation, depth + 1)?);
            }
            let boxed = elements.into_boxed_slice();
            let pointer = boxed.as_ptr();
            let count = boxed.len();
            allocation.value_arrays.push(boxed);
            HttpTraceValue {
                kind: HTTP_TRACE_VALUE_ARRAY,
                elements: pointer,
                element_count: count,
                ..HttpTraceValue::null()
            }
        }
        TraceValueData::Object(fields) => {
            let mut members = Vec::with_capacity(fields.len());
            for field in fields {
                members.push(trace_field_to_ffi(field, allocation, depth + 1)?);
            }
            let boxed = members.into_boxed_slice();
            let pointer = boxed.as_ptr();
            let count = boxed.len();
            allocation.field_arrays.push(boxed);
            HttpTraceValue {
                kind: HTTP_TRACE_VALUE_OBJECT,
                members: pointer,
                member_count: count,
                ..HttpTraceValue::null()
            }
        }
    };
    Ok(ffi_value)
}

fn trace_field_to_ffi(
    field: &TraceFieldData,
    allocation: &mut TraceFfiAllocation,
    depth: usize,
) -> Result<HttpTraceField, i32> {
    Ok(HttpTraceField {
        name: push_ffi_bytes(allocation, &field.name),
        value: trace_value_to_ffi(&field.value, allocation, depth)?,
    })
}

fn trace_record_to_ffi(record: TraceRecordData, out: *mut HttpTraceOwnedRecord) -> i32 {
    if out.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }
    let mut allocation = Box::new(TraceFfiAllocation::default());
    let mut fields = Vec::with_capacity(record.fields.len());
    for field in &record.fields {
        let ffi_field = match trace_field_to_ffi(field, &mut allocation, 0) {
            Ok(field) => field,
            Err(code) => return code,
        };
        fields.push(ffi_field);
    }
    let field_pointer = if fields.is_empty() {
        core::ptr::null()
    } else {
        let boxed = fields.into_boxed_slice();
        let pointer = boxed.as_ptr();
        allocation.field_arrays.push(boxed);
        pointer
    };
    let current_spans = if record.current_spans.is_empty() {
        core::ptr::null()
    } else {
        let boxed = record.current_spans.into_boxed_slice();
        let pointer = boxed.as_ptr();
        allocation.span_arrays.push(boxed);
        pointer
    };
    let ffi_record = HttpTraceRecord {
        record_id: record.record_id,
        record_kind: record.record_kind,
        level: record.level,
        unix_time_nanos: record.unix_time_nanos,
        monotonic_nanos: record.monotonic_nanos,
        elapsed_nanos: record.elapsed_nanos,
        thread_id: record.thread_id,
        thread_name: push_ffi_bytes(&mut allocation, &record.thread_name),
        target: push_ffi_bytes(&mut allocation, &record.target),
        name: push_ffi_bytes(&mut allocation, &record.name),
        module_path: push_ffi_bytes(&mut allocation, &record.module_path),
        file: push_ffi_bytes(&mut allocation, &record.file),
        line: record.line,
        span_id: record.span_id,
        parent_span_id: record.parent_span_id,
        follows_span_id: record.follows_span_id,
        fields: field_pointer,
        field_count: record.fields.len(),
        current_spans,
        current_span_count: allocation
            .span_arrays
            .last()
            .map(|values| values.len())
            .unwrap_or(0),
    };
    let owner = (&mut *allocation) as *mut TraceFfiAllocation as *mut c_void;
    let owned = HttpTraceOwnedRecord {
        record: ffi_record,
        owner,
    };
    unsafe {
        out.write(owned);
    }
    let _leaked = Box::into_raw(allocation);
    HTTP_SUCCESS
}

unsafe fn trace_value_from_ffi(
    value: &HttpTraceValue,
    depth: usize,
) -> Result<TraceValueData, i32> {
    if depth > 128 {
        return Err(HTTP_ERROR_INVALID_ARGUMENT);
    }
    match value.kind {
        HTTP_TRACE_VALUE_NULL => Ok(TraceValueData::Null),
        HTTP_TRACE_VALUE_BOOL => Ok(TraceValueData::Bool(value.bool_value != 0)),
        HTTP_TRACE_VALUE_I64 => Ok(TraceValueData::I64(value.i64_value)),
        HTTP_TRACE_VALUE_U64 => Ok(TraceValueData::U64(value.u64_value)),
        HTTP_TRACE_VALUE_I128 => {
            let raw = ((value.i128_high as u128) << 64) | value.i128_low as u128;
            Ok(TraceValueData::I128(raw as i128))
        }
        HTTP_TRACE_VALUE_U128 => {
            let raw = ((value.u128_high as u128) << 64) | value.u128_low as u128;
            Ok(TraceValueData::U128(raw))
        }
        HTTP_TRACE_VALUE_F64 => Ok(TraceValueData::F64(value.f64_value)),
        HTTP_TRACE_VALUE_STRING => Ok(TraceValueData::String(unsafe {
            copy_byte_slice(value.bytes)
        }?)),
        HTTP_TRACE_VALUE_BYTES => Ok(TraceValueData::Bytes(unsafe {
            copy_byte_slice(value.bytes)
        }?)),
        HTTP_TRACE_VALUE_DEBUG => Ok(TraceValueData::Debug(unsafe {
            copy_byte_slice(value.bytes)
        }?)),
        HTTP_TRACE_VALUE_ERROR => Ok(TraceValueData::Error(unsafe {
            copy_byte_slice(value.bytes)
        }?)),
        HTTP_TRACE_VALUE_ARRAY => {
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
                result.push(unsafe { trace_value_from_ffi(element, depth + 1) }?);
            }
            Ok(TraceValueData::Array(result))
        }
        HTTP_TRACE_VALUE_OBJECT => {
            let fields =
                unsafe { trace_fields_from_ffi(value.members, value.member_count, depth + 1) }?;
            Ok(TraceValueData::Object(fields))
        }
        _ => Err(HTTP_ERROR_INVALID_ARGUMENT),
    }
}

unsafe fn trace_fields_from_ffi(
    fields: *const HttpTraceField,
    field_count: usize,
    depth: usize,
) -> Result<Vec<TraceFieldData>, i32> {
    if field_count == 0 {
        return Ok(Vec::new());
    }
    if fields.is_null() {
        return Err(HTTP_ERROR_INVALID_ARGUMENT);
    }
    let ffi_fields = unsafe { slice::from_raw_parts(fields, field_count) };
    let mut result = Vec::with_capacity(ffi_fields.len());
    for field in ffi_fields {
        result.push(TraceFieldData {
            name: unsafe { copy_byte_slice(field.name) }?,
            value: unsafe { trace_value_from_ffi(&field.value, depth + 1) }?,
        });
    }
    Ok(result)
}

unsafe fn pop_trace_record(timeout_ms: Option<u64>) -> Result<TraceRecordData, i32> {
    let state = trace_state();
    let mut queue = state.queue.lock().map_err(|_| HTTP_ERROR_LOCK_POISONED)?;
    if queue.records.is_empty() {
        if let Some(timeout_ms) = timeout_ms {
            let wait_result = state
                .available
                .wait_timeout(queue, Duration::from_millis(timeout_ms));
            let (new_queue, _timeout) = wait_result.map_err(|_| HTTP_ERROR_LOCK_POISONED)?;
            queue = new_queue;
        }
    }
    match queue.records.pop_front() {
        Some(record) => {
            state.available.notify_all();
            Ok(record)
        }
        None => Err(HTTP_ERROR_NO_REQUEST),
    }
}

unsafe fn pop_trace_output(timeout_ms: Option<u64>) -> Result<Vec<u8>, i32> {
    let state = trace_state();
    let mut queue = state
        .output_queue
        .lock()
        .map_err(|_| HTTP_ERROR_LOCK_POISONED)?;
    if queue.chunks.is_empty() {
        if let Some(timeout_ms) = timeout_ms {
            let wait_result = state
                .output_available
                .wait_timeout(queue, Duration::from_millis(timeout_ms));
            let (new_queue, _timeout) = wait_result.map_err(|_| HTTP_ERROR_LOCK_POISONED)?;
            queue = new_queue;
        }
    }
    match queue.chunks.pop_front() {
        Some(bytes) => Ok(bytes),
        None => Err(HTTP_ERROR_NO_REQUEST),
    }
}

unsafe fn trace_output_to_ffi(bytes: Vec<u8>, out: *mut OwnedBuffer) -> i32 {
    if out.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }
    if bytes.is_empty() {
        unsafe {
            out.write(OwnedBuffer {
                ptr: core::ptr::null_mut(),
                len: 0,
                owner: core::ptr::null_mut(),
            });
        }
        return HTTP_SUCCESS;
    }
    let mut owner = Box::new(bytes);
    let buffer = OwnedBuffer {
        ptr: owner.as_mut_ptr(),
        len: owner.len(),
        owner: Box::into_raw(owner) as *mut c_void,
    };
    unsafe {
        out.write(buffer);
    }
    HTTP_SUCCESS
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_tracing_install(config: *const HttpTraceConfig) -> i32 {
    let config = match unsafe { trace_config_from_ffi(config) } {
        Ok(config) => config,
        Err(code) => return code,
    };
    install_or_configure(config)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_tracing_configure(config: *const HttpTraceConfig) -> i32 {
    unsafe { http_tracing_install(config) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_tracing_stop() -> i32 {
    let state = trace_state();
    state.running.store(false, Ordering::SeqCst);
    state.available.notify_all();
    state.output_available.notify_all();
    HTTP_SUCCESS
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_tracing_state(out: *mut HttpTraceState) -> i32 {
    if out.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }
    let state = trace_state();
    let queued_records = match state.queue.lock() {
        Ok(queue) => queue.records.len(),
        Err(_) => return HTTP_ERROR_LOCK_POISONED,
    };
    unsafe {
        out.write(HttpTraceState {
            installed: u8::from(state.installed.load(Ordering::SeqCst)),
            running: u8::from(state.running.load(Ordering::SeqCst)),
            queued_records,
            capacity: state.capacity.load(Ordering::Relaxed),
            overflow_policy: state.overflow_policy.load(Ordering::Relaxed),
            fmt_mode: state.fmt_mode.load(Ordering::Relaxed),
            fmt_output: state.fmt_output.load(Ordering::Relaxed),
            total_records: state.total_records.load(Ordering::Relaxed),
            dropped_records: state.dropped_records.load(Ordering::Relaxed),
            dropped_newest: state.dropped_newest.load(Ordering::Relaxed),
            dropped_oldest: state.dropped_oldest.load(Ordering::Relaxed),
        });
    }
    HTTP_SUCCESS
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_tracing_set_filter(filter: ByteSlice, regex: u8) -> i32 {
    let filter = match unsafe { byte_slice_to_string(filter) } {
        Ok(filter) => filter,
        Err(code) => return code,
    };
    let config = TraceConfigData {
        filter,
        regex: regex != 0,
        capacity: trace_state().capacity.load(Ordering::Relaxed),
        overflow_policy: trace_state().overflow_policy.load(Ordering::Relaxed),
        capture_mask: trace_state().capture_mask.load(Ordering::Relaxed),
        include_current_spans: trace_state().include_current_spans.load(Ordering::Relaxed),
        fmt_mode: trace_state().fmt_mode.load(Ordering::Relaxed),
        fmt_output: trace_state().fmt_output.load(Ordering::Relaxed),
    };
    match apply_config(&trace_state(), &config) {
        Ok(()) => HTTP_SUCCESS,
        Err(code) => code,
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_trace_poll(out: *mut HttpTraceOwnedRecord) -> i32 {
    let record = match unsafe { pop_trace_record(None) } {
        Ok(record) => record,
        Err(code) => return code,
    };
    trace_record_to_ffi(record, out)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_trace_wait(timeout_ms: u64, out: *mut HttpTraceOwnedRecord) -> i32 {
    let record = match unsafe { pop_trace_record(Some(timeout_ms)) } {
        Ok(record) => record,
        Err(code) => return code,
    };
    trace_record_to_ffi(record, out)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_trace_output_poll(out: *mut OwnedBuffer) -> i32 {
    let bytes = match unsafe { pop_trace_output(None) } {
        Ok(bytes) => bytes,
        Err(code) => return code,
    };
    unsafe { trace_output_to_ffi(bytes, out) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_trace_output_wait(timeout_ms: u64, out: *mut OwnedBuffer) -> i32 {
    let bytes = match unsafe { pop_trace_output(Some(timeout_ms)) } {
        Ok(bytes) => bytes,
        Err(code) => return code,
    };
    unsafe { trace_output_to_ffi(bytes, out) }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_trace_output_free(output: *mut OwnedBuffer) {
    if output.is_null() {
        return;
    }
    let owner = unsafe { (*output).owner };
    if owner.is_null() {
        return;
    }
    unsafe {
        drop(Box::from_raw(owner as *mut Vec<u8>));
        (*output).ptr = core::ptr::null_mut();
        (*output).len = 0;
        (*output).owner = core::ptr::null_mut();
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_trace_record_free(record: *mut HttpTraceOwnedRecord) {
    if record.is_null() {
        return;
    }
    let owner = unsafe { (*record).owner };
    if owner.is_null() {
        return;
    }
    unsafe {
        drop(Box::from_raw(owner as *mut TraceFfiAllocation));
        (*record).owner = core::ptr::null_mut();
        (*record).record = HttpTraceRecord::null();
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_trace_event(event: *const HttpTraceEmitEvent) -> i32 {
    if event.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }
    let event = unsafe { *event };
    let target = match unsafe { copy_byte_slice(event.target) } {
        Ok(target) => target,
        Err(code) => return code,
    };
    let name = match unsafe { copy_byte_slice(event.name) } {
        Ok(name) => name,
        Err(code) => return code,
    };
    let fields = match unsafe { trace_fields_from_ffi(event.fields, event.field_count, 0) } {
        Ok(fields) => fields,
        Err(code) => return code,
    };
    let state = trace_state();
    let mut record = lisp_record_base(
        HTTP_TRACE_RECORD_EVENT,
        event.level,
        target.clone(),
        name.clone(),
    );
    record.parent_span_id = event.parent_span_id;
    record.fields = fields.clone();
    queue_trace_record(&state, record);
    match dispatch_lisp_event_to_tracing(event.level, &target, &name, event.parent_span_id, &fields)
    {
        Ok(()) => HTTP_SUCCESS,
        Err(code) => code,
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_trace_span_new(
    span: *const HttpTraceEmitSpan,
    out_span: *mut *mut HttpTraceSpanHandle,
) -> i32 {
    if span.is_null() || out_span.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }
    let span = unsafe { *span };
    let target = match unsafe { copy_byte_slice(span.target) } {
        Ok(target) => target,
        Err(code) => return code,
    };
    let name = match unsafe { copy_byte_slice(span.name) } {
        Ok(name) => name,
        Err(code) => return code,
    };
    let fields = match unsafe { trace_fields_from_ffi(span.fields, span.field_count, 0) } {
        Ok(fields) => fields,
        Err(code) => return code,
    };
    let rust_span = match create_lisp_span(
        span.level,
        &target,
        &name,
        span.parent_span_id,
        span.follows_span_id,
        &fields,
    ) {
        Ok(span) => span,
        Err(code) => return code,
    };
    let state = trace_state();
    let id = rust_span
        .id()
        .map(|id| id.into_u64())
        .unwrap_or_else(|| state.next_lisp_span_id.fetch_add(1, Ordering::Relaxed));
    let handle = Box::new(HttpTraceSpanHandle {
        id,
        span: rust_span,
        target: target.clone(),
        name: name.clone(),
        level: span.level,
        fields: fields.clone(),
        started: Instant::now(),
    });
    let mut record = lisp_record_base(
        HTTP_TRACE_RECORD_SPAN_NEW,
        span.level,
        target.clone(),
        name.clone(),
    );
    record.span_id = id;
    record.parent_span_id = span.parent_span_id;
    record.follows_span_id = span.follows_span_id;
    record.fields = fields;
    queue_trace_record(&state, record);
    unsafe {
        out_span.write(Box::into_raw(handle));
    }
    HTTP_SUCCESS
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_trace_span_id(
    span: *mut HttpTraceSpanHandle,
    out_span_id: *mut u64,
) -> i32 {
    if span.is_null() || out_span_id.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }
    unsafe {
        out_span_id.write((*span).id);
    }
    HTTP_SUCCESS
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_trace_span_record(
    span: *mut HttpTraceSpanHandle,
    fields: *const HttpTraceField,
    field_count: usize,
) -> i32 {
    if span.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }
    let new_fields = match unsafe { trace_fields_from_ffi(fields, field_count, 0) } {
        Ok(fields) => fields,
        Err(code) => return code,
    };
    let span_ref = unsafe { &mut *span };
    span_ref.fields.extend(new_fields.clone());
    let mut record = lisp_record_base(
        HTTP_TRACE_RECORD_SPAN_RECORD,
        span_ref.level,
        span_ref.target.clone(),
        span_ref.name.clone(),
    );
    record.span_id = span_ref.id;
    record.fields = new_fields.clone();
    queue_global_trace_record(record);
    match record_lisp_span_to_tracing(&span_ref.span, &new_fields) {
        Ok(()) => HTTP_SUCCESS,
        Err(code) => code,
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_trace_span_enter(
    span: *mut HttpTraceSpanHandle,
    out_entry: *mut *mut c_void,
) -> i32 {
    if span.is_null() || out_entry.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }
    let span_ref = unsafe { &*span };
    let entered = span_ref.span.clone().entered();
    let entry = Box::new(HttpTraceSpanEntry {
        span_id: span_ref.id,
        target: span_ref.target.clone(),
        name: span_ref.name.clone(),
        level: span_ref.level,
        _entered: entered,
    });
    let mut record = lisp_record_base(
        HTTP_TRACE_RECORD_SPAN_ENTER,
        span_ref.level,
        span_ref.target.clone(),
        span_ref.name.clone(),
    );
    record.span_id = span_ref.id;
    queue_global_trace_record(record);
    unsafe {
        out_entry.write(Box::into_raw(entry) as *mut c_void);
    }
    HTTP_SUCCESS
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_trace_span_exit(entry: *mut c_void) -> i32 {
    if entry.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }
    let entry = unsafe { Box::from_raw(entry as *mut HttpTraceSpanEntry) };
    let mut record = lisp_record_base(
        HTTP_TRACE_RECORD_SPAN_EXIT,
        entry.level,
        entry.target.clone(),
        entry.name.clone(),
    );
    record.span_id = entry.span_id;
    queue_global_trace_record(record);
    drop(entry);
    HTTP_SUCCESS
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn http_trace_span_close(span: *mut HttpTraceSpanHandle) -> i32 {
    if span.is_null() {
        return HTTP_ERROR_NULL_POINTER;
    }
    let span = unsafe { Box::from_raw(span) };
    let mut record = lisp_record_base(
        HTTP_TRACE_RECORD_SPAN_CLOSE,
        span.level,
        span.target.clone(),
        span.name.clone(),
    );
    record.span_id = span.id;
    record.elapsed_nanos = duration_nanos_u64(span.started.elapsed());
    record.fields = span.fields.clone();
    queue_global_trace_record(record);
    drop(span);
    HTTP_SUCCESS
}
