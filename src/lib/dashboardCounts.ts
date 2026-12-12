/** Exact count responses must never silently become zero on an error. */
export function requireExactCount(response: { count: number | null; error: unknown }): number {
  if (response.error) throw response.error;
  if (response.count === null || !Number.isSafeInteger(response.count) || response.count < 0) {
    throw new Error('Dashboard count unavailable');
  }
  return response.count;
}
