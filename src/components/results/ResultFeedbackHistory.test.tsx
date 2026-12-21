import {afterEach,describe,expect,it,vi} from 'vitest';
import {cleanup,fireEvent,render,screen,waitFor} from '@testing-library/react';
import {QueryClient,QueryClientProvider} from '@tanstack/react-query';
import {ResultFeedbackHistory} from './ResultFeedbackHistory';

const state=vi.hoisted(()=>({actor:'analyst',role:'wet_chemistry_analyst',rpc:vi.fn()}));
vi.mock('@/hooks/useAuth',()=>({useAuth:()=>({user:{id:state.actor},profile:{id:state.actor,organization_id:'lab'},roles:[{role:state.role,department_id:'dept',lab_section:null}],loading:false})}));
vi.mock('@/integrations/supabase/client',()=>({supabase:{rpc:state.rpc}}));
const revision='2026-12-15T02:00:00Z';
const event={id:'f0000000-0000-4000-8000-000000000001',organization_id:'lab',result_id:'result',result_updated_at:revision,created_at:'2026-12-14T01:00:00Z',event_kind:'rejected',actor_id:'supervisor',actor_name:'Synthetic Supervisor',actor_source:'authenticated',from_status:'pending_review',to_status:'draft',reason:'Retained reason',analyst_note:null};
function mount(){
  const client=new QueryClient({defaultOptions:{queries:{retry:false,staleTime:Infinity}}});
  const component=()=> <QueryClientProvider client={client}><ResultFeedbackHistory projectId="project" resultId="result" revision={revision}/></QueryClientProvider>;
  const view=render(component());return {...view,refresh:()=>view.rerender(component())};
}
afterEach(()=>{cleanup();state.rpc.mockReset();state.actor='analyst';state.role='wet_chemistry_analyst';});
describe('result-scoped feedback history',()=>{
 it('loads only on request and passes exact actor, laboratory, project, result and revision',async()=>{
  state.rpc.mockResolvedValue({data:[event],error:null});mount();
  expect(state.rpc).not.toHaveBeenCalled();
  fireEvent.click(screen.getByRole('button',{name:'Load feedback history'}));
  expect(await screen.findByText('Retained reason')).toBeInTheDocument();
  expect(screen.getByText('14 Dec 2026, 02:00:00 WAT')).toHaveAttribute('datetime',event.created_at);
  expect(state.rpc).toHaveBeenCalledWith('result_feedback_history_for_actor',{_expected_actor:'analyst',_expected_lab:'lab',_project_id:'project',_result_id:'result',_expected_updated_at:revision});
 });
 it('distinguishes QA review deficiencies from analytical returns without changing the recorded event',async()=>{
  state.actor='supervisor';state.role='lab_supervisor';
  const technical={...event,id:'f0000000-0000-4000-8000-000000000002',created_at:'2026-12-14T02:00:00Z',
    actor_id:'qa',actor_name:'Synthetic QA',from_status:'reviewed',to_status:'pending_review',reason:'Verify method record'};
  state.rpc.mockResolvedValue({data:[technical,event],error:null});mount();
  fireEvent.click(screen.getByRole('button',{name:'Load feedback history'}));
  expect(await screen.findByText('Verify method record')).toBeInTheDocument();
  expect(screen.getByText(/Returned for supervisory review/)).toBeInTheDocument();
  expect(screen.getByText(/Returned by reviewer/)).toBeInTheDocument();
  expect(screen.getByText('Retained reason')).toBeInTheDocument();
 });
 it('discards history cache when assignments change and never displays a rejected access response',async()=>{
  state.rpc.mockResolvedValueOnce({data:[event],error:null}).mockResolvedValueOnce({data:null,error:{code:'42501'}});
  const view=mount();
  fireEvent.click(screen.getByRole('button',{name:'Load feedback history'}));
  expect(await screen.findByText('Retained reason')).toBeInTheDocument();
  expect(screen.getByText('14 Dec 2026, 02:00:00 WAT')).toHaveAttribute('datetime',event.created_at);
  state.role='microbiology_analyst';view.refresh();
  expect(screen.queryByText('Retained reason')).not.toBeInTheDocument();
  fireEvent.click(screen.getByRole('button',{name:'Load feedback history'}));
  await waitFor(()=>expect(screen.getByRole('alert')).toHaveTextContent('Feedback history could not be verified'));
  expect(screen.queryByText('Retained reason')).not.toBeInTheDocument();
  expect(state.rpc).toHaveBeenCalledTimes(2);
 });
});
