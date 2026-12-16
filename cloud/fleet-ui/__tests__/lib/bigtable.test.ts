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

// Reset module registry between tests so the singleton is fresh
beforeEach(() => {
  jest.resetModules();
});

describe('getTelemetryTable', () => {
  it('returns a Table object pointing at the telemetry table for configured project and instance', () => {
    process.env.BIGTABLE_PROJECT_ID = 'test-project';
    process.env.BIGTABLE_INSTANCE_ID = 'test-instance';

    // Import fresh after env vars are set and modules are reset
    // eslint-disable-next-line @typescript-eslint/no-require-imports
    const { getTelemetryTable } = require('@/lib/bigtable');
    const table = getTelemetryTable();

    // The SDK builds a full resource path from the env vars
    expect(table.name).toBe(
      'projects/test-project/instances/test-instance/tables/telemetry'
    );
  });
});
