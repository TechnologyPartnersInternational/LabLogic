/** Sample completion is an authoritative lifecycle state, not a count of RLS-visible rows. */
export function isSampleFinished(status: string): boolean {
  return status === 'completed' || status === 'released';
}

/** Only an exact, non-empty approved set may display 100%. */
export function visibleApprovalPercent(approved: number, total: number): number {
  if (total <= 0) return 0;
  return approved === total ? 100 : Math.min(99, Math.round(approved / total * 100));
}
