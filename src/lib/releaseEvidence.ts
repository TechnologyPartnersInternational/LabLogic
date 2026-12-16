/** Server-derived release counts. Reject incomplete or contradictory evidence. */
export function readReleaseEvidence(value: unknown) {
  if (typeof value !== 'object' || value === null || Array.isArray(value)) throw new Error('Release readiness unavailable');
  const row = value as Record<string, unknown>;
  const count = (key: string): number => {
    const n = row[key];
    if (typeof n !== 'number' || !Number.isSafeInteger(n) || n < 0) throw new Error('Invalid release readiness count');
    return n;
  };
  const totalSamples = count('total_samples');
  const completedSamples = count('completed_samples');
  const releasedSamples = count('released_samples');
  const totalResults = count('total_results');
  const approvedResults = count('approved_results');
  const allApproved = row.all_approved;
  const isReadyForRelease = row.is_ready_for_release;
  if (typeof allApproved !== 'boolean' || typeof isReadyForRelease !== 'boolean' ||
      completedSamples > totalSamples || releasedSamples > totalSamples || approvedResults > totalResults ||
      (allApproved && (totalSamples === 0 || completedSamples !== totalSamples || totalResults < totalSamples || approvedResults !== totalResults)) ||
      (isReadyForRelease && !allApproved)) throw new Error('Contradictory release readiness evidence');
  return {totalSamples, completedSamples, releasedSamples, totalResults, approvedResults,
    pendingResults: totalResults - approvedResults, allApproved, isReadyForRelease, isFullyReleased: false};
}
