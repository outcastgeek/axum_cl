# axum_cl

Common Lisp HTTP server/client bindings over Rust async HTTP backends.

## Layout

- `src/`: Common Lisp CFFI bindings and public API.
- `crates/`: Rust workspace, including the `http_bridge` C ABI library.
- `lib/`: generated profile-specific shared-library links created by `http_bridge/build.rs`.
- `tests/integration/`: ASDF-driven live integration smoke tests.
- `tests/support/`: helper programs used by integration tests.
- `examples/`: runnable Common Lisp scripts for routing, clients, streaming, TLS, HTTP/3, WebSockets, and Bulma HTML frontends.

## Build

```sh
cargo build --manifest-path crates/Cargo.toml -p http_bridge
```

The Rust build creates a stable project-local link under `lib/debug/` or `lib/release/`; Common Lisp loads from that stable location instead of looking inside `crates/target`.

### Shared Library Lookup

`load-http-library` adapts to the platform and build profile. The shared library name is selected automatically:

- macOS: `libhttp_bridge.dylib`
- Linux: `libhttp_bridge.so`
- Windows: `http_bridge.dll`

The lookup order is:

1. `*http-library-path*`, if you set it explicitly.
2. `lib/debug/libhttp_bridge.*`
3. `lib/release/libhttp_bridge.*`
4. `libhttp_bridge.*` in the project root.

If both debug and release libraries exist, debug wins by default because it is checked first. This is convenient for development, but production code should explicitly point at the packaged release library.

For a release build:

```sh
cargo build --release --manifest-path crates/Cargo.toml -p http_bridge
```

To force a specific library from Lisp:

```lisp
(setf http-lisp:*http-library-path* "/app/lib/libhttp_bridge.so")
(http-lisp:load-http-library :path http-lisp:*http-library-path*)
(http-lisp:check-http-abi)
```

Servers are registered for centralized graceful shutdown. On SBCL, active servers are stopped from process exit hooks and `Control-C` handling, so applications do not need to duplicate signal cleanup logic.

## REPL

For SLY development, start SLY, open `repl.lisp`, and run `C-c C-l`. The file registers this checkout with ASDF, loads Quicklisp if present, builds the Rust bridge if the shared library is missing, loads `:axum_cl`, checks the Rust ABI, and switches to the `http-lisp` package.

You can also run it from a terminal:

```sh
sbcl --load repl.lisp
```

If you change Rust code or the ABI, rebuild the bridge and restart the Lisp image/SLY session. Shared libraries are not reliably unloaded and reloaded inside a running Lisp process.

## Examples

See `examples/README.md` for runnable examples, commands, ports, browser URLs, and TLS/HTTP3 notes.

## Production

The recommended production shape is an SBCL saved executable plus the Rust `http_bridge` shared library built in release mode and packaged beside it.

| Option | Recommendation | Notes |
| --- | --- | --- |
| `sbcl --script` with ASDF/Quicklisp at runtime | Development only | Simple, but slower startup and too many runtime build/load dependencies. |
| `save-lisp-and-die` executable plus Rust `cdylib` | Recommended | Fast startup, compiled Lisp image, release Rust bridge, no Quicklisp required at runtime. |
| Fully static single binary | Not recommended | SBCL plus CFFI static linking is harder to make portable and gives little request-path speed benefit. |
| Docker image with saved executable plus `.so` | Recommended | Best packaging and deployment story. Treat the image as the immutable artifact. |
| Separate Rust and Lisp processes | Situational | More fault isolation, but requires an IPC protocol and more operational complexity. |

For speed, build the Rust bridge with `cargo build --release --manifest-path crates/Cargo.toml -p http_bridge`, save the Lisp application image, avoid ASDF/Quicklisp on process startup, and tune dispatch/application/blocking worker counts for the workload. Dynamic loading the Rust library is not the request-path bottleneck; it happens at startup.

For reliability, do not save the image after starting servers, dispatch workers, or application worker pools. Save an image that contains loaded code only, then load/check the Rust library and start servers from the executable entry point at process startup. Keep `check-http-abi` enabled so packaging mistakes fail early.

Example production entry point shape:

