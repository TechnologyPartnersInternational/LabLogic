const dateFields = [
  ['sample_collection_date', 'Collection date'],
  ['sample_receipt_date', 'Receipt date'],
  ['analysis_start_date', 'Analysis start date'],
  ['analysis_end_date', 'Analysis end date'],
  ['results_issued_date', 'Results issue date'],
] as const;
type DateField = typeof dateFields[number][0];
export function projectDateIssue(dates: Partial<Record<DateField, string | null>>) {
  let prior: { value: string; label: string } | undefined;
  for (const [field, label] of dateFields) {
    const value = dates[field];
    if (!value) continue;
    if (prior && value < prior.value) return { field, message: `${label} cannot be earlier than ${prior.label.toLowerCase()}.` };
    prior = { value, label };
  }
  return null;
}
export function commercialIdentity(scope: { enabled: boolean; orgId: string | null | undefined; userId?: string }, currentUserId: string | null | undefined) {
  if (!scope.enabled || !scope.orgId || !scope.userId || scope.userId !== currentUserId) throw new Error('Laboratory session changed; reload and try again.');
  return { orgId: scope.orgId, userId: scope.userId };
}
