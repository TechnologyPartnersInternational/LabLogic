import {describe,it,expect} from 'vitest';
import {mergePackageSelection} from './testPackages';
const configs=[{id:'w1',matrix:'water1'},{id:'w2',matrix:'water1'},{id:'s1',matrix:'soil'}];
describe('package registration selections',()=>{
  it('adds only resolved tests and preserves existing selections without duplication',()=>{
    expect(mergePackageSelection(['s1','w1'],['w1','w2'],'water1',configs)).toEqual(['s1','w1','w2']);
  });
  it('refuses incomplete, wrong-matrix, duplicate or empty package resolutions',()=>{
    for(const ids of [['w1','missing'],['w1','s1'],['w1','w1'],[]])expect(mergePackageSelection([],ids,'water1',configs)).toBeNull();
  });
  it('refuses over-limit batches without changing existing selections',()=>{
    const before=Array.from({length:500},(_,i)=>'existing'+i);
    expect(mergePackageSelection(before,['w1'],'water1',configs)).toBeNull();
    expect(before).toHaveLength(500);
  });
});
