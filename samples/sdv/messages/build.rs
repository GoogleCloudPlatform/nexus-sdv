// Copyright (c) 2026 Valtech Mobility, All Rights Reserved.
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//         http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

//! Generates the Rust types from the same .proto files the vehicle side is generated from.
//! Ours come straight from the VSIDL catalog — one source for both sides; Google's tyre
//! pressure is an excerpt kept beside this crate, because its tree is not in this repository.
use std::path::Path;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let here = Path::new(env!("CARGO_MANIFEST_DIR"));
    let catalog = here.join("../../../sdv/nexus-sdv-sample/catalog");
    let sdk = here.join("../../../sdv/nexus-sdk-catalog");
    let excerpts = here.join("proto");
    let files = [
        catalog.join("nexus_sample.proto"),
        sdk.join("nexus_sdk.proto"),
        excerpts.join("google_quickstart_tire.proto"),
    ];
    for f in &files {
        println!("cargo:rerun-if-changed={}", f.display());
    }
    let descriptors = protox::compile(&files, [&catalog, &sdk, &excerpts])?;
    prost_build::Config::new().compile_fds(descriptors)?;
    Ok(())
}
