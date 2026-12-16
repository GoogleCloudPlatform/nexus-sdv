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

import { NextResponse } from 'next/server';
import { getServerSession } from 'next-auth';
import { authOptions } from '@/lib/auth';
import { getDevices } from '@/lib/devices';
import { getAllowedVehicleIds } from '@/lib/acl';

export async function GET() {
  const session = await getServerSession(authOptions);
  if (!session) {
    return NextResponse.json({ error: 'Unauthorized' }, { status: 401 });
  }

  try {
    const allowedIds = await getAllowedVehicleIds(session.groups);
    const devices = await getDevices(allowedIds);
    return NextResponse.json({ devices });
  } catch (err) {
    console.error('[/api/devices]', err);
    return NextResponse.json({ error: 'Internal server error' }, { status: 500 });
  }
}
