/** Read all visible rows in stable primary-key order. Empty page is the only
 * completion marker: a server-side row cap may be lower than our requested limit.
 * This is a live read, not a transactionally consistent audit snapshot. */
export async function fetchIdPages<T extends { id: string }>(
  fetchPage: (after: string | null, limit: number) => Promise<readonly T[]>,
  signal?: AbortSignal,
  limit = 500,
): Promise<T[]> {
  if (!Number.isInteger(limit) || limit < 1) throw new Error('Invalid page size');
  let after: string | null = null;
  const rows: T[] = [];
  for (;;) {
    if (signal?.aborted) throw new DOMException('Validation read cancelled', 'AbortError');
    const page = await fetchPage(after, limit);
    if (signal?.aborted) throw new DOMException('Validation read cancelled', 'AbortError');
    if (!page.length) return rows;
    for (const row of page) {
      if (!row.id || (after !== null && row.id <= after)) throw new Error('Invalid pagination order');
      rows.push(row);
      after = row.id;
    }
  }
}
