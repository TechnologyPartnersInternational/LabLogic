import {afterEach,beforeEach,describe,expect,it,vi} from 'vitest';
import {act,cleanup,renderHook} from '@testing-library/react';
import {QueryClient,QueryClientProvider} from '@tanstack/react-query';
import type {ReactNode} from 'react';
import {useCreateResultsBatch} from './useResults';

const state=vi.hoisted(()=>({getUser:vi.fn(),insert:vi.fn(),select:vi.fn(),from:vi.fn(),auth:{user:{id:'actor'},profile:{id:'actor',organization_id:'lab'},roles:[],loading:false}}));
vi.mock('@/integrations/supabase/client',()=>({supabase:{auth:{getUser:state.getUser},from:state.from}}));
vi.mock('@/hooks/useAuth',()=>({useAuth:()=>state.auth}));
const inputs=[{sample_id:'s1',parameter_config_id:'p1',status:'draft' as const},{sample_id:'s2',parameter_config_id:'p1',status:'draft' as const}];
const persisted=inputs.map((row,i)=>({...row,id:String(i),entered_by:'actor',organization_id:'lab'}));
let client:QueryClient;
beforeEach(()=>{
  vi.clearAllMocks();
  state.getUser.mockReset().mockResolvedValue({data:{user:{id:'actor'}},error:null});
  state.from.mockReturnValue({insert:state.insert});
  state.insert.mockReturnValue({select:state.select});
  state.select.mockReset().mockResolvedValue({data:persisted,error:null});
  client=new QueryClient({defaultOptions:{mutations:{retry:3},queries:{retry:false}}});
});
afterEach(()=>{cleanup();client.clear();});
const mount=()=>renderHook(()=>useCreateResultsBatch(),{wrapper:({children}:{children:ReactNode})=><QueryClientProvider client={client}>{children}</QueryClientProvider>});
describe('actor-bound sample assignments (#9/#24/#44)',()=>{
  it('confirms exact returned assignments and overrides caller identity',async()=>{
    const {result}=mount();
    await act(async()=>{expect(await result.current.mutateAsync(inputs.map(row=>({...row,organization_id:'foreign',entered_by:'foreign'})))).toEqual(persisted);});
    expect(state.insert).toHaveBeenCalledWith(inputs.map(row=>({...row,organization_id:'lab',entered_by:'actor'})));
    expect(state.getUser).toHaveBeenCalledTimes(2);
  });
  it.each([{data:null},{data:[]},{data:[persisted[0]]},{data:[persisted[0],persisted[0]]},{data:[persisted[0],{...persisted[1],organization_id:'other'}]},{data:[persisted[0],{...persisted[1],parameter_config_id:'unexpected'}]}])('refuses incomplete or mismatched acknowledgement',async({data})=>{
    state.select.mockResolvedValue({data,error:null});
    const {result}=mount();
    const invalidate=vi.spyOn(client,'invalidateQueries');
    await act(async()=>{await expect(result.current.mutateAsync(inputs)).rejects.toThrow(/could not be confirmed/);});
    expect(state.insert).toHaveBeenCalledTimes(1);
    expect(invalidate).toHaveBeenCalledWith({queryKey:['results']});
  });
  it('does not retry uncertain network errors',async()=>{
    state.select.mockRejectedValue(new Error('network interrupted'));
    const {result}=mount();
    await act(async()=>{await expect(result.current.mutateAsync(inputs)).rejects.toThrow();});
    expect(state.insert).toHaveBeenCalledTimes(1);
  });
  it('rejects stale identity before insert and duplicate requests',async()=>{
    const {result}=mount();
    state.getUser.mockResolvedValueOnce({data:{user:{id:'other'}},error:null});
    await act(async()=>{await expect(result.current.mutateAsync(inputs)).rejects.toThrow(/session changed/);});
    await act(async()=>{await expect(result.current.mutateAsync([inputs[0],inputs[0]])).rejects.toThrow(/distinct/);});
    expect(state.insert).not.toHaveBeenCalled();
  });
  it('refuses confirmation after identity changes during the request',async()=>{
    state.getUser.mockResolvedValueOnce({data:{user:{id:'actor'}},error:null}).mockResolvedValueOnce({data:{user:{id:'other'}},error:null});
    const {result}=mount();
    await act(async()=>{await expect(result.current.mutateAsync(inputs)).rejects.toThrow(/session changed/);});
    expect(state.insert).toHaveBeenCalledTimes(1);
  });
});