```lisp
(defun main ()
  (setf http-lisp:*http-library-path* "/app/lib/libhttp_bridge.so")
  (http-lisp:load-http-library :path http-lisp:*http-library-path*)
  (http-lisp:check-http-abi)
  (http-lisp:start-server
   :bind "0.0.0.0:3000"
   :routes (my-routes)
   :dispatch-workers 4
   :application-workers 8
   :blocking-workers 16)
  (loop (sleep 3600)))
```

### Worker Pools

`start-server` uses three separate Lisp-side worker pools. They keep request intake, normal application work, and slow blocking operations from starving each other.

`dispatch-workers` poll Rust for incoming requests, convert Rust request events into Lisp request maps, invoke route handlers, and send immediate responses back to Rust. Keep this pool small and responsive. In the example above, up to 4 Lisp workers can dispatch requests at once.

`application-workers` run normal Lisp application work through the server application kernel. Handlers also bind `lparallel:*kernel*` to this pool, so `lparallel:future` inside handlers uses it. In the example above, normal app tasks have 8 Lisp workers.

`blocking-workers` isolate slow or blocking work from dispatch and normal app work. Use this pool for filesystem calls, shell commands, synchronous database clients, slow FFI calls, sleeps, or external APIs. In the example above, up to 16 blocking jobs can run without occupying dispatch or application workers.

Request flow:

```text
Rust async server
  -> queues request
    -> dispatch worker picks it up
      -> handler runs
        -> application worker work for normal app tasks
        -> blocking worker work for slow/blocking calls
      -> response goes back to Rust
```

Rule of thumb: increase `:dispatch-workers` when request dispatch itself is saturated, increase `:application-workers` for concurrent normal Lisp work, and increase `:blocking-workers` when handlers wait on blocking IO or synchronous calls. For many apps, `:dispatch-workers 2-4`, `:application-workers` near CPU cores, and higher `:blocking-workers` for IO-heavy workloads is a reasonable starting point.

### Tracing

`start-tracing` installs the Rust `tracing` subscriber bridge. Common Lisp passes configuration, events, fields, and spans; Rust `tracing`/`tracing_subscriber` handles filtering, formatting, and output. Trace fields cross the FFI boundary as typed C-shaped value trees, not JSON strings.

```lisp
(http-lisp:start-tracing :filter "trace" :fmt :compact :fmt-output :queue :capture :none)
(http-lisp:trace-event :info "handler.cache-hit"
                        :fields (http-lisp:trace-fields "key" "users"))
(http-lisp:wait-trace-output :timeout-ms 1000)
```

Rust request/client/stream/WebSocket instrumentation uses the same subscriber. `:fmt` accepts `:off`, `:full`, `:compact`, `:pretty`, and `:json`; `:fmt-output` accepts `:stderr`, `:queue`, or `:both`. Optional Lisp typed-record capture is configured separately with `:capture`; use `:capture :none` when you only want Rust tracing output. `stop-tracing` disables delivery and wakes waiters, but Rust `tracing` global subscribers cannot be uninstalled from a running process once installed.

Formatted output is produced by Rust `tracing_subscriber::fmt`. With `:fmt-output :queue` or `:both`, the exact Rust-formatted bytes are exposed through `poll-trace-output` / `wait-trace-output` so REPL integrations can display compact/pretty/json output inline without parsing it. Restart SLY/SBCL after a bridge ABI change or after loading an older bridge, because an already-installed Rust global tracing subscriber cannot be replaced in that process.

For Docker, use a multi-stage build: build the Rust release library, build and save the SBCL executable, then copy only the saved executable, `libhttp_bridge.so`, certificates if the app terminates TLS, and CA certificates if the HTTP client performs HTTPS requests. The runtime image should not need Cargo, Quicklisp, OpenSSL build headers, or source code.

If TLS is terminated by a reverse proxy or load balancer, run the app as plain HTTP inside the container or private network. If the app terminates TLS itself, mount real certificates; the generated example certificates are development-only.

Tests live in the `axum_cl/tests` ASDF system in this repository's main `.asd` file.

## Test

```sh
cargo test --manifest-path crates/Cargo.toml --workspace
sbcl --noinform --non-interactive \
  --eval '(require :asdf)' \
  --eval '(push #p"/path/to/axum_cl/" asdf:*central-registry*)' \
  --eval '(asdf:test-system :axum_cl)'
```
