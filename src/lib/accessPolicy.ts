/** UI authorization only. Database RLS and workflow guards remain authoritative. */
export interface AccessRoles {
  isAdmin: boolean;
  isLabSupervisor: boolean;
  isQaOfficer: boolean;
}
export function canAccessRoute(path: string, roles: AccessRoles): boolean {
  const normalized = path.replace(/\/+$/, '') || '/';
  if (normalized === '/setup' || normalized.startsWith('/config/') || normalized.startsWith('/admin/')) return roles.isAdmin;
  if (['/review', '/reports', '/completed'].includes(normalized)) return roles.isAdmin || roles.isLabSupervisor || roles.isQaOfficer;
  if (normalized === '/validations' || normalized === '/audit') return roles.isAdmin || roles.isQaOfficer;
  return ['/', '/analytics', '/projects', '/samples', '/results', '/settings/profile'].includes(normalized)
    || /^\/(projects|results)\/[^/]+$/.test(normalized);
}
export function canReleaseFromReports(roles: AccessRoles): boolean {
  // Preserve existing release permission; QA-only reporting is read-only until policy is agreed.
  return roles.isAdmin || roles.isLabSupervisor;
}
export type ReviewStage = 'pending_review' | 'reviewed';
export function canActOnReviewStage(stage: ReviewStage, roles: AccessRoles): boolean {
  // An administrative account alone is not an analytical authorization.
  return stage === 'pending_review' ? roles.isLabSupervisor : roles.isQaOfficer;
}
export function nextReviewStatus(stage: ReviewStage): 'reviewed' | 'approved' {
  return stage === 'pending_review' ? 'reviewed' : 'approved';
}
export function canAccessDepartment(id: string, roles: AccessRoles, assignments: readonly {department_id: string | null}[]): boolean {
  return roles.isAdmin || assignments.some(a => a.department_id === id);
}
export function matchesDepartment(parameter: {department_id?: string | null; lab_section?: string | null}, departmentId: string, legacySection: string): boolean {
  // Explicit assignment always wins; legacy fallback only for unmapped standard sections.
  return parameter.department_id ? parameter.department_id === departmentId
    : ['wet_chemistry','instrumentation','microbiology'].includes(legacySection) && parameter.lab_section === legacySection;
}

/** A departmental action must use the same explicit assignment as its entry grid. */
export function departmentDraftResults<T extends {status:string; entered_value:string|null; parameter_config?:{parameter?:{department_id?:string|null;lab_section?:string|null}|null}|null}>(results: readonly T[], departmentId:string, legacySection:string):T[] {
  if (!departmentId) return [];
  return results.filter(result => {
    const parameter = result.parameter_config?.parameter;
    return result.status === 'draft' && !!result.entered_value?.trim() &&
      !!parameter && matchesDepartment(parameter,departmentId,legacySection);
  });
}

/** Explicit IDs stay separate even when two departments share a legacy enum. */
export function departmentProgressKey(parameter?: {department_id?:string|null;lab_section?:string|null}|null):string {
  return parameter?.department_id ? `department:${parameter.department_id}` : parameter?.lab_section || 'unknown';
}

/** Counts describe only rows visible to this actor under the server's access policy. */
export function departmentSubmissionSummary<T extends {status:string;entered_value:string|null;entered_by:string|null;parameter_config?:{parameter?:{department_id?:string|null;lab_section?:string|null}|null}|null}>(rows:readonly T[], departmentId:string, legacySection:string, actorId:string|null|undefined) {
  if (!departmentId || !actorId) return {eligible:[] as T[],blank:0,other:0};
  const draft=rows.filter(row => {
    const parameter=row.parameter_config?.parameter;
    return row.status==='draft' && !!parameter && matchesDepartment(parameter,departmentId,legacySection);
  });
  const filled=departmentDraftResults(draft,departmentId,legacySection);
  return {
    eligible:filled.filter(row=>row.entered_by===actorId),
    blank:draft.length-filled.length,
    other:filled.filter(row=>row.entered_by!==actorId).length,
  };
}
