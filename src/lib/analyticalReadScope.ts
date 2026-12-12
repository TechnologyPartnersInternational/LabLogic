/** Read cache identity must match the authenticated profile and current assignments. */
export function analyticalReadScope(userId: string | null | undefined, profile: { id: string; organization_id: string | null } | null, roles: readonly { role: string; department_id: string | null; lab_section: string | null }[], loading: boolean) {
  const orgId = !loading && userId && profile?.id === userId ? profile.organization_id : null;
  const roleKey = JSON.stringify(roles.map(r => JSON.stringify([r.role, r.department_id, r.lab_section])).sort());
  return { orgId, enabled: !!orgId, key: [userId ?? null, orgId, roleKey] as const };
}

/** Never let a missing catalogue row or duplicate analytical cell become a plausible empty grid. */
export function analyticalGridIssue(results: readonly { sample_id: string; parameter_config_id: string; parameter_config?: { parameter?: unknown } | null }[], configIds: ReadonlySet<string>): string | null {
  const seen = new Set<string>();
  for (const r of results) {
    if (!r.parameter_config?.parameter || !configIds.has(r.parameter_config_id)) return 'A result refers to a missing or inaccessible parameter configuration.';
    const key = JSON.stringify([r.sample_id, r.parameter_config_id]);
    if (seen.has(key)) return 'Duplicate results exist for a sample and configuration. Resolve them before entering or calculating values.';
    seen.add(key);
  }
  return null;
}
