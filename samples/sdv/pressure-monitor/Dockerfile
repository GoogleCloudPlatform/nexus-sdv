# Copyright (c) 2026 Valtech Mobility, All Rights Reserved.
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#         http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

# Built from the REPOSITORY ROOT as context, because the library lives in sdk/rust/nexus-sdk:
#   docker buildx build --platform linux/<arch> -f samples/sdv/pressure-monitor/Dockerfile .
ARG DOCKER_HUB_MIRROR
FROM --platform=$BUILDPLATFORM ${DOCKER_HUB_MIRROR}/rust:bookworm AS builder

RUN apt-get update && apt-get install -y \
    musl-tools \
    cmake \
    gcc-aarch64-linux-gnu \
    gcc-x86-64-linux-gnu \
    && rm -rf /var/lib/apt/lists/*
RUN rustup target add aarch64-unknown-linux-musl x86_64-unknown-linux-musl

WORKDIR /app
COPY ./sdk/rust/nexus-sdk/ ./sdk/rust/nexus-sdk/
# The message types are generated at build time from the VSIDL catalog's .proto — the same
# file the vehicle side is generated from — so the catalog is part of the build context.
COPY ./sdv/nexus-sdv-sample/catalog/ ./sdv/nexus-sdv-sample/catalog/
COPY ./sdv/nexus-sdk-catalog/ ./sdv/nexus-sdk-catalog/
COPY ./samples/sdv/messages/ ./samples/sdv/messages/
COPY ./samples/sdv/pressure-monitor/ ./samples/sdv/pressure-monitor/
WORKDIR /app/samples/sdv/pressure-monitor

RUN cargo test

ARG TARGETARCH
RUN case "${TARGETARCH}" in \
      arm64) \
        export TARGET="aarch64-unknown-linux-musl" && \
        export CC_aarch64_unknown_linux_musl=aarch64-linux-gnu-gcc && \
        export AR_aarch64_unknown_linux_musl=aarch64-linux-gnu-ar && \
        export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_MUSL_LINKER=aarch64-linux-gnu-gcc ;; \
      amd64) \
        export TARGET="x86_64-unknown-linux-musl" && \
        export CC_x86_64_unknown_linux_musl=x86_64-linux-gnu-gcc && \
        export AR_x86_64_unknown_linux_musl=x86_64-linux-gnu-ar && \
        export CARGO_TARGET_X86_64_UNKNOWN_LINUX_MUSL_LINKER=x86_64-linux-gnu-gcc ;; \
    esac && \
    cargo build --release --target "${TARGET}" && \
    cp "target/${TARGET}/release/pressure-monitor" /service

FROM scratch
COPY --from=builder /service /service
USER 10001:10001
ENTRYPOINT ["/service"]
