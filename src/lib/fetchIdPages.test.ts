import { describe, it, expect } from 'vitest';
import { fetchIdPages } from './fetchIdPages';
describe('validation dashboard keyset paging', () => {
  const rows = Array.from({length: 1203}, (_, i) => ({id: String(i).padStart(5,'0')}));
  it('reads beyond the default 1000 row cap even when a server returns short pages', async () => {
    let calls = 0;
    const actual = await fetchIdPages(async (after, limit) => {
      calls++;
      return rows.filter(r => after === null || r.id > after).slice(0, Math.min(limit, 200));
    });
    expect(actual).toEqual(rows);
    expect(calls).toBe(8);
  });
  it('returns an empty collection for an empty lab', async () => {
    expect(await fetchIdPages(async () => [])).toEqual([]);
  });
  it('rejects a repeated or unordered cursor instead of silently dropping rows', async () => {
    await expect(fetchIdPages(async () => [{id:'01'}])).rejects.toThrow('pagination order');
    await expect(fetchIdPages(async () => [{id:'02'},{id:'01'}])).rejects.toThrow('pagination order');
  });
  it('propagates a later page failure rather than treating partial results as complete', async () => {
    await expect(fetchIdPages(async after => {
      if (after) throw new Error('offline');
      return [{id:'01'}];
    })).rejects.toThrow('offline');
  });
  it('honors cancellation before querying', async () => {
    const controller = new AbortController();
    controller.abort();
    await expect(fetchIdPages(async () => {throw new Error('unexpected call');}, controller.signal)).rejects.toMatchObject({name:'AbortError'});
  });
});
