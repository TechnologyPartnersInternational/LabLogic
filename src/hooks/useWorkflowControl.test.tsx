import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { cleanup, renderHook, waitFor } from '@testing-library/react';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { useRecordedAlertCount, useWorkflowControl } from './useWorkflowControl';
import type { ReactNode } from 'react';

const state = vi.hoisted(() => ({
  auth: {
    user: { id: 'a' }, profile: { id: 'a', organization_id: 'lab-a' },
    roles: [] as { role: string; department_id: string | null; lab_section: string | null }[],
    loading: false, isAdmin: true, isLabSupervisor: false, isQaOfficer: false,
  },
  from: vi.fn(),
  reads: [] as { table: string; organization: string; offset: number }[],
}));
vi.mock('@/hooks/useAuth', () => ({ useAuth: () => state.auth }));
vi.mock('@/integrations/supabase/client', () => ({ supabase: { from: state.from } }));

function makeWrapper() {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  return ({ children }: { children: ReactNode }) => <QueryClientProvider client={client}>{children}</QueryClientProvider>;
}

describe('workflow dashboard query scope', () => {
  beforeEach(() => {
    state.reads.length = 0;
    state.auth = { user: { id: 'a' }, profile: { id: 'a', organization_id: 'lab-a' }, roles: [], loading: false, isAdmin: true, isLabSupervisor: false, isQaOfficer: false };
    state.from.mockImplementation((table: string) => {
      let organization = '';
      const q = {
        select: vi.fn(() => q),
        eq: vi.fn((field: string, value: string) => { if (field === 'organization_id') organization = value; return q; }),
        order: vi.fn(() => q),
        range: vi.fn(async (offset: number, end: number) => {
          state.reads.push({ table, organization, offset });
          const count = table === 'results' ? 201 : 1;
          return { count, error: null, data: Array.from({ length: Math.min(count - offset, end - offset + 1) }, (_, i) => ({ id: organization + '-' + table + '-' + (offset + i) })) };
        }),
        then: (resolve: (value: { count: number; error: null }) => unknown) => Promise.resolve({ count: 3, error: null }).then(resolve),
      };
      return q;
    });
  });
  afterEach(() => { cleanup(); state.from.mockReset(); });

  it('reads every visible result page and does not reuse the previous laboratory cache when identity changes', async () => {
    const view = renderHook(() => useWorkflowControl(), { wrapper: makeWrapper() });
    await waitFor(() => expect(view.result.current.data?.results).toHaveLength(201));
    expect(state.reads).toContainEqual({ table: 'results', organization: 'lab-a', offset: 200 });
    expect(state.reads.every(read => read.organization === 'lab-a')).toBe(true);
    const before = state.from.mock.calls.length;
    state.auth = { ...state.auth, user: { id: 'b' } };
    view.rerender();
    expect(view.result.current.data).toBeUndefined();
    expect(state.from).toHaveBeenCalledTimes(before);
    state.auth = { ...state.auth, profile: { id: 'b', organization_id: 'lab-b' } };
    view.rerender();
    await waitFor(() => expect(view.result.current.data?.results[0].id).toBe('lab-b-results-0'));
  });

  it('does not query recorded validation counts for a user without validation access', async () => {
    state.auth = { ...state.auth, isAdmin: false };
    const view = renderHook(() => useRecordedAlertCount(), { wrapper: makeWrapper() });
    expect(view.result.current.data).toBeUndefined();
    expect(state.from).not.toHaveBeenCalled();
    state.auth = { ...state.auth, isQaOfficer: true, roles: [{ role: 'qa_officer', department_id: null, lab_section: null }] };
    view.rerender();
    await waitFor(() => expect(view.result.current.data).toBe(3));
    expect(state.from).toHaveBeenCalledWith('validation_errors');
  });
});
