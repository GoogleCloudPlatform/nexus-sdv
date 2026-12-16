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

import { render, screen, act, fireEvent } from '@testing-library/react';
import Sidebar from '@/components/sidebar';

const mockClose = jest.fn();

class MockEventSource {
  onmessage: ((e: MessageEvent) => void) | null = null;
  onerror: (() => void) | null = null;
  close = mockClose;
  static instances: MockEventSource[] = [];
  constructor(public url: string) { MockEventSource.instances.push(this); }
  emit(data: string) { this.onmessage?.({ data } as MessageEvent); }
  emitError() { this.onerror?.(); }
}

jest.mock('next/navigation', () => ({ usePathname: () => '/telemetry' }));
jest.mock('next-auth/react', () => ({
  useSession: () => ({ data: { user: { email: 'test@example.com' } } }),
  signOut: jest.fn(),
}));

beforeEach(() => {
  MockEventSource.instances = [];
  mockClose.mockReset();
  (global as unknown as { EventSource: unknown }).EventSource = MockEventSource;
  // useScoringMessages persists messages to sessionStorage; without clearing it,
  // one test's messages hydrate into the next.
  window.sessionStorage.clear();
});

// The panel starts collapsed, so its textarea only renders once opened.
function openScoringPanel() {
  fireEvent.click(screen.getByRole('button', { name: /scoring events/i }));
}

describe('Sidebar scoring events', () => {
  it('opens an EventSource to /api/scoring/stream on mount', () => {
    render(<Sidebar />);
    expect(MockEventSource.instances[0].url).toBe('/api/scoring/stream');
  });

  it('starts collapsed and shows the event count in its header', () => {
    render(<Sidebar />);
    expect(screen.queryByRole('textbox')).not.toBeInTheDocument();

    act(() => { MockEventSource.instances[0].emit('{"vehicle":"v1","score":1,"message":"m1"}'); });

    const toggle = screen.getByRole('button', { name: /scoring events \(1\)/i });
    expect(toggle).toHaveAttribute('aria-expanded', 'false');
    expect(screen.queryByRole('textbox')).not.toBeInTheDocument();
  });

  it('shows placeholder when no messages received', () => {
    render(<Sidebar />);
    openScoringPanel();
    expect(screen.getByPlaceholderText('No events yet…')).toBeInTheDocument();
  });

  it('displays received messages newest-first in the textarea', () => {
    render(<Sidebar />);
    act(() => { MockEventSource.instances[0].emit('{"vehicle":"v1","score":1,"message":"m1"}'); });
    act(() => { MockEventSource.instances[0].emit('{"vehicle":"v2","score":2,"message":"m2"}'); });
    openScoringPanel();
    const textarea = screen.getByRole('textbox') as HTMLTextAreaElement;
    expect(textarea.value).toBe('v2 - 2 - m2\nv1 - 1 - m1');
  });

  it('falls back to raw text for non-JSON messages', () => {
    render(<Sidebar />);
    act(() => { MockEventSource.instances[0].emit('not-json'); });
    openScoringPanel();
    const textarea = screen.getByRole('textbox') as HTMLTextAreaElement;
    expect(textarea.value).toBe('not-json');
  });

  it('closes the EventSource on error', () => {
    render(<Sidebar />);
    MockEventSource.instances[0].emitError();
    expect(mockClose).toHaveBeenCalledTimes(1);
  });

  it('closes the EventSource on unmount', () => {
    const { unmount } = render(<Sidebar />);
    unmount();
    expect(mockClose).toHaveBeenCalledTimes(1);
  });
});
