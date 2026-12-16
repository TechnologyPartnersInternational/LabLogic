import {afterEach,beforeEach,describe,expect,it,vi} from 'vitest';
import {act,cleanup,renderHook} from '@testing-library/react';
import {QueryClient,QueryClientProvider} from '@tanstack/react-query';
import type {ReactNode} from 'react';
import {useSaveDraftResults} from './useResults';
import {UNCONFIRMED_DRAFT_SAVE} from '@/lib/draftSaveError';

const state=vi.hoisted(()=>({rpc:vi.fn(),auth:{user:{id:'analyst'},profile:{id:'analyst',organization_id:'lab'}}}));
vi.mock('@/integrations/supabase/client',()=>({supabase:{rpc:state.rpc}}));
vi.mock('@/hooks/useAuth',()=>({useAuth:()=>state.auth}));
const updates=[{id:'a',expectedUpdatedAt:'v1',entered_value:'25.00',canonical_value:25,entered_unit:'mg/L',canonical_unit:'mg/L',qualifier:null,is_below_mdl:false},
  {id:'b',expectedUpdatedAt:'v2',analyst_notes:'Review comment'}];
let client:QueryClient;
beforeEach(()=>{
  state.rpc.mockReset();
  state.auth={user:{id:'analyst'},profile:{id:'analyst',organization_id:'lab'}};
  client=new QueryClient({defaultOptions:{mutations:{retry:3},queries:{retry:false}}});
});
afterEach(()=>{cleanup();client.clear();});
const mount=()=>renderHook(()=>useSaveDraftResults('project'),{wrapper:({children}:{children:ReactNode})=><QueryClientProvider client={client}>{children}</QueryClientProvider>});
describe('actual atomic draft mutation (#27/#28)',()=>{
  it('sends one actor-bound transaction containing every exact revision and patch',async()=>{
    state.rpc.mockResolvedValue({data:2,error:null});
    const {result}=mount();
    await act(async()=>{expect(await result.current.mutateAsync(updates)).toBe(2);});
    expect(state.rpc).toHaveBeenCalledTimes(1);
    expect(state.rpc).toHaveBeenCalledWith('save_draft_results_for_actor',{
      _expected_actor:'analyst',_expected_lab:'lab',_project_id:'project',
      _updates:updates.map(({id,expectedUpdatedAt,...patch})=>({id,expectedUpdatedAt,patch})),
    });
  });
  it.each([{data:null,error:{code:'PT409',message:'private'}},{data:null,error:{code:'42501',message:'private'}}])('reports confirmed rejection and never automatically retries',async(response)=>{
    state.rpc.mockResolvedValue(response);const {result}=mount();
    await act(async()=>{await expect(result.current.mutateAsync(updates)).rejects.toThrow(/No batch changes were committed/);});
    expect(state.rpc).toHaveBeenCalledTimes(1);
  });
  it.each([null,1,0])('does not accept an incomplete acknowledgement (%s)',async(data)=>{
    state.rpc.mockResolvedValue({data,error:null});const {result}=mount();
    await act(async()=>{await expect(result.current.mutateAsync(updates)).rejects.toThrow(UNCONFIRMED_DRAFT_SAVE);});
    expect(state.rpc).toHaveBeenCalledTimes(1);
  });
  it('treats a lost connection as unknown, with no automatic retry',async()=>{
    state.rpc.mockRejectedValue(new Error('network or private server message'));const {result}=mount();
    await act(async()=>{await expect(result.current.mutateAsync(updates)).rejects.toThrow(UNCONFIRMED_DRAFT_SAVE);});
    expect(state.rpc).toHaveBeenCalledTimes(1);
  });
  it('refuses mismatched identity before calling the server',async()=>{
    state.auth.profile.id='other';const {result}=mount();
    await act(async()=>{await expect(result.current.mutateAsync(updates)).rejects.toThrow(/Nothing was submitted/);});
    expect(state.rpc).not.toHaveBeenCalled();
  });
});
