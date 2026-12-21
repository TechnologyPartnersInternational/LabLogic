import {describe, expect, it} from 'vitest';
import {assertWorkingCopyGrant, prepareWorkingCopy, workingCopyRoleKey} from './workingCopyDelivery';

const supervisor = {role:'lab_supervisor',department_id:'wet',lab_section:'wet_chemistry'};
const qa = {role:'qa_officer',department_id:null,lab_section:null};
const analyst = {role:'wet_chemistry_analyst',department_id:'wet',lab_section:'wet_chemistry'};
const evidence = {results:[{id:'synthetic',value:40}],branding:{name:'Synthetic lab'}};
describe('working copy delivery #39 #40',()=>{
  it('requires the same complete grant set including departmental and legacy assignments',()=>{
    const grant = workingCopyRoleKey([supervisor,qa]);
    expect(()=>assertWorkingCopyGrant(grant,[qa,supervisor])).not.toThrow();
    for(const roles of [[],[qa],[supervisor],[qa,{...supervisor,department_id:'other'}],
      [qa,{...supervisor,lab_section:'instrumentation'}],[qa,supervisor,analyst]])
      expect(()=>assertWorkingCopyGrant(grant,roles)).toThrow();
    expect(()=>assertWorkingCopyGrant(workingCopyRoleKey([analyst]),[analyst])).toThrow();
  });
  it('authorizes before reads and again after serializing and comparing complete evidence',async()=>{
    const calls:string[]=[];
    const blob=await prepareWorkingCopy({active:()=>true,authorize:async()=>{calls.push('auth')},
      read:async()=>{calls.push('read');return structuredClone(evidence)},
      build:async()=>{calls.push('build');return new Blob(['synthetic'])}});
    expect(blob.size).toBe(9);
    expect(calls).toEqual(['auth','read','build','read','auth']);
  });
  it('never returns bytes from an abandoned operation at any asynchronous boundary',async()=>{
    for(const boundary of ['auth1','read1','build','read2','auth2']){
      let active=true,a=0,r=0;
      const stop=(stage:string)=>{if(stage===boundary)active=false};
      await expect(prepareWorkingCopy({active:()=>active,authorize:async()=>stop('auth'+(++a)),
        read:async()=>{stop('read'+(++r));return evidence},
        build:async()=>{stop('build');return new Blob(['synthetic'])}})).rejects.toThrow('session ended');
    }
  });
  it('rejects changed approved results, branding or result coverage after building',async()=>{
    for(const changed of [{...evidence,results:[{id:'synthetic',value:50}]},
      {...evidence,branding:{name:'Changed'}},{...evidence,results:[]}]){
      let n=0;
      await expect(prepareWorkingCopy({active:()=>true,authorize:async()=>{},
        read:async()=>++n===1?evidence:changed,build:async()=>new Blob(['synthetic'])})).rejects.toThrow('data changed');
    }
  });
  it('does not deliver on final authorization failure',async()=>{
    let n=0;
    await expect(prepareWorkingCopy({active:()=>true,authorize:async()=>{if(++n===2)throw new Error('revoked')},
      read:async()=>evidence,build:async()=>new Blob(['synthetic'])})).rejects.toThrow('revoked');
  });
});
