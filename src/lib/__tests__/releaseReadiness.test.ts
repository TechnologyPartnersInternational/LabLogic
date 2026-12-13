import { describe, expect, it } from 'vitest';
import { summarizeReleaseReadiness as summarize } from '../releaseReadiness';

const sample = (id: string, status = 'completed') => ({ id, status });
const result = (sample_id: string, status = 'approved', entered_value = '0') => ({ sample_id, status, entered_value });

describe('release readiness (#38, #36, #54)', () => {
  it('rejects empty projects, missing results, draft results and blank values', () => {
    expect(summarize([], []).isReadyForRelease).toBe(false);
    expect(summarize([sample('a')], []).isReadyForRelease).toBe(false);
    expect(summarize([sample('a')], [result('a', 'draft')]).isReadyForRelease).toBe(false);
    expect(summarize([sample('a')], [result('a', 'approved', ' ')]).isReadyForRelease).toBe(false);
  });
  it('uses actual approved results and retains partially released active projects', () => {
    expect(summarize([sample('a', 'received')], [result('a')]).isReadyForRelease).toBe(true);
    expect(summarize([sample('a'), sample('b')], [result('a')]).completedSamples).toBe(1);
    expect(summarize([sample('a', 'released')], [result('a')]).isFullyReleased).toBe(false);
  });
  it('rejects a draft beyond the first 1000 rows', () => {
    expect(summarize([sample('a')], [...Array.from({length: 1000}, () => result('a')), result('a', 'draft')]).isReadyForRelease).toBe(false);
  });
  it('rejects duplicate samples and unexpected results', () => {
    expect(() => summarize([sample('a'), sample('a')], [])).toThrow();
    expect(() => summarize([sample('a')], [result('b')])).toThrow();
  });
});
