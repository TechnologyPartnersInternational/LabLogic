import { invitationRecipient } from './message.ts';

const labels: Record<string, string> = {
  wet_chemistry_analyst: 'Analyst', instrumentation_analyst: 'Analyst',
  microbiology_analyst: 'Analyst', lab_supervisor: 'Lab Supervisor',
  qa_officer: 'QA Officer', admin: 'Administrator',
};
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
type Identity = { userId: string; orgId: string };
type Department = { id: string; name: string; slug: string; is_active: boolean; organization_id: string };
type Assignment = { role: string; department_id?: string; lab_section?: string };
type Failure = { ok: false; status: 400 | 403; error: string };
type Prepared = { ok: true; email: string; roles: Assignment[]; rolesDisplay: string };
const invalid = (error: string): Failure => ({ ok: false, status: 400, error });
function record(value: unknown): value is Record<string, unknown> {
  return !!value && typeof value === 'object' && !Array.isArray(value);
}

/** Preflight before reserving a token or contacting the mail provider. The
 * current laboratory and department catalogue, never caller-supplied labels
 * or legacy section, define the invitation. Preserve legacy analyst enum
 * values because these are the actual database roles. */
export async function prepareInvitation(
  body: unknown, identity: Identity,
  readDepartments: (ids: string[]) => Promise<Department[]>,
): Promise<Prepared | Failure> {
  if (!record(body)) return invalid('Invalid invitation request. Review the form.');
  if (body.expected_actor !== identity.userId || body.expected_lab !== identity.orgId)
    return { ok: false, status: 403, error: 'Laboratory session changed. Reopen the invitation form.' };
  const email = invitationRecipient(body.email);
  if (!email || !Array.isArray(body.roles) || !body.roles.length)
    return invalid('Enter a valid email address and at least one role.');
  const selections: Assignment[] = [];
  const unique = new Set<string>();
  for (const entry of body.roles) {
    if (!record(entry) || typeof entry.role !== 'string' ||
        !Object.prototype.hasOwnProperty.call(labels, entry.role))
      return invalid('Select a supported laboratory role.');
    const role = entry.role;
    const analyst = role.endsWith('_analyst');
    const scoped = analyst || role === 'lab_supervisor';
    const department = entry.department_id;
    if (scoped ? typeof department !== 'string' || !uuid.test(department) : department != null)
      return invalid('Choose an active department for each analyst or supervisor role only.');
    const departmentId = scoped ? (department as string).toLowerCase() : undefined;
    const key = (analyst ? 'analyst' : role) + ':' + (departmentId ?? '');
    if (unique.has(key)) return invalid('Remove duplicate role assignments.');
    unique.add(key);
    selections.push({ role, ...(departmentId ? { department_id: departmentId } : {}) });
  }
  const ids = [...new Set(selections.flatMap(r => r.department_id ? [r.department_id] : []))];
  const departments = new Map<string, Department>();
  if (ids.length) {
    for (const d of await readDepartments(ids)) {
      if (d.organization_id !== identity.orgId || !d.is_active || !ids.includes(d.id) || departments.has(d.id))
        return invalid('A selected department is unavailable. Refresh the laboratory departments.');
      departments.set(d.id, d);
    }
    if (departments.size !== ids.length)
      return invalid('A selected department is unavailable. Refresh the laboratory departments.');
  }
  const roles = selections.map(r => {
    if (!r.department_id) return r;
    const section = departments.get(r.department_id)!.slug.replace(/-/g, '_');
    return ['wet_chemistry', 'instrumentation', 'microbiology'].includes(section)
      ? { ...r, lab_section: section } : r;
  });
  const rolesDisplay = roles.map(r => labels[r.role] +
    (r.department_id ? ' (' + departments.get(r.department_id)!.name + ')' : '')).join(', ');
  return { ok: true, email, roles, rolesDisplay };
}

// Resend v2 returns structured error names for rejected HTTP requests.
// Only definite request/auth/rate-limit refusals permit token cancellation.
// A provider/server failure or malformed receipt may still have sent mail.
const definitiveRefusals = new Set([
  'missing_required_field', 'invalid_access', 'invalid_parameter', 'invalid_region',
  'rate_limit_exceeded', 'missing_api_key', 'invalid_api_Key', 'invalid_api_key',
  'invalid_from_address', 'validation_error', 'not_found', 'method_not_allowed',
]);
export function invitationProviderOutcome(result: unknown): 'confirmed' | 'refused' | 'unknown' {
  if (!record(result)) return 'unknown';
  if (result.error != null) {
    return result.data == null && record(result.error) && typeof result.error.name === 'string' &&
      definitiveRefusals.has(result.error.name) ? 'refused' : 'unknown';
  }
  return record(result.data) && typeof result.data.id === 'string' && result.data.id.trim()
    ? 'confirmed' : 'unknown';
}

type DeliveryDeps = {
  reserve: () => Promise<string | null>;
  send: () => Promise<'confirmed' | 'refused' | 'unknown'>;
  cancelPending: (id: string) => Promise<boolean>;
};
type Delivery = { ok: true; invitation_id: string } | { ok: false; error: string };

/** Do not report success without both a persisted invitation and a provider
 * receipt. A lost/unknown send response may have delivered mail: preserve
 * its token and tell the administrator to inspect the pending register. */
export async function deliverInvitation(deps: DeliveryDeps): Promise<Delivery> {
  const id = await deps.reserve();
  if (!id) return { ok: false, error: 'Could not create the invitation. Refresh and try again.' };
  let delivery: 'confirmed' | 'refused' | 'unknown';
  try { delivery = await deps.send(); }
  catch { delivery = 'unknown'; }
  if (delivery === 'confirmed') return { ok: true, invitation_id: id };
  if (delivery === 'refused' && await deps.cancelPending(id))
    return { ok: false, error: 'Could not send the invitation email. Check the recipient and try again.' };
  return { ok: false, error: 'Invitation delivery could not be confirmed. Check pending invitations before retrying.' };
}
