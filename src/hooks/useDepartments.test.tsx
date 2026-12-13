import { afterEach, describe, expect, it, vi } from 'vitest';
import { cleanup, renderHook, waitFor } from '@testing-library/react';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { useDepartments, useDeleteDepartment, useReplaceWithTemplate } from './useDepartments';
import type { ReactNode } from 'react';

const state = vi.hoisted(() => ({
  auth: { user: { id: 'a' }, profile: { id: 'a', organization_id: 'lab-a' }, roles: [], loading: false, isAdmin: true },
  from: vi.fn(),
}));
vi.mock('@/hooks/useAuth', () => ({ useAuth: () => state.auth }));
vi.mock('@/integrations/supabase/client', () => ({ supabase: { from: state.from } }));

describe('department browser access (#9, #18)', () => {
  afterEach(() => { cleanup(); state.from.mockReset(); });
  it('queries and caches only the current authenticated laboratory, then refuses a stale profile', async () => {
    const makeQuery = () => {
      let org = '';
      const q = {
        select: vi.fn(() => q),
        eq: vi.fn((field: string, value: string) => { if (field === 'organization_id') org = value; return q; }),
        order: vi.fn(() => q),
        range: vi.fn(async () => ({ count: 1, error: null, data: [{
          id: org, organization_id: org, name: org, slug: org, icon: 'beaker', sort_order: 1,
          is_active: true, created_at: '', created_by: null, analyte_groups: [],
        }] })),
      };
      return q;
    };
    state.from.mockImplementation(makeQuery);
    state.auth = { user: { id: 'a' }, profile: { id: 'a', organization_id: 'lab-a' }, roles: [], loading: false, isAdmin: true };
    const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
    const wrapper = ({ children }: { children: ReactNode }) => <QueryClientProvider client={client}>{children}</QueryClientProvider>;
    const view = renderHook(() => useDepartments(), { wrapper });
    await waitFor(() => expect(view.result.current.data?.[0].name).toBe('lab-a'));
    state.auth = { ...state.auth, user: { id: 'b' } };
    view.rerender();
    expect(view.result.current.data).toBeUndefined();
    state.auth = { ...state.auth, profile: { id: 'b', organization_id: 'lab-b' } };
    view.rerender();
    await waitFor(() => expect(view.result.current.data?.[0].name).toBe('lab-b'));
    expect(state.from).toHaveBeenCalledTimes(2);
  });
  it('refuses legacy hard deletion and destructive replacement without any database call', async () => {
    const client = new QueryClient({ defaultOptions: { mutations: { retry: false } } });
    const wrapper = ({ children }: { children: ReactNode }) => <QueryClientProvider client={client}>{children}</QueryClientProvider>;
    const view = renderHook(() => ({ remove: useDeleteDepartment(), replace: useReplaceWithTemplate() }), { wrapper });
    await expect(view.result.current.remove.mutateAsync('d')).rejects.toThrow('deactivate');
    await expect(view.result.current.replace.mutateAsync([])).rejects.toThrow('Destructive');
    expect(state.from).not.toHaveBeenCalled();
  });
});
