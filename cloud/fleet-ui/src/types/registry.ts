/**
 * Copyright (c) 2026 Valtech Mobility, All Rights Reserved.
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *         http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

export interface VinSummary {
  vin: string;
  events: number;
  first_seen: string;
  last_seen: string;
  last_action: string;
  last_result: string;
}

export interface VinsResponse {
  vins: VinSummary[];
  /** True when the caller holds nexus-admin and therefore sees every identity. */
  unfiltered: boolean;
  /** True when no vin-registry is configured on this platform. */
  unavailable?: boolean;
}

export interface VinEvent {
  created_at: string;
  action: string;
  source: string;
  result: string;
  /** Accepted by the registry's write path, but no caller sends it yet. */
  detail?: string;
}

export interface VinEventsResponse {
  vin: string;
  events: VinEvent[];
  /** True when no vin-registry is configured on this platform. */
  unavailable?: boolean;
}
