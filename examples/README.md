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

## Requirements

- SBCL
- Cargo/Rust toolchain
- Quicklisp for examples that quickload `cl-who`
- `openssl` for auto-generating the TLS development certificate
