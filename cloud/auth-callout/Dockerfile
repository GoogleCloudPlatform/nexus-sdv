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

# --- Stage 1: The Builder ---
# This stage compiles the Go application into a static binary.
# Base-image registry, supplied by the deployment chain: the Cloud Build
# pipeline passes --build-arg DOCKER_HUB_MIRROR=<project registry>/docker-hub,
# derived from IMAGE_REPO, so images always come from the deploying project's
# own Artifact Registry. Intentionally has no default — a hardcoded one named a
# registry only one project can read.
ARG DOCKER_HUB_MIRROR
FROM --platform=$BUILDPLATFORM ${DOCKER_HUB_MIRROR}/golang:1.25-alpine AS builder

# Set the working directory inside the container
WORKDIR /app

# Copy the Go module files first to leverage Docker's layer caching.
# If these files don't change, the 'go mod download' layer won't be re-run.
COPY go.mod go.sum ./

# Download the dependencies
RUN go mod download

# Copy the rest of the application's source code
COPY *.go ./
# The grant reader is a package of its own; its nested test module is not copied.
COPY grant/*.go ./grant/

# Build the Go application.
# CGO_ENABLED=0 creates a static binary without any C dependencies.
# -a forces rebuilding of packages that are already up-to-date.
# -ldflags="-w -s" strips debug symbols and information, reducing the binary size.
ARG TARGETOS TARGETARCH
RUN CGO_ENABLED=0 GOOS=${TARGETOS} GOARCH=${TARGETARCH} go build -a -ldflags="-w -s" -o /auth-service .


# --- Stage 2: The Final Image ---
# This stage creates the final, lightweight image with only the compiled binary.
FROM ${DOCKER_HUB_MIRROR}/alpine:latest

# It's a good security practice to run the application as a non-root user.
RUN addgroup -S natsapp && adduser -S natsapp -G natsapp

# Switch to the non-root user
USER natsapp

# Copy only the compiled binary from the 'builder' stage.
COPY --from=builder /auth-service /auth-service

# Set the entrypoint for the container. This command will be executed when the container starts.
ENTRYPOINT ["/auth-service"]
