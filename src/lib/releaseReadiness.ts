export type ReleaseSample = { id: string; status: string };
export type ReleaseResult = { sample_id: string; status: string; entered_value: string | null };

/** Derive readiness from all analytical rows, not stale sample status flags. */
export function summarizeReleaseReadiness(samples: readonly ReleaseSample[], results: readonly ReleaseResult[]) {
  const states = new Map(samples.map(s => [s.id, { count: 0, valid: true }]));
  if (states.size !== samples.length) throw new Error('Duplicate sample in release queue');
  for (const r of results) {
    const state = states.get(r.sample_id);
    if (!state) throw new Error('Unexpected result in release queue');
    state.count++;
    state.valid = state.valid && r.status === 'approved' && !!r.entered_value?.trim();
  }
  const completedSamples = [...states.values()].filter(s => s.count > 0 && s.valid).length;
  return {
    totalSamples: samples.length,
    completedSamples,
    releasedSamples: samples.filter(s => s.status === 'released').length,
    isReadyForRelease: samples.length > 0 && completedSamples === samples.length,
    // Active projects must remain visible even after a legacy partial release.
    isFullyReleased: false,
  };
}
