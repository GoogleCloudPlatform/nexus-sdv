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

//! Best-effort reporting to vin-registry.
//!
//! A certificate must never be withheld because the registry is slow, broken or
//! absent: the report is spawned onto a background task with a short timeout and
//! its failure is logged, never propagated. With `FACTORY_HELPER_VIN_REGISTRY_URL`
//! unset nothing is sent at all, so a platform without the registry behaves
//! exactly as it did before it existed.

use serde_json::json;
use std::time::Duration;

const TIMEOUT: Duration = Duration::from_secs(2);

pub fn report_issued(base_url: &Option<String>, vin: &str) {
    let Some(base) = base_url.clone() else { return };
    let vin = vin.to_string();
    tokio::spawn(async move {
        let body = json!({
            "vin": vin,
            "source": "factory-helper",
            "action": "factory-certificate-issued",
            "result": "success",
        });
        let client = match reqwest::Client::builder().timeout(TIMEOUT).build() {
            Ok(c) => c,
            Err(e) => {
                tracing::warn!("vin-registry: building client failed: {e}");
                return;
            }
        };
        match client.post(format!("{base}/v1/events")).json(&body).send().await {
            Ok(r) if r.status().is_success() => tracing::debug!("vin-registry: reported {vin}"),
            Ok(r) => tracing::warn!("vin-registry: rejected report for {vin}: HTTP {}", r.status()),
            Err(e) => tracing::warn!("vin-registry: report for {vin} failed: {e}"),
        }
    });
}
