import { beforeEach, describe, expect, it, vi } from 'vitest';
import { useParameterConfigsByParameter, useCreateParameterConfig, useUpdateParameterConfig, useDeleteParameterConfig } from './useParameterConfigs';

const fixture = vi.hoisted(() => {
  const auth = {
    user: { id: 'admin-a' },
    profile: { id: 'admin-a', organization_id: 'lab-a' },
    loading: false,
    roles: [{ role: 'admin', department_id: null, lab_section: null }],
  };
  const chain = {
    select: vi.fn(), eq: vi.fn(), limit: vi.fn(), insert: vi.fn(),
    update: vi.fn(), delete: vi.fn(), single: vi.fn(),
    order: vi.fn(), range: vi.fn(),
  };
  return { auth, chain, from: vi.fn(), identity: vi.fn(), query: vi.fn(), invalidate: vi.fn() };
});
vi.mock('@tanstack/react-query', () => ({
  useQuery: fixture.query,
  useMutation: (options: { mutationFn: (...args: never[]) => unknown }) => ({ mutateAsync: options.mutationFn }),
  useQueryClient: () => ({ invalidateQueries: fixture.invalidate }),
}));
vi.mock('@/hooks/useAuth', () => ({ useAuth: () => fixture.auth }));
vi.mock('@/hooks/useCommercialScope', () => ({
  useCommercialScope: () => ({ orgId: 'lab-a', userId: 'admin-a' }),
  requireCommercialIdentity: fixture.identity,
}));
vi.mock('@/integrations/supabase/client', () => ({ supabase: { from: fixture.from } }));

const input = { parameter_id: 'p1', method_id: 'm1', matrix: 'surface_water', canonical_unit: 'mg/L', mdl: 0.01, loq: 0.02 };

beforeEach(() => {
  vi.resetAllMocks();
  fixture.auth.user.id = 'admin-a';
  fixture.auth.profile.id = 'admin-a';
  fixture.auth.roles = [{ role: 'admin', department_id: null, lab_section: null }];
  fixture.identity.mockResolvedValue({ orgId: 'lab-a', userId: 'admin-a' });
  fixture.from.mockReturnValue(fixture.chain);
  for (const key of ['select', 'eq', 'insert', 'update', 'delete', 'order'] as const) {
    fixture.chain[key].mockReturnValue(fixture.chain);
  }
  fixture.chain.limit.mockResolvedValue({ data: [], error: null });
  fixture.chain.single.mockResolvedValue({ data: { id: 'c1' }, error: null });
});

describe('parameter configuration actor and laboratory scope', () => {
  it('does not reuse parameter cache across actors or role changes, and fails closed on mismatched profile', () => {
    useParameterConfigsByParameter('p1');
    const first = fixture.query.mock.calls[0][0];
    expect(first.enabled).toBe(true);
    fixture.auth.user.id = 'analyst-b';
    fixture.auth.profile.id = 'analyst-b';
    fixture.auth.roles = [{ role: 'analyst', department_id: null, lab_section: null }];
    useParameterConfigsByParameter('p1');
    const next = fixture.query.mock.calls[1][0];
    expect(next.enabled).toBe(true);
    expect(next.queryKey).not.toEqual(first.queryKey);
    fixture.auth.roles = [{ role: 'qa_officer', department_id: null, lab_section: null }];
    useParameterConfigsByParameter('p1');
    expect(fixture.query.mock.calls[2][0].queryKey).not.toEqual(next.queryKey);
    fixture.auth.profile.id = 'stale-user';
    useParameterConfigsByParameter('p1');
    expect(fixture.query.mock.calls[3][0].enabled).toBe(false);
  });

  it('reads more than one page while preserving exact laboratory and parameter filters', async () => {
    const rows = Array.from({ length: 201 }, (_, i) => ({ id: String(i) }));
    fixture.chain.range
      .mockResolvedValueOnce({ data: rows.slice(0, 200), count: 201, error: null })
      .mockResolvedValueOnce({ data: rows.slice(200), count: 201, error: null });
    useParameterConfigsByParameter('p1');
    const result = await fixture.query.mock.calls[0][0].queryFn();
    expect(result).toEqual(rows);
    expect(fixture.chain.range.mock.calls).toEqual([[0, 199], [200, 399]]);
    expect(fixture.chain.eq).toHaveBeenCalledWith('organization_id', 'lab-a');
    expect(fixture.chain.eq).toHaveBeenCalledWith('parameter_id', 'p1');
    expect(fixture.chain.order).toHaveBeenCalledWith('id');
  });

  it('refuses to create, update or delete after a stale session is detected', async () => {
    fixture.identity.mockRejectedValue(new Error('Laboratory session unavailable'));
    await expect(useCreateParameterConfig().mutateAsync(input)).rejects.toThrow('Laboratory session unavailable');
    await expect(useUpdateParameterConfig().mutateAsync({ id: 'c1', mdl: 0.03 })).rejects.toThrow('Laboratory session unavailable');
    await expect(useDeleteParameterConfig().mutateAsync('c1')).rejects.toThrow('Laboratory session unavailable');
    expect(fixture.from).not.toHaveBeenCalled();
  });

  it('rechecks the actor after the duplicate lookup before inserting', async () => {
    fixture.identity.mockResolvedValueOnce({ orgId: 'lab-a', userId: 'admin-a' })
      .mockRejectedValueOnce(new Error('Laboratory session unavailable'));
    await expect(useCreateParameterConfig().mutateAsync(input)).rejects.toThrow('Laboratory session unavailable');
    expect(fixture.chain.insert).not.toHaveBeenCalled();
  });

  it('binds create and update to the authenticated laboratory without accepting a caller-supplied organization', async () => {
    await useCreateParameterConfig().mutateAsync({ ...input, organization_id: 'lab-b' });
    expect(fixture.chain.insert).toHaveBeenCalledWith({ ...input, organization_id: 'lab-a' });
    await useUpdateParameterConfig().mutateAsync({ id: 'c1', organization_id: 'lab-b', mdl: 0.03, loq: 0.04 });
    expect(fixture.chain.update).toHaveBeenCalledWith({ mdl: 0.03, loq: 0.04 });
    expect(fixture.chain.eq).toHaveBeenCalledWith('organization_id', 'lab-a');
    expect(fixture.chain.eq).toHaveBeenCalledWith('id', 'c1');
  });

  it('refuses deletion when no exact laboratory row was affected', async () => {
    fixture.chain.select.mockResolvedValue({ data: [], error: null });
    await expect(useDeleteParameterConfig().mutateAsync('c1')).rejects.toThrow('Configuration was not deleted');
    expect(fixture.chain.eq).toHaveBeenCalledWith('organization_id', 'lab-a');
    expect(fixture.chain.eq).toHaveBeenCalledWith('id', 'c1');
    expect(fixture.chain.select).toHaveBeenCalledWith('id');
  });

  it('accepts a confirmed deletion of the exact scoped record', async () => {
    fixture.chain.select.mockResolvedValue({ data: [{ id: 'c1' }], error: null });
    await expect(useDeleteParameterConfig().mutateAsync('c1')).resolves.toBeUndefined();
    expect(fixture.chain.eq).toHaveBeenCalledWith('organization_id', 'lab-a');
  });
});
