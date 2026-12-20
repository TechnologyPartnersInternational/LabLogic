import {afterEach,describe,expect,it,vi} from 'vitest';
import {act,cleanup,renderHook,waitFor} from '@testing-library/react';
import {QueryClient,QueryClientProvider} from '@tanstack/react-query';
import type {ReactNode} from 'react';
import {toast} from 'sonner';
import {useUpdateCalculationRuleConfig} from './useCalculationRuleConfigs';
import {useUpdateValidationRuleConfig} from './useValidationRuleConfigs';
const rpc=vi.hoisted(()=>vi.fn());
vi.mock('@/integrations/supabase/client',()=>({supabase:{rpc}}));
vi.mock('@/hooks/useAuth',()=>({useAuth:()=>({user:{id:'admin'},profile:{id:'admin',organization_id:'lab'},roles:[{role:'admin',department_id:null,lab_section:null}],loading:false})}));
vi.mock('sonner',()=>({toast:{error:vi.fn(),success:vi.fn()}}));
const base={id:'rule',organization_id:'lab',rule_id:'synthetic',rule_name:'Synthetic',category:'synthetic',enabled:true,created_at:'2026-12-19',updated_at:'2026-12-19'};
function wrapper({children}:{children:ReactNode}){
 const client=new QueryClient({defaultOptions:{mutations:{retry:false},queries:{retry:false}}});
 return <QueryClientProvider client={client}>{children}</QueryClientProvider>;
}
afterEach(()=>{cleanup();vi.clearAllMocks();rpc.mockReset();});
describe('rule mutation external error boundaries (#44)',()=>{
 it('does not disclose an unknown rejected calculation transport error',async()=>{
  rpc.mockRejectedValueOnce(new Error('synthetic private backend calculation payload'));
  const {result}=renderHook(()=>useUpdateCalculationRuleConfig(),{wrapper});
  await act(async()=>{await expect(result.current.mutateAsync({config:{...base,overrides:{}},enabled:false})).rejects.toThrow();});
  await waitFor(()=>expect(toast.error).toHaveBeenCalledWith('Calculation settings were not saved. Refresh and verify the current rule before retrying.'));
  expect(toast.error).toHaveBeenCalledTimes(1);
  expect(toast.success).not.toHaveBeenCalled();
 });
 it('does not disclose an unknown rejected validation transport error',async()=>{
  rpc.mockRejectedValueOnce(new Error('synthetic private backend validation payload'));
  const {result}=renderHook(()=>useUpdateValidationRuleConfig(),{wrapper});
  await act(async()=>{await expect(result.current.mutateAsync({config:{...base,description:null,thresholds:{}},enabled:false})).rejects.toThrow();});
  await waitFor(()=>expect(toast.error).toHaveBeenCalledWith('Validation settings were not saved. Refresh and verify the current rule before retrying.'));
  expect(toast.error).toHaveBeenCalledTimes(1);
  expect(toast.success).not.toHaveBeenCalled();
 });
});
