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

import { Bigtable } from '@google-cloud/bigtable';
import type { Table } from '@google-cloud/bigtable';

let _client: Bigtable | null = null;
let _table: Table | null = null;

function getClient(): Bigtable {
  if (!_client) {
    // projectId is intentionally optional here — when omitted the SDK resolves
    // the project from Application Default Credentials (ADC). This allows the
    // app to run on GKE without any explicit credential configuration.
    _client = new Bigtable({ projectId: process.env.BIGTABLE_PROJECT_ID });
  }
  return _client;
}

export function getTelemetryTable(): Table {
  if (!_table) {
    const instance = getClient().instance(process.env.BIGTABLE_INSTANCE_ID!);
    _table = instance.table('telemetry');
  }
  return _table;
}
