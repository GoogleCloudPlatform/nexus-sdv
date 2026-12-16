# AGENTS.md — AAOS components

The software in this directory operates on the AAOS SDV platform in the vehicle. AOSP's
Soong builds it from the `Android.bp` files, not cargo. Each module has a `README.md`. The
installation procedure is in [`INSTALL.md`](INSTALL.md). The test procedure is in
[`aaos-nexus-sdv-tcu/TESTING.md`](aaos-nexus-sdv-tcu/TESTING.md).

## Build and test

| Module | Directory | Commands |
|---|---|---|
| `nexus-connectivity-agent` (Rust) | `nexus-connectivity-agent/` | `cargo test`, `cargo clippy --all-targets`, `cargo build --release --target x86_64-unknown-linux-musl` |
| Nexus AAOS SDK (Rust) | `nexus-aaos-sdk/` | `cargo test` |
| TCU APEX | `aaos-nexus-sdv-tcu/` | `./fetch-nats-server.sh` (one time), `./stage-into-aosp.sh <aosp-root>`, then `m com.android.nexus.aaos_nexus_sdv_tcu` in the AOSP tree |
| Nexus VHAL example (Kotlin, Gradle) | `nexus-vhal-example/` | `make build`, `make test`. JDK 21 or newer is necessary. |

## Rules

- Enter `cargo clippy --all-targets` before each AOSP build. Soong stops the build for each
  clippy warning. `rustc -D warnings` does not find these errors.
- Before you install a new APEX, set a higher `version` in `apex_manifest.json` than the
  version on the device. The update manager does not install an equal version, and it
  does not show an error.
- Write the full name `nexus-connectivity-agent` in code, commits and documents. Do not
  write "agent" alone.
