import {afterEach,beforeEach,describe,expect,it,vi} from 'vitest';
import {act,cleanup,renderHook,waitFor} from '@testing-library/react';
import {QueryClient,QueryClientProvider} from '@tanstack/react-query';
import type {ReactNode} from 'react';
import {useProjectSamplesProgress,useSampleProgress} from './useSampleProgress';
import {useProjectSamples} from './useProjects';
import {useSamplesByProject} from './useSamples';

const state=vi.hoisted(()=>({
  auth:{user:{id:'analyst'},profile:{id:'analyst',organization_id:'lab'},roles:[{role:'analyst',department_id:'wet',lab_section:null}],loading:false},
  samples:[] as Record<string,unknown>[],
  results:[] as Record<string,unknown>[],
  failSamples:false,
  reads:vi.fn(),
}));
vi.mock('@/hooks/useAuth',()=>({useAuth:()=>state.auth}));
vi.mock('@/integrations/supabase/client',()=>({supabase:{from:(table:string)=>{
  const filters: Array<[string,unknown[]]>= [];
  const excluded: Array<[string,unknown]>= [];
  const rows=()=>{
    const source=table==='samples'?state.samples:table==='results'?state.results:[{id:'wet',organization_id:'lab',slug:'wet',name:'Wet Chemistry'}];
    return source.filter(row=>filters.every(([field,values])=>values.includes(row[field as keyof typeof row])) && excluded.every(([field,value])=>row[field as keyof typeof row]!==value));
  };
  const builder={
    select:()=>builder,
    eq:(field:string,value:unknown)=>{filters.push([field,[value]]);return builder;},
    neq:(field:string,value:unknown)=>{excluded.push([field,value]);return builder;},
    in:(field:string,values:unknown[])=>{filters.push([field,values]);return builder;},
    order:()=>builder,
    range:async(from:number,to:number)=>{state.reads(table,filters);const data=rows();return table==='samples'&&state.failSamples?{data:null,count:null,error:new Error('read failed')}:{data:data.slice(from,to+1),count:data.length,error:null};},
    single:async()=>{state.reads(table,filters);return {data:rows()[0],error:null};},
  };
  return builder;
}}}));
let client:QueryClient;
const wrapper=({children}:{children:ReactNode})=><QueryClientProvider client={client}>{children}</QueryClientProvider>;
beforeEach(()=>{
  client=new QueryClient({defaultOptions:{queries:{retry:false}}});
  state.samples=[{id:'s1',sample_id:'SYN-1',organization_id:'lab',project_id:'project',status:'in_progress'},
    {id:'s2',sample_id:'SYN-2',organization_id:'lab',project_id:'project',status:'released'},
    {id:'s3',sample_id:'SYN-3',organization_id:'lab',project_id:'project',status:'cancelled'}];
  state.results=[{id:'r1',sample_id:'s1',organization_id:'lab',status:'approved',entered_value:'1',parameter_config:{parameter:{department_id:'wet'}}}];
  state.failSamples=false;state.reads.mockClear();
});
afterEach(()=>{cleanup();client.clear();});
describe('database sample status in analytical read hooks (#36)',()=>{
  it('uses recorded status for completion even when only approved assigned results are visible',async()=>{
    const {result}=renderHook(()=>({project:useProjectSamplesProgress('project'),sample:useSampleProgress('s1')}),{wrapper});
    await waitFor(()=>expect(result.current.project.isSuccess&&result.current.sample.isSuccess).toBe(true));
    expect(result.current.project.data?.map(s=>[s.sampleId,s.isComplete,s.overallPercent])).toEqual([['s1',false,100],['s2',true,0]]);
    expect(result.current.sample.data).toMatchObject({sampleStatus:'in_progress',isComplete:false,overallPercent:100});
    state.samples[0].status='completed';
    await act(async()=>{
      const refreshed=await result.current.project.refetch();
      expect(refreshed.data?.[0]).toMatchObject({sampleStatus:'completed',isComplete:true});
    });
    await waitFor(()=>expect(result.current.project.data?.[0]).toMatchObject({sampleStatus:'completed',isComplete:true}));
  });
  it('shares project detail and review sample cache and refreshes recorded status on sample invalidation',async()=>{
    const {result}=renderHook(()=>({detail:useProjectSamples('project'),review:useSamplesByProject('project')}),{wrapper});
    await waitFor(()=>expect(result.current.detail.isSuccess&&result.current.review.isSuccess).toBe(true));
    expect(client.getQueryCache().getAll()).toHaveLength(1);
    expect(result.current.detail.data?.[0].status).toBe('in_progress');
    state.samples[0].status='completed';
    await act(async()=>{await client.invalidateQueries({queryKey:['samples']});});
    await waitFor(()=>{
      expect(result.current.detail.data?.[0].status).toBe('completed');
      expect(result.current.review.data?.[0].status).toBe('completed');
    });
  });
  it('fails rather than producing a zero-count summary when the authoritative sample read fails',async()=>{
    state.failSamples=true;
    const {result}=renderHook(()=>useProjectSamplesProgress('project'),{wrapper});
    await waitFor(()=>expect(result.current.isError).toBe(true));
    expect(result.current.data).toBeUndefined();
  });
});
