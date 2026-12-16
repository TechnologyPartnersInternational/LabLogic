import { describe, expect, it } from 'vitest';
import { partitionReleaseProjects } from './releaseRegister';
describe('shared release register (#36/#38)', () => {
  const mixed = {id:'mixed',totalSamples:24,completedSamples:12,isReadyForRelease:false,isFullyReleased:false};
  const ready = {...mixed,id:'ready',completedSamples:24,isReadyForRelease:true};
  const released = {...ready,id:'released',isFullyReleased:true};
  it('never treats a partially complete project as ready or counts completed samples as projects', () => {
    expect(partitionReleaseProjects([mixed])?.ready).toEqual([]);
    expect(partitionReleaseProjects([{...mixed,completedSamples:24}])?.ready).toEqual([]);
    expect(partitionReleaseProjects([mixed,ready,released])).toEqual({all:[mixed,ready],ready:[ready],pending:[mixed]});
  });
  it('distinguishes unavailable evidence from an empty register and has no fixed row limit', () => {
    expect(partitionReleaseProjects(undefined)).toBeUndefined();
    expect(partitionReleaseProjects([])).toEqual({all:[],ready:[],pending:[]});
    expect(partitionReleaseProjects(Array.from({length:1200},(_,i)=>({...ready,id:String(i)})))?.ready).toHaveLength(1200);
  });
});
