import {afterEach,describe,expect,it,vi} from 'vitest';
import {cleanup,fireEvent,render,screen,waitFor,within} from '@testing-library/react';
import {QueryClient,QueryClientProvider} from '@tanstack/react-query';
import {WorkOrderDialog} from './WorkOrderDialog';

const state=vi.hoisted(()=>({actor:'analyst',department:'dept-a',rpc:vi.fn()}));
vi.mock('@/hooks/useAuth',()=>({useAuth:()=>({user:{id:state.actor},profile:{id:state.actor,organization_id:'lab'},
  roles:[{role:'wet_chemistry_analyst',department_id:state.department,lab_section:null}],loading:false})}));
vi.mock('@/integrations/supabase/client',()=>({supabase:{rpc:state.rpc}}));
const row={sample_id:'s',lab_id:'S-01',field_id:null,matrix:'water',collection_date:'2026-12-15',
  config_id:'c1',parameter_name:'Total hardness',abbreviation:'TH',method_code:'M-1',unit:'mg/L'};
const order={actor_id:'analyst',organization_id:'lab',project_id:'project',department_id:'dept-a',
  project_code:'P-01',project_title:'Synthetic pilot',department_name:'Wet chemistry',generated_at:'2026-12-15T00:00:00Z',
  assignments:[row,{...row,config_id:'c2',method_code:'M-2'}]};
function mount(){
  const client=new QueryClient({defaultOptions:{queries:{retry:false}}});
  const component=()=> <QueryClientProvider client={client}><WorkOrderDialog projectId="project" departmentId={state.department} labSection="wet_chemistry" labLabel="Wet chemistry"/></QueryClientProvider>;
  const view=render(component());return {...view,refresh:()=>view.rerender(component())};
}
afterEach(()=>{cleanup();state.rpc.mockReset();state.actor='analyst';state.department='dept-a';});
describe('department work order dialog',()=>{
  it('loads a verified department manifest on demand and renders both method-specific tests',async()=>{
    state.rpc.mockResolvedValue({data:order,error:null});mount();
    expect(state.rpc).not.toHaveBeenCalled();
    fireEvent.click(screen.getByRole('button',{name:'Work Order'}));
    const table=await screen.findByRole('table',{name:'Department work order assignments'});
    expect(within(table).getAllByRole('row')).toHaveLength(3);
    expect(within(table).getByText('M-1',{exact:false})).toBeInTheDocument();
    expect(within(table).getByText('M-2',{exact:false})).toBeInTheDocument();
    expect(screen.getByText('1 samples · 2 assigned tests')).toBeInTheDocument();
    expect(screen.getByRole('button',{name:'Print'})).toBeEnabled();
    expect(state.rpc).toHaveBeenCalledWith('department_work_order_for_actor',{_expected_actor:'analyst',_expected_lab:'lab',_project_id:'project',_department_id:'dept-a'});
  });
  it('discards the displayed order after a department change and refuses mismatched responses',async()=>{
    state.rpc.mockResolvedValue({data:order,error:null});const view=mount();
    fireEvent.click(screen.getByRole('button',{name:'Work Order'}));
    await screen.findByRole('table');
    state.department='dept-b';view.refresh();
    expect(screen.queryByRole('table')).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole('button',{name:'Work Order'}));
    await waitFor(()=>expect(screen.getByRole('alert')).toHaveTextContent('Work order unavailable'));
    expect(screen.getByRole('button',{name:'Print'})).toBeDisabled();
    expect(screen.queryByRole('table')).not.toBeInTheDocument();
  });
});
