import {afterEach,beforeEach,describe,expect,it,vi} from 'vitest';
import {act,cleanup,renderHook} from '@testing-library/react';
import {QueryClient,QueryClientProvider} from '@tanstack/react-query';
import type {ReactNode} from 'react';
import {useRegisterSamples} from './useSamples';

const state=vi.hoisted(()=>({getUser:vi.fn(),rpc:vi.fn(),auth:{user:{id:'actor'},profile:{id:'actor',organization_id:'lab'},roles:[],loading:false}}));
vi.mock('@/integrations/supabase/client',()=>({supabase:{auth:{getUser:state.getUser},rpc:state.rpc}}));
vi.mock('@/hooks/useAuth',()=>({useAuth:()=>state.auth}));
const sample={project_id:'project',sample_id:'CI-001',field_id:'FIELD',matrix:'surface_water',collection_date:'2026-12-20'};
const input={samples:[sample],configIds:['p1']};
let client:QueryClient;
beforeEach(()=>{
  vi.clearAllMocks();
  state.getUser.mockReset().mockResolvedValue({data:{user:{id:'actor'}},error:null});
  state.rpc.mockReset().mockResolvedValue({data:1,error:null});
  client=new QueryClient({defaultOptions:{mutations:{retry:3}}});
});
afterEach(()=>{cleanup();client.clear();});
const mount=()=>renderHook(()=>useRegisterSamples(),{wrapper:({children}:{children:ReactNode})=><QueryClientProvider client={client}>{children}</QueryClientProvider>});
describe('sample registration acknowledgement (#9/#24/#44)',()=>{
  it('confirms the exact actor, laboratory, project, sample batch and count',async()=>{
    const {result}=mount();
    await act(async()=>{expect(await result.current.mutateAsync(input)).toBe(1);});
    expect(state.rpc).toHaveBeenCalledWith('register_samples_with_tests',{_expected_actor:'actor',_expected_lab:'lab',_project_id:'project',_samples:[sample],_config_ids:['p1']});
    expect(state.getUser).toHaveBeenCalledTimes(2);
  });
  it('does not retry an uncertain transport failure and invalidates reads',async()=>{
    state.rpc.mockRejectedValue(new Error('lost acknowledgement'));
    const invalidate=vi.spyOn(client,'invalidateQueries');
    const {result}=mount();
    await act(async()=>{await expect(result.current.mutateAsync(input)).rejects.toThrow();});
    expect(state.rpc).toHaveBeenCalledTimes(1);
    expect(invalidate).toHaveBeenCalledWith({queryKey:['samples']});
  });
  it.each([null,0,2])('refuses unexpected count %s without automatic retry',async data=>{
    state.rpc.mockResolvedValue({data,error:null});
    const {result}=mount();
    await act(async()=>{await expect(result.current.mutateAsync(input)).rejects.toThrow(/Unexpected sample registration response/);});
    expect(state.rpc).toHaveBeenCalledTimes(1);
  });
  it('refuses mixed project, duplicate IDs, duplicate configuration or stale identity before write',async()=>{
    const {result}=mount();
    for(const bad of [{samples:[sample,{...sample,project_id:'other',sample_id:'CI-002'}],configIds:['p1']},{samples:[sample,sample],configIds:['p1']},{samples:[sample],configIds:['p1','p1']}]) {
      await act(async()=>{await expect(result.current.mutateAsync(bad)).rejects.toThrow(/single project/);});
    }
    state.getUser.mockResolvedValueOnce({data:{user:{id:'other'}},error:null});
    await act(async()=>{await expect(result.current.mutateAsync(input)).rejects.toThrow(/session changed/);});
    expect(state.rpc).not.toHaveBeenCalled();
  });
  it('does not report confirmation if identity changes during registration',async()=>{
    state.getUser.mockResolvedValueOnce({data:{user:{id:'actor'}},error:null}).mockResolvedValueOnce({data:{user:{id:'other'}},error:null});
    const {result}=mount();
    await act(async()=>{await expect(result.current.mutateAsync(input)).rejects.toThrow(/session changed/);});
    expect(state.rpc).toHaveBeenCalledTimes(1);
  });
});
