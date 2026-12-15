import {afterEach,describe,expect,it,vi} from 'vitest';
import {cleanup,fireEvent,render,screen,waitFor} from '@testing-library/react';
import {QueryClient,QueryClientProvider} from '@tanstack/react-query';
import {StartAnalysisButton} from './StartAnalysisButton';
const state=vi.hoisted(()=>({actor:'supervisor',department:'dept-a',role:'lab_supervisor',rpc:vi.fn()}));
vi.mock('@/hooks/useAuth',()=>({useAuth:()=>({user:{id:state.actor},profile:{id:state.actor,organization_id:'lab'},roles:[{role:state.role,department_id:'dept-a',lab_section:null}],loading:false})}));
vi.mock('@/integrations/supabase/client',()=>({supabase:{rpc:state.rpc}}));
const identity={actor_id:'supervisor',organization_id:'lab',project_id:'project',department_id:'dept-a'};
const ready={sample_id:'s1',lab_id:'S-1',state:'ready',started_at:null};
const underway={sample_id:'s2',lab_id:'S-2',state:'underway_unrecorded',started_at:null};
const initial={...identity,samples:[ready,underway]};
const recorded={...identity,samples:[{...ready,state:'recorded',started_at:'2026-12-15T00:00:00Z'},underway]};
function mount(){
  const client=new QueryClient({defaultOptions:{queries:{retry:false},mutations:{retry:false}}});
  const component=()=> <QueryClientProvider client={client}><StartAnalysisButton projectId="project" departmentId={state.department} labSection="wet_chemistry" labLabel="Wet chemistry"/></QueryClientProvider>;
  const view=render(component());return {...view,client,refresh:()=>view.rerender(component())};
}
afterEach(()=>{cleanup();state.rpc.mockReset();state.actor='supervisor';state.department='dept-a';state.role='lab_supervisor';});
describe('department commencement dialog',()=>{
  it('starts only the server-confirmed ready assignment and displays its date',async()=>{
    let started=false;
    state.rpc.mockImplementation(async(name:string)=>{if(name==='start_department_analysis_for_actor')started=true;return {data:started?recorded:initial,error:null};});
    const view=mount();
    const keys=[['dashboard-exact-counts','fixture'],['project-samples','project'],['sample','s1']];
    for(const key of keys)view.client.setQueryData(key,1);
    fireEvent.click(screen.getByRole('button',{name:'Start Analysis'}));
    await screen.findByText('Work underway — start not recorded');
    fireEvent.click(screen.getByRole('button',{name:'Start 1 Sample(s)'}));
    await screen.findByText('15 Dec 2026, 01:00:00 WAT');
    expect(state.rpc).toHaveBeenCalledWith('start_department_analysis_for_actor',{_expected_actor:'supervisor',_expected_lab:'lab',_project_id:'project',_department_id:'dept-a',_expected_sample_ids:['s1']});
    expect(screen.getByRole('button',{name:'Start 0 Sample(s)'})).toBeDisabled();
    await waitFor(()=>{for(const key of keys)expect(view.client.getQueryState(key)?.isInvalidated).toBe(true);});
  });
  it('does not offer commencement for a different department or analyst-only account',()=>{
    state.department='dept-b';const view=mount();expect(screen.queryByRole('button',{name:'Start Analysis'})).not.toBeInTheDocument();
    state.department='dept-a';state.role='wet_chemistry_analyst';view.refresh();expect(screen.queryByRole('button',{name:'Start Analysis'})).not.toBeInTheDocument();
    expect(state.rpc).not.toHaveBeenCalled();
  });
  it('refuses mismatched responses and stale selections',async()=>{
    state.rpc.mockResolvedValueOnce({data:{...initial,department_id:'wrong'},error:null});
    mount();fireEvent.click(screen.getByRole('button',{name:'Start Analysis'}));
    await screen.findByRole('alert');
    expect(screen.getByRole('button',{name:'Start 0 Sample(s)'})).toBeDisabled();
    state.rpc.mockResolvedValueOnce({data:initial,error:null});
    fireEvent.click(screen.getByRole('button',{name:'Refresh'}));await screen.findByText('S-1');
    state.rpc.mockResolvedValueOnce({data:null,error:{code:'40001'}}).mockResolvedValue({data:recorded,error:null});
    fireEvent.click(screen.getByRole('button',{name:'Start 1 Sample(s)'}));
    await screen.findByText('15 Dec 2026, 01:00:00 WAT');
    expect(screen.getByRole('button',{name:'Start 0 Sample(s)'})).toBeDisabled();
  });
});
