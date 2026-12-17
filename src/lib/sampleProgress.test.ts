import { describe, expect, it } from 'vitest';
import { isSampleFinished, visibleApprovalPercent } from './sampleProgress';

describe('authoritative sample completion versus visible results', () => {
  it.each(['received', 'in_progress', 'on_hold'])('does not complete %s even if every visible result is approved', status => {
    expect(visibleApprovalPercent(1, 1)).toBe(100);
    expect(isSampleFinished(status)).toBe(false);
  });
  it.each(['completed', 'released'])('preserves %s even without visible results', status => {
    expect(visibleApprovalPercent(0, 0)).toBe(0);
    expect(isSampleFinished(status)).toBe(true);
  });
  it('never rounds an incomplete visible set to 100%', () => {
    expect(visibleApprovalPercent(999, 1000)).toBe(99);
    expect(visibleApprovalPercent(1000, 1000)).toBe(100);
    expect(visibleApprovalPercent(1, 2)).toBe(50);
  });
});
