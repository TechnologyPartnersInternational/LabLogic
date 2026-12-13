import {afterEach,beforeEach,describe,expect,it,vi} from 'vitest';
import {act,cleanup,fireEvent,render,screen,waitFor} from '@testing-library/react';
import {QueryClient,QueryClientProvider} from '@tanstack/react-query';
import {ReleaseProjectDialog} from './ReleaseProjectDialog';
const state=vi.hoisted(()=>({rpc:vi.fn(),getUser:vi.fn(),from:vi.fn(),
 auth:{user:{id:'supervisor'},profile:{id:'supervisor',organization_id:'lab'},isAdmin:false,isLabSupervisor:true}}));
vi.mock('@/hooks/useAuth',()=>({useAuth:()=>state.auth}));
vi.mock('@/hooks/useReportData',()=>({useProjectReportData:()=>({data:{summary:{allApproved:true,totalSamples:1,approvedResults:1},client:{name:'Synthetic client'}},isLoading:false,isFetching:false,error:null})}));
vi.mock('@/integrations/supabase/client',()=>({supabase:{rpc:state.rpc,auth:{getUser:state.getUser},from:state.from}}));
vi.mock('sonner',()=>({toast:{success:vi.fn(),error:vi.fn()}}));
describe('bound release confirmation',()=>{
 beforeEach(()=>{
  state.auth={user:{id:'supervisor'},profile:{id:'supervisor',organization_id:'lab'},isAdmin:false,isLabSupervisor:true};
  state.rpc.mockReset();state.getUser.mockReset();state.from.mockReset();
  state.rpc.mockResolvedValue({error:null});
  state.getUser.mockResolvedValue({data:{user:{id:'supervisor'}},error:null});
  state.from.mockReturnValue({select:()=>({eq:()=>({single:async()=>({data:{organization_id:'lab'},error:null})})})});
 });
 afterEach(cleanup);
 function start(){
  const client=new QueryClient({defaultOptions:{mutations:{retry:false}}});
  const ui=()=> <QueryClientProvider client={client}><ReleaseProjectDialog projectId="project" projectCode="SYN" isReadyForRelease/></QueryClientProvider>;
  const view=render(ui());
  fireEvent.click(screen.getByRole('button',{name:'Release to Client'}));
  fireEvent.change(screen.getByLabelText('Release Notes (optional)'),{target:{value:'Synthetic confirmation'}});
  fireEvent.click(screen.getByRole('button',{name:'Confirm Release'}));
  return {view,ui};
 }
 it('passes the exact intended actor and lab to the authoritative release procedure',async()=>{
  start();
  await waitFor(()=>expect(state.rpc).toHaveBeenCalledWith('release_project_for_actor',{
   _expected_actor:'supervisor',_expected_lab:'lab',_project_id:'project',_release_notes:'Synthetic confirmation'}));
  await waitFor(()=>expect(screen.queryByRole('button',{name:'Confirm Release'})).not.toBeInTheDocument());
 });
 it('does not submit an abandoned confirmation even when the identity lookup eventually succeeds',async()=>{
  let resolve!: (value:{data:{user:{id:string}};error:null})=>void;
  state.getUser.mockReturnValueOnce(new Promise(r=>{resolve=r;}));
  const {view,ui}=start();
  await waitFor(()=>expect(state.getUser).toHaveBeenCalled());
  state.auth.isLabSupervisor=false;
  view.rerender(ui());
  await act(async()=>{resolve({data:{user:{id:'supervisor'}},error:null});});
  expect(state.rpc).not.toHaveBeenCalled();
 });
});
