import { describe, expect, it, vi } from 'vitest';
import { prepareInvitation, deliverInvitation, invitationProviderOutcome } from '../../supabase/functions/send-invitation/request';

const actor = { userId: 'admin', orgId: 'lab-a' };
const wet = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
const custom = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';
const departments = [
  { id: wet, name: 'Wet <Chemistry>', slug: 'wet-chemistry', organization_id: 'lab-a', is_active: true },
  { id: custom, name: 'Mining', slug: 'mining-lab', organization_id: 'lab-a', is_active: true },
];
const body = (roles: unknown) => ({ expected_actor: 'admin', expected_lab: 'lab-a', email: ' Staff@Example.test ', roles });
describe('scope-bound invitation preflight (#12)', () => {
  it('binds the request to the actual caller and laboratory before department access', async () => {
    const load = vi.fn(async () => departments);
    for (const altered of [{ expected_actor: 'other' }, { expected_lab: 'lab-b' }, { expected_lab: undefined }])
      expect(await prepareInvitation({ ...body([{ role: 'admin' }]), ...altered }, actor, load)).toMatchObject({ ok: false, status: 403 });
    expect(load).not.toHaveBeenCalled();
  });
  it('retains exact enum roles, derives legacy sections and uses authoritative department names', async () => {
    const load = vi.fn(async () => departments);
    expect(await prepareInvitation(body([
      { role: 'wet_chemistry_analyst', department_id: wet, lab_section: 'microbiology' },
      { role: 'lab_supervisor', department_id: custom, lab_section: 'wet_chemistry' },
      { role: 'qa_officer' },
    ]), actor, load)).toEqual({
      ok: true, email: 'staff@example.test',
      roles: [{ role: 'wet_chemistry_analyst', department_id: wet, lab_section: 'wet_chemistry' },
        { role: 'lab_supervisor', department_id: custom }, { role: 'qa_officer' }],
      rolesDisplay: 'Analyst (Wet <Chemistry>), Lab Supervisor (Mining), QA Officer',
    });
    expect(load).toHaveBeenCalledWith([wet, custom]);
  });
  it('refuses malformed and duplicate role selections before lookup', async () => {
    const load = vi.fn(async () => departments);
    for (const roles of [null, [], [null], [{ role: 'owner' }], [{ role: 'toString' }],
      [{ role: 'analyst', department_id: wet }], [{ role: 'lab_supervisor' }],
      [{ role: 'qa_officer', department_id: wet }], [{ role: 'admin' }, { role: 'admin' }],
      [{ role: 'wet_chemistry_analyst', department_id: wet }, { role: 'instrumentation_analyst', department_id: wet.toUpperCase() }],
      [{ role: 'lab_supervisor', department_id: 'bad-id' }]])
      expect(await prepareInvitation(body(roles), actor, load)).toMatchObject({ ok: false, status: 400 });
    expect(load).not.toHaveBeenCalled();
  });
  it('fails closed for missing, inactive or foreign departments', async () => {
    for (const rows of [[], [{ ...departments[0], is_active: false }], [{ ...departments[0], organization_id: 'lab-b' }]])
      expect(await prepareInvitation(body([{ role: 'lab_supervisor', department_id: wet }]), actor, async () => rows)).toMatchObject({ ok: false, status: 400 });
  });
  it('does not require department lookup for valid global roles', async () => {
    const load = vi.fn(async () => departments);
    expect(await prepareInvitation(body([{ role: 'admin' }]), actor, load)).toMatchObject({ ok: true, roles: [{ role: 'admin' }] });
    expect(load).not.toHaveBeenCalled();
  });
});
describe('invitation delivery receipts', () => {
  it('never contacts the provider when reservation is refused', async () => {
    const send = vi.fn(async () => 'confirmed' as const);
    expect(await deliverInvitation({ reserve: async () => null, send, cancelPending: async () => true })).toMatchObject({ ok: false });
    expect(send).not.toHaveBeenCalled();
  });
  it('returns a confirmed database identifier after provider receipt only', async () => {
    const cancelPending = vi.fn(async () => true);
    expect(await deliverInvitation({ reserve: async () => 'id', send: async () => 'confirmed', cancelPending })).toEqual({ ok: true, invitation_id: 'id' });
    expect(cancelPending).not.toHaveBeenCalled();
  });
  it('removes only a refused pending invitation and does not remove an uncertain delivery', async () => {
    const cancelPending = vi.fn(async () => true);
    expect(await deliverInvitation({ reserve: async () => 'id', send: async () => 'refused', cancelPending })).toMatchObject({ ok: false });
    expect(cancelPending).toHaveBeenCalledWith('id');
    cancelPending.mockClear();
    expect(await deliverInvitation({ reserve: async () => 'id', send: async () => 'unknown', cancelPending })).toMatchObject({ ok: false, error: expect.stringContaining('Check pending invitations') });
    expect(cancelPending).not.toHaveBeenCalled();
  });
  it('does not advise blind retries if refused delivery could not be cancelled', async () => {
    expect(await deliverInvitation({ reserve: async () => 'id', send: async () => 'refused', cancelPending: async () => false })).toMatchObject({ ok: false, error: expect.stringContaining('Check pending invitations') });
  });
});

describe('provider receipt classification', () => {
  it('recognizes only a concrete message ID and explicit provider refusals', () => {
    expect(invitationProviderOutcome({ data: { id: 'mail-id' }, error: null })).toBe('confirmed');
    for (const name of ['validation_error', 'invalid_from_address', 'rate_limit_exceeded'])
      expect(invitationProviderOutcome({ data: null, error: { name } })).toBe('refused');
    for (const result of [null, {}, { data: {} }, { data: { id: ' ' } },
      { error: { name: 'application_error' } }, { error: { name: 'internal_server_error' } },
      { error: { name: 'unrecognized_error' } }, { data: { id: 'id' }, error: { name: 'validation_error' } }])
      expect(invitationProviderOutcome(result)).toBe('unknown');
  });
  it('preserves the reserved invitation after an interrupted provider response', async () => {
    const cancelPending = vi.fn(async () => true);
    expect(await deliverInvitation({ reserve: async () => 'id', send: async () => { throw new Error('network interrupted'); }, cancelPending }))
      .toMatchObject({ ok: false, error: expect.stringContaining('Check pending invitations') });
    expect(cancelPending).not.toHaveBeenCalled();
  });
});
