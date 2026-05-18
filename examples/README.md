# Examples

Runnable scripts for the public `http-lisp` API.

## Quick Start

From the project root, run any example by name:

```sh
./examples/run basic-server
```

The wrapper builds the Rust bridge if needed, then runs the matching Lisp script. Stop server examples with `Control-C`; shutdown is handled by the library.

You can still run scripts directly:

```sh
sbcl --script examples/basic-server.lisp
```

## REPL Use

Server examples are REPL-friendly. Load an example file from SLY with `C-c C-l`; it starts the server, stores it in `http-lisp-examples:*example-server*`, prints the curl/browser hint, and returns control to the REPL.

Stop the currently loaded server example with:

```lisp
(http-lisp-examples:stop-current-example)
```

Loading another server example automatically stops the previous one first. Command-line examples still block until `Control-C`, whether started through `./examples/run` or direct `sbcl --script`.

## Available Examples

| Name | Command | Open or Try |
| --- | --- | --- |
| Basic server | `./examples/run basic-server` | `curl http://127.0.0.1:3000/hello` |
| Routing and URL generation | `./examples/run routing-and-url-for` | `http://127.0.0.1:3001/users/7` and `/links` |
| Middleware and errors | `./examples/run middleware-and-errors` | `curl -i http://127.0.0.1:3002/ok` and `/boom` |
| Client request | `./examples/run client-request` | Runs and exits after printing response status/body |
| JSON API | `./examples/run json-api` | `curl http://127.0.0.1:3009/status` and `POST /echo` with JSON |
| CBOR API | `./examples/run cbor-api` | `curl -s http://127.0.0.1:3014/status \| xxd -p` |
| MessagePack API | `./examples/run messagepack-api` | `curl -s http://127.0.0.1:3015/status \| xxd -p` |
| JSONL API | `./examples/run jsonl-api` | `curl http://127.0.0.1:3016/records` |
| NDJSON API | `./examples/run ndjson-api` | `curl http://127.0.0.1:3017/records` |
| Tracing basics | `./examples/run tracing-basics` | Runs and exits after printing normal Rust tracing output modes plus typed records, spans, capture, and overflow behavior |
| Tracing HTTP server | `./examples/run tracing-http-server` | `curl http://127.0.0.1:3018/work` and `/state` |
| Streaming response | `./examples/run streaming-response` | `curl -N http://127.0.0.1:3004/events` |
| Streaming upload | `./examples/run streaming-upload` | `curl -X POST --data 'hello' http://127.0.0.1:3005/upload` |
| Static files | `./examples/run static-files` | `http://127.0.0.1:3006/static/hello.txt` |
| WebSocket echo | `./examples/run websocket-echo` | `ws://127.0.0.1:3007/ws` |
| Combined app | `./examples/run combined-app` | `/`, `/users/10`, and `POST /echo` on port `3008` |
| HTMX + Bulma | `./examples/run html-htmx-bulma` | `http://127.0.0.1:3010/` |
| Datastar SSE + Bulma | `./examples/run html-datastar-sse` | `http://127.0.0.1:3011/` |
| WebSocket + Bulma | `./examples/run html-websocket-bulma` | `http://127.0.0.1:3012/` |
| Managed execution | `./examples/run managed-execution` | `http://127.0.0.1:3013/` |
| TLS and HTTP/3 | `./examples/run tls-and-http3` | `https://127.0.0.1:3443/secure` |

## HTML Examples

The HTML examples quickload `cl-who` inline and use Bulma from a CDN. They do not require ASDF flags or preloading extra systems.

- `html-htmx-bulma` uses HTMX only.
- `html-datastar-sse` uses Datastar only and streams real `text/event-stream` patches.
- `html-websocket-bulma` uses WebSockets and plain browser JavaScript.

## TLS And HTTP/3

Run:

```sh
./examples/run tls-and-http3
```

If `HTTP_LISP_CERT` and `HTTP_LISP_KEY` are not set, the example automatically generates a local self-signed development certificate under `examples/tmp/`. That directory is ignored by git.

Use curl for HTTPS:

```sh
curl -k https://127.0.0.1:3443/secure
```

Most local curl builds do not include HTTP/3. To verify HTTP/3 with the bundled helper client, leave the server running and run this in another terminal:

```sh
cargo run --quiet --manifest-path tests/support/h3-smoke-client/Cargo.toml -- https://127.0.0.1:3443/secure
```

To use your own certificate instead of the generated one:

```sh
HTTP_LISP_CERT=/path/to/cert.pem HTTP_LISP_KEY=/path/to/key.pem ./examples/run tls-and-http3
```

## Managed Execution

`managed-execution` demonstrates the library-managed concurrency model:

- HTTP dispatch workers stay separate from user work.
- `lparallel:future` inside handlers uses the application worker pool.
- `respond-later` releases the dispatch worker and sends the response later.
- `run-blocking-task` isolates blocking Lisp calls from dispatch and CPU work.

## Tracing

`tracing-basics` is a short script that demonstrates Common Lisp passing tracing configuration, events, fields, and nested spans to Rust. Rust `tracing`/`tracing_subscriber` handles filtering, span context, and formatting.

Run:

```sh
./examples/run tracing-basics
```

That wrapper runs `cargo build -p http_bridge` first for tracing examples, then starts a fresh SBCL script process. If you load `tracing-basics.lisp` directly in an existing SLY image, load root `repl.lisp` first; if that image previously loaded an older bridge dylib, restart SLY/SBCL once so macOS can unmap the old shared library.

The tracing examples use `:capture :none` and `:fmt-output :queue`, then print the Rust-formatted bytes inline so SLY/REPL and terminal output have the same ordering. The separate Lisp-visible typed-record capture remains available through `poll-trace-record` / `wait-trace-record` when `:capture` is enabled, but it is not the primary tracing output.

Use `:fmt` when starting tracing to choose normal Rust output independently from Lisp typed-record capture: `:off`, `:full`, `:compact`, `:pretty`, or `:json`. Use `:fmt-output` to choose where Rust-formatted bytes go: `:stderr`, `:queue`, or `:both`. `tracing-basics` accepts `HTTP_LISP_TRACE_FMT=compact|full|pretty|json|off`.

`tracing-http-server` enables normal Rust `:compact` output while serving HTTP. It demonstrates Rust request/response instrumentation, Lisp-origin handler events, parent propagation through `with-current-trace-span` and request `:trace-span-id`, nested handler spans, `include-current-spans`, runtime state, and filter reload for Rust tracing callsites.

Both tracing examples accept `HTTP_LISP_TRACE` as the initial Rust tracing filter, for example `HTTP_LISP_TRACE=http_lisp.server=trace ./examples/run tracing-http-server`. `tracing-http-server` also accepts `HTTP_LISP_TRACE_PORT` when the default `3018` is already in use.

Run:

```sh
./examples/run tracing-http-server
```

Try in another terminal:

```sh
curl http://127.0.0.1:3018/work
curl http://127.0.0.1:3018/state
curl -X POST http://127.0.0.1:3018/filter/warn
curl -X POST http://127.0.0.1:3018/filter/trace
```

## Requirements

- SBCL
- Cargo/Rust toolchain
- Quicklisp for examples that quickload `cl-who`
- `openssl` for auto-generating the TLS development certificate
