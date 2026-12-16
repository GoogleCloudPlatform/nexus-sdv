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

import { GET } from '@/app/api/devices/route';
import { getServerSession } from 'next-auth';
import { getDevices } from '@/lib/devices';
import { getAllowedVehicleIds } from '@/lib/acl';

jest.mock('next-auth', () => ({ getServerSession: jest.fn() }));
jest.mock('@/lib/devices');
jest.mock('@/lib/acl');

describe('GET /api/devices', () => {
  it('returns 401 when not authenticated', async () => {
    (getServerSession as jest.Mock).mockResolvedValue(null);

    const res = await GET();
    const body = await res.json();

    expect(res.status).toBe(401);
    expect(body.error).toBe('Unauthorized');
  });

  it('returns 500 when getDevices throws', async () => {
    (getServerSession as jest.Mock).mockResolvedValue({ user: { email: 'a@test.com' }, groups: ['fleet-a'] });
    (getAllowedVehicleIds as jest.Mock).mockResolvedValue(['dev-001']);
    (getDevices as jest.Mock).mockRejectedValue(new Error('bigtable down'));

    const res = await GET();

    expect(res.status).toBe(500);
  });

  it('returns device list when authenticated', async () => {
    (getServerSession as jest.Mock).mockResolvedValue({ user: { email: 'a@test.com' }, groups: ['fleet-a'] });
    (getAllowedVehicleIds as jest.Mock).mockResolvedValue(['dev-001']);
    (getDevices as jest.Mock).mockResolvedValue([
      { deviceId: 'dev-001', lastSeen: '2024-01-01T00:00:00Z', columns: {} },
    ]);

    const res = await GET();
    const body = await res.json();

    expect(res.status).toBe(200);
    expect(body.devices).toHaveLength(1);
    expect(body.devices[0].deviceId).toBe('dev-001');
  });

  it('calls getAllowedVehicleIds with session groups', async () => {
    (getServerSession as jest.Mock).mockResolvedValue({ user: { email: 'a@test.com' }, groups: ['fleet-a', 'fleet-b'] });
    (getAllowedVehicleIds as jest.Mock).mockResolvedValue([]);
    (getDevices as jest.Mock).mockResolvedValue([]);

    await GET();

    expect(getAllowedVehicleIds).toHaveBeenCalledWith(['fleet-a', 'fleet-b']);
  });

  it('passes the resolved allowedIds to getDevices', async () => {
    (getServerSession as jest.Mock).mockResolvedValue({ user: { email: 'a@test.com' }, groups: ['fleet-a'] });
    (getAllowedVehicleIds as jest.Mock).mockResolvedValue(['vin-001', 'vin-002']);
    (getDevices as jest.Mock).mockResolvedValue([]);

    await GET();

    expect(getDevices).toHaveBeenCalledWith(['vin-001', 'vin-002']);
  });
});
