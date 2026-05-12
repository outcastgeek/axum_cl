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

The Rust build creates `lib/debug/libhttp_bridge.*` or `lib/release/libhttp_bridge.*`; Common Lisp loads from that stable location instead of `crates/target`.

Servers are registered for centralized graceful shutdown. On SBCL, active servers are stopped from process exit hooks and `Control-C` handling, so applications do not need to duplicate signal cleanup logic.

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
