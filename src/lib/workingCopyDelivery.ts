/** A working copy may be built asynchronously, but must not be delivered after
 * its actor, laboratory, role assignments or underlying evidence have changed. */
export interface WorkingCopyGrant { role: string; department_id: string | null; lab_section: string | null }
export function workingCopyRoleKey(roles: readonly WorkingCopyGrant[]): string {
  return JSON.stringify(roles.map(r => JSON.stringify([r.role, r.department_id, r.lab_section])).sort());
}
export function assertWorkingCopyGrant(expected: string, current: readonly WorkingCopyGrant[]): void {
  if (!current.some(r => ['admin', 'lab_supervisor', 'qa_officer'].includes(r.role)) || workingCopyRoleKey(current) !== expected)
    throw new Error('Report access changed. Reopen the export dialog.');
}
export async function prepareWorkingCopy<T>(options: {
  active: () => boolean;
  authorize: () => Promise<void>;
  read: () => Promise<T>;
  build: (evidence: T) => Promise<Blob>;
}): Promise<Blob> {
  const check = () => { if (!options.active()) throw new Error('Report export session ended'); };
  check();
  await options.authorize(); check();
  const initial = await options.read(); check();
  const fingerprint = JSON.stringify(initial);
  const blob = await options.build(initial); check();
  const current = await options.read(); check();
  if (JSON.stringify(current) !== fingerprint) throw new Error('Report data changed. Review the latest results before exporting.');
  await options.authorize(); check();
  return blob;
}
