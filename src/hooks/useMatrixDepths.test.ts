import { beforeEach, describe, expect, it, vi } from 'vitest';
import { useMatrixDepths } from './useMatrixDepths';
const fixture = vi.hoisted(() => ({
  scope:{enabled:true,orgId:'lab-a',userId:'admin-a',key:['admin-a','lab-a','admin']},
  auth:{isAdmin:true}, identity:vi.fn(), query:vi.fn(), mutation:vi.fn(), invalidate:vi.fn(),
  from:vi.fn(), chain:{select:vi.fn(),eq:vi.fn(),maybeSingle:vi.fn(),update:vi.fn(),insert:vi.fn(),single:vi.fn()},
  error:vi.fn(),success:vi.fn(),
}));
vi.mock('@/hooks/useCommercialScope',()=>({useCommercialScope:()=>fixture.scope,requireCommercialIdentity:fixture.identity}));
vi.mock('@/hooks/useAuth',()=>({useAuth:()=>fixture.auth}));
vi.mock('@/integrations/supabase/client',()=>({supabase:{from:fixture.from}}));
vi.mock('@tanstack/react-query',()=>({useQuery:fixture.query,useMutation:fixture.mutation,
  useQueryClient:()=>({invalidateQueries:fixture.invalidate})}));
vi.mock('sonner',()=>({toast:{error:fixture.error,success:fixture.success}}));
const config={surface_water:['Top']};
const base={id:'setting-a',updatedAt:'2026-12-19T00:00:00Z',config};
beforeEach(()=>{
 vi.resetAllMocks();
 fixture.auth.isAdmin=true;
 fixture.scope.enabled=true;
 fixture.scope.key=['admin-a','lab-a','admin'];
 fixture.identity.mockResolvedValue({orgId:'lab-a',userId:'admin-a'});
 fixture.from.mockReturnValue(fixture.chain);
 for(const k of ['select','eq','update','insert'] as const)fixture.chain[k].mockReturnValue(fixture.chain);
 fixture.query.mockReturnValue({data:base,isError:false,isFetching:false});
 fixture.mutation.mockImplementation(options=>({mutateAsync:options.mutationFn}));
 fixture.chain.single.mockResolvedValue({data:{id:'setting-a'},error:null});
});
describe('matrix depth configuration fail-closed save and read (#44)',()=>{
 it('rejects failed or corrupt stored settings rather than presenting an empty editable configuration',async()=>{
  useMatrixDepths();
  const read=fixture.query.mock.calls[0][0].queryFn;
  fixture.chain.maybeSingle.mockResolvedValueOnce({data:null,error:{message:'private backend detail'}});
  await expect(read()).rejects.toBeTruthy();
  fixture.chain.maybeSingle.mockResolvedValueOnce({data:{id:'setting-a',organization_id:'lab-a',updated_at:base.updatedAt,setting_value:'{"surface_water":42}'},error:null});
  await expect(read()).rejects.toThrow('invalid format');
  fixture.chain.maybeSingle.mockResolvedValueOnce({data:{id:'setting-a',organization_id:'lab-a',updated_at:base.updatedAt,setting_value:JSON.stringify(config)},error:null});
  await expect(read()).resolves.toEqual(base);
  expect(fixture.chain.eq).toHaveBeenCalledWith('organization_id','lab-a');
 });
 it('refuses a write if the actor is not an administrator, the current read failed, or the session changed',async()=>{
  fixture.auth.isAdmin=false;
  const hook1=useMatrixDepths();
  await expect(hook1.updateConfig.mutateAsync({config,expectedRevision:hook1.revision})).rejects.toThrow();
  fixture.auth.isAdmin=true;
  fixture.query.mockReturnValueOnce({data:base,isError:true,isFetching:false});
  const hook2=useMatrixDepths();
  await expect(hook2.updateConfig.mutateAsync({config,expectedRevision:hook2.revision})).rejects.toThrow();
  fixture.identity.mockRejectedValueOnce(new Error('session changed'));
  const hook3=useMatrixDepths();
  await expect(hook3.updateConfig.mutateAsync({config,expectedRevision:hook3.revision})).rejects.toThrow();
  expect(fixture.chain.update).not.toHaveBeenCalled();
  expect(fixture.chain.insert).not.toHaveBeenCalled();
 });
 it('refuses an earlier editor revision after refetch or actor change',async()=>{
  const before=useMatrixDepths().revision;
  fixture.query.mockReturnValueOnce({data:{...base,updatedAt:'2026-12-20T00:00:00Z'},isError:false,isFetching:false});
  await expect(useMatrixDepths().updateConfig.mutateAsync({config,expectedRevision:before})).rejects.toThrow('current depth configuration');
  fixture.scope.key=['admin-b','lab-b','admin'];
  await expect(useMatrixDepths().updateConfig.mutateAsync({config,expectedRevision:before})).rejects.toThrow('current depth configuration');
  expect(fixture.chain.update).not.toHaveBeenCalled();
 });
 it('binds updates to the exact tenant, row and observed version and refuses unconfirmed writes',async()=>{
  fixture.chain.single.mockResolvedValueOnce({data:null,error:null});
  const hook4=useMatrixDepths();
  await expect(hook4.updateConfig.mutateAsync({config,expectedRevision:hook4.revision})).rejects.toThrow('not confirmed');
  expect(fixture.chain.eq).toHaveBeenCalledWith('organization_id','lab-a');
  expect(fixture.chain.eq).toHaveBeenCalledWith('setting_key','matrix_depths');
  expect(fixture.chain.eq).toHaveBeenCalledWith('id','setting-a');
  expect(fixture.chain.eq).toHaveBeenCalledWith('updated_at',base.updatedAt);
  expect(fixture.chain.insert).not.toHaveBeenCalled();
  const hook5=useMatrixDepths();
  await expect(hook5.updateConfig.mutateAsync({config,expectedRevision:hook5.revision})).resolves.toBeUndefined();
 });
 it('inserts only after a verified absent row and never displays private provider errors or false success',async()=>{
  fixture.query.mockReturnValue({data:{id:null,updatedAt:null,config:{}},isError:false,isFetching:false});
  fixture.chain.single.mockResolvedValueOnce({data:null,error:{message:'private backend detail'}});
  const hook6=useMatrixDepths();
  await expect(hook6.updateConfig.mutateAsync({config,expectedRevision:hook6.revision})).rejects.toThrow('not confirmed');
  expect(fixture.chain.insert).toHaveBeenCalledWith(expect.objectContaining({organization_id:'lab-a',setting_key:'matrix_depths'}));
  fixture.mutation.mock.calls[0][0].onError(new Error('private backend detail'));
  expect(fixture.error).toHaveBeenCalledWith('Matrix depth save could not be confirmed. Refresh the configuration and compare the saved options before retrying.');
  expect(fixture.success).not.toHaveBeenCalled();
 });
});
