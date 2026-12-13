export type RuleConfigReadiness = 'ready' | 'loading' | 'unavailable';

/** A successful empty configuration read is distinct from a failed or pending read. */
export function ruleConfigReadiness(query: { isSuccess: boolean; isError: boolean; isPending: boolean }): RuleConfigReadiness {
  if (query.isError) return 'unavailable';
  if (query.isPending) return 'loading';
  return query.isSuccess ? 'ready' : 'unavailable';
}

/** Duplicate rules must never silently replace one another. */
export function indexRuleConfigs<T extends { rule_id: string }>(rows: readonly T[]): Record<string, T> {
  const map: Record<string, T> = Object.create(null);
  for (const row of rows) {
    if (!row.rule_id || Object.prototype.hasOwnProperty.call(map, row.rule_id)) throw new Error('Invalid or duplicate scientific rule configuration.');
    map[row.rule_id] = row;
  }
  return map;
}
