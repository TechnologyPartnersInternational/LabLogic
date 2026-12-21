import { afterEach, describe, expect, it } from 'vitest';
import { cleanup, render, screen } from '@testing-library/react';
import { ProjectProgressSummary } from './SampleProgressIndicator';
import type { SampleProgress } from '@/hooks/useSampleProgress';
import { isSampleFinished, visibleApprovalPercent } from '@/lib/sampleProgress';

afterEach(cleanup);
function sample(status: string, approved: number, total: number): SampleProgress {
  return {sampleId:status,sampleLabId:status,sampleStatus:status,totalResults:total,
    enteredResults:approved,reviewedResults:approved,approvedResults:approved,
    overallPercent:visibleApprovalPercent(approved,total),labProgress:[],isComplete:isSampleFinished(status)};
}
describe('project approval summary', () => {
  it('does not count a partially visible sample as complete', () => {
    render(<ProjectProgressSummary samplesProgress={[sample('in_progress',1,1)]}/>);
    expect(screen.getByText('0/1 visible samples completed / released')).toBeTruthy();
    expect(screen.getByText('100% of visible results approved')).toBeTruthy();
  });
  it('counts released and completed samples despite missing visible results', () => {
    render(<ProjectProgressSummary samplesProgress={[sample('released',0,0),sample('completed',0,0)]}/>);
    expect(screen.getByText('2/2 visible samples completed / released')).toBeTruthy();
    expect(screen.getByText('No visible results')).toBeTruthy();
  });
});
