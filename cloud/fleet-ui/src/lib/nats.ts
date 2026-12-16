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

import { connect, type NatsConnection } from 'nats';

let _nc: NatsConnection | null = null;
let _scoringNc: NatsConnection | null = null;

export async function getNatsConnection(): Promise<NatsConnection> {
  if (!_nc || _nc.isClosed()) {
    _nc = await connect({
      servers: process.env.NATS_URL!,
      user: process.env.NATS_USER!,
      pass: process.env.NATS_PASSWORD!,
    });
  }
  return _nc;
}

export async function getNatsScoringConnection(): Promise<NatsConnection> {
  if (!_scoringNc || _scoringNc.isClosed()) {
    _scoringNc = await connect({
      servers: process.env.NATS_URL!,
      user: process.env.NATS_SCORING_USER!,
      pass: process.env.NATS_SCORING_PASSWORD!,
    });
  }
  return _scoringNc;
}

export function _resetNatsConnection() {
  _nc = null;
  _scoringNc = null;
}
