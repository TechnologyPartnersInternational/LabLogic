/** Count stable sample records, not human labels which may recur at distinct depths.
 * Repeated analytical rows must carry identical sample-level evidence. */
export function countCertificateSampleRecords(results: readonly unknown[]): number {
  const records = new Map<string, string>();
  for (const item of results) {
    if (!item || typeof item !== 'object' || Array.isArray(item)) throw new Error('Invalid certificate sample evidence');
    const r = item as Record<string, unknown>;
    const id = r.sample_record_id;
    if (typeof id !== 'string' || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id))
      throw new Error('Missing stable certificate sample identity');
    const evidence = JSON.stringify([r.sample_id, r.field_id, r.matrix, r.depth, r.location,
      r.collection_date, r.collection_time, r.sampling_type, r.container_types, r.container_count,
      r.sample_condition, r.preservation_type]);
    const key = id.toLowerCase();
    if (records.has(key) && records.get(key) !== evidence) throw new Error('Conflicting certificate sample evidence');
    records.set(key, evidence);
  }
  return records.size;
}
