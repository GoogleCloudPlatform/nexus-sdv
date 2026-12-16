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

import { Pool } from 'pg';

let pool: Pool | null = null;

function getPool(): Pool {
  if (!pool) {
    pool = new Pool({
      host: process.env.DB_HOST ?? 'localhost',
      port: parseInt(process.env.DB_PORT ?? '5432', 10),
      user: process.env.DB_USER,
      password: process.env.DB_PASSWORD,
      database: process.env.DB_NAME,
      connectionTimeoutMillis: 5000,
      ssl: false,
    });
  }
  return pool;
}

export async function getAllowedVehicleIds(groups: string[]): Promise<string[] | undefined> {
  if (!process.env.DB_NAME) return undefined;
  if (!groups.length) return [];
  const result = await getPool().query<{ vehicle_id: string }>(
    'SELECT DISTINCT vehicle_id FROM vehicle_groups WHERE group_name = ANY($1)',
    [groups],
  );
  return result.rows.map((r) => r.vehicle_id);
}
