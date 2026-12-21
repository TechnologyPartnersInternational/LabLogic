import { describe, expect, it } from 'vitest';
import { readReleaseEvidence as read } from './releaseEvidence';

const split = {total_samples:24,completed_samples:12,released_samples:0,total_results:24,approved_results:12,
  all_approved:false,is_ready_for_release:false};
const ready = {...split,completed_samples:24,approved_results:24,all_approved:true,is_ready_for_release:true};

describe('authoritative release readiness (#36/#38)',()=>{
  it('keeps a 12/24 mixed-matrix project pending and uses independent approval evidence',()=>{
    expect(read(split)).toMatchObject({totalSamples:24,completedSamples:12,pendingResults:12,isReadyForRelease:false});
    expect(read({...split,approved_results:24}).isReadyForRelease).toBe(false);
    expect(read(ready)).toMatchObject({completedSamples:24,pendingResults:0,isReadyForRelease:true});
    expect(read({...ready,completed_samples:23,approved_results:23,all_approved:false,is_ready_for_release:false}).isReadyForRelease).toBe(false);
    expect(read({...ready,released_samples:24,is_ready_for_release:false})).toMatchObject({allApproved:true,isReadyForRelease:false});
  });
  it('preserves an independent chronological release block without changing analytical counts',()=>{
    expect(read({...ready,chronology_valid:false,is_ready_for_release:false})).toMatchObject({allApproved:true,chronologyValid:false,isReadyForRelease:false});
    expect(read({...ready,chronology_valid:true})).toMatchObject({chronologyValid:true,isReadyForRelease:true});
    expect(read(ready).chronologyValid).toBeNull();
    expect(()=>read({...ready,chronology_valid:false})).toThrow();
    expect(()=>read({...ready,chronology_valid:'true'})).toThrow();
  });
  it('rejects incomplete or contradictory server evidence',()=>{
    for(const value of [null,[],{}, {...split,total_samples:NaN},{...split,total_samples:-1},{...split,total_samples:24.5},
      {...split,total_samples:'24'},{...split,total_samples:1},{...split,released_samples:25},{...split,approved_results:25},
      {...split,all_approved:true},{...split,is_ready_for_release:true},{...ready,total_results:12,approved_results:12},
      {...ready,all_approved:'true'},{...ready,completed_samples:23}]) expect(()=>read(value)).toThrow();
  });
});
