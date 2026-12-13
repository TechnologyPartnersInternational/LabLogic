import { afterEach, describe, expect, it, vi } from 'vitest';
import { cleanup, renderHook, waitFor } from '@testing-library/react';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import type { ReactNode } from 'react';
import { useComplianceDocuments, useDeleteComplianceDocument } from './useComplianceDocuments';

const state = vi.hoisted(() => ({
  auth: { user: { id: 'a' }, profile: { id: 'a', organization_id: 'lab-a' }, roles: [], loading: false, isAdmin: true, isLabSupervisor: false },
  from: vi.fn(), getUser: vi.fn(), remove: vi.fn(),
}));
vi.mock('@/hooks/useAuth', () => ({ useAuth: () => state.auth }));
vi.mock('@/integrations/supabase/client', () => ({ supabase: {
  from: state.from, auth: { getUser: state.getUser },
  storage: { from: () => ({ remove: state.remove }) },
} }));
vi.mock('sonner', () => ({ toast: { success: vi.fn(), error: vi.fn() } }));

function setup() {
  state.auth = { user: { id: 'a' }, profile: { id: 'a', organization_id: 'lab-a' }, roles: [], loading: false, isAdmin: true, isLabSupervisor: false };
  state.getUser.mockImplementation(async () => ({ data: { user: state.auth.user }, error: null }));
  const client = new QueryClient({ defaultOptions: { queries: { retry: false }, mutations: { retry: false } } });
  return ({ children }: { children: ReactNode }) => <QueryClientProvider client={client}>{children}</QueryClientProvider>;
}

describe('compliance records (#9, #42, #54)', () => {
  afterEach(() => { cleanup(); vi.resetAllMocks(); });
  it('loads more than 1000 scoped records and never displays the previous laboratory after switching identity', async () => {
    const wrapper = setup();
    state.from.mockImplementation(() => {
      let org = '';
      const q = {
        select: vi.fn(() => q), eq: vi.fn((key: string, value: string) => { if (key === 'organization_id') org = value; return q; }),
        order: vi.fn(() => q),
        range: vi.fn(async (from: number, to: number) => {
          const data = Array.from({ length: 1002 }, (_, i) => ({ id: org + i, name: org, expiry_date: '2030-12-31', reminder_days: 30 }));
          return { data: data.slice(from, to + 1), error: null, count: data.length };
        }),
      };
      return q;
    });
    const view = renderHook(() => useComplianceDocuments(), { wrapper });
    await waitFor(() => expect(view.result.current.data?.length).toBe(1002));
    expect(view.result.current.data?.[0].name).toBe('lab-a');
    state.auth = { ...state.auth, user: { id: 'b' } };
    view.rerender();
    expect(view.result.current.data).toBeUndefined();
    state.auth = { ...state.auth, profile: { id: 'b', organization_id: 'lab-b' } };
    view.rerender();
    await waitFor(() => expect(view.result.current.data?.[0].name).toBe('lab-b'));
    state.auth = { ...state.auth, isAdmin: false };
    view.rerender();
    expect(view.result.current.data).toBeUndefined();
  });
  it('requires a confirmed, version-bound delete and retains the uploaded object', async () => {
    const wrapper = setup();
    const q = { delete: vi.fn(() => q), eq: vi.fn(() => q), select: vi.fn(() => q),
      single: vi.fn(async () => ({ data: { id: 'doc' }, error: null })) };
    state.from.mockReturnValue(q);
    const view = renderHook(() => useDeleteComplianceDocument(), { wrapper });
    await view.result.current.mutateAsync({ id: 'doc', updated_at: 'v1' });
    expect(q.eq.mock.calls).toEqual([['organization_id','lab-a'], ['id','doc'], ['updated_at','v1']]);
    expect(state.remove).not.toHaveBeenCalled();
  });
  it('rejects a stale session before mutating any record', async () => {
    const wrapper = setup();
    state.getUser.mockResolvedValue({ data: { user: { id: 'b' } }, error: null });
    const view = renderHook(() => useDeleteComplianceDocument(), { wrapper });
    await expect(view.result.current.mutateAsync({ id: 'doc', updated_at: 'v1' })).rejects.toThrow('session changed');
    expect(state.from).not.toHaveBeenCalled();
  });
});
