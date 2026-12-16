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

export interface DeviceRow {
  deviceId: string;
  lastSeen: string;
  /** Keys are BigTable column qualifiers in `family:qualifier` format, e.g. `dynamic:battery.temp` */
  columns: Record<string, string>;
}

export interface DevicesResponse {
  devices: DeviceRow[];
}

export interface TimeSeriesRow {
  timestamp: string;
  /** Keys are BigTable column qualifiers in `family:qualifier` format, e.g. `dynamic:battery.temp` */
  values: Record<string, string>;
}

export interface DeviceDetailResponse {
  deviceId: string;
  columns: string[];
  rows: TimeSeriesRow[];
  nextCursor?: string | null;
  hasMore?: boolean;
}

export type TimeRange = '1h' | '6h' | '24h' | '7d';

export const TIME_RANGE_MS: Record<TimeRange, number> = {
  '1h': 60 * 60 * 1000,
  '6h': 6 * 60 * 60 * 1000,
  '24h': 24 * 60 * 60 * 1000,
  '7d': 7 * 24 * 60 * 60 * 1000,
};
