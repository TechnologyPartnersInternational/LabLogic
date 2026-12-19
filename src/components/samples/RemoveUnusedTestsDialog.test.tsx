import { afterEach,describe,expect,it,vi } from 'vitest';
import { cleanup,fireEvent,render,screen,waitFor } from '@testing-library/react';
import { QueryClient,QueryClientProvider } from '@tanstack/react-query';
import { RemoveUnusedTestsDialog } from './RemoveUnusedTestsDialog';

const state=vi.hoisted(()=>({actor:'admin',lab:'lab',role:'admin',rows:[] as Record<string,unknown>[],rpc:vi.fn(),refetch:vi.fn()}));
vi.mock('@/hooks/useAuth',()=>({useAuth:()=>({user:{id:state.actor},profile:{id:state.actor,organization_id:state.lab},roles:[{role:state.role}],loading:false})}));
vi.mock('@/hooks/useResults',()=>({useResultsByProject:()=>({data:state.rows,isSuccess:true,isFetching:false,isError:false,refetch:state.refetch})}));
vi.mock('@/integrations/supabase/client',()=>({supabase:{rpc:state.rpc}}));
const blank=(id:string,name:string,sample='s1')=>({id,sample_id:sample,status:'draft',updated_at:'2026-12-19T00:00:00Z',canonical_value:null,entered_value:null,is_calculated:false,parameter_config:{parameter:{name},method:{code:'SYN-M'}}});
function mount(){
  const client=new QueryClient({defaultOptions:{queries:{retry:false},mutations:{retry:false}}});
  const ui=()=> <QueryClientProvider client={client}><RemoveUnusedTestsDialog projectId="project" samples={[{id:'s1',sample_id:'S-1'},{id:'s2',sample_id:'S-2'}]}/></QueryClientProvider>;
  const view=render(ui());return {...view,refresh:()=>view.rerender(ui()),client};
}
afterEach(()=>{cleanup();state.actor='admin';state.lab='lab';state.role='admin';state.rows=[];state.rpc.mockReset();});
describe('unused test removal',()=>{
  it('offers only blank assignments when another test remains and confirms exact revision',async()=>{
    state.rows=[blank('one','Calcium'),{...blank('two','Magnesium'),entered_value:'12'},blank('last','Iron','s2')];
    state.rpc.mockResolvedValue({data:'one',error:null});
    mount();fireEvent.click(screen.getByRole('button',{name:'Remove Unused Tests'}));
    expect(screen.queryByRole('button',{name:/Magnesium|Iron/})).not.toBeInTheDocument();
    expect(screen.getByRole('button',{name:'Confirm removal'})).toBeDisabled();
    fireEvent.click(screen.getByRole('button',{name:/S-1 — Calcium/}));
    fireEvent.click(screen.getByRole('button',{name:'Confirm removal'}));
    await waitFor(()=>expect(state.rpc).toHaveBeenCalledWith('remove_unused_sample_test',{
      _expected_actor:'admin',_expected_lab:'lab',_project_id:'project',_result_id:'one',_expected_updated_at:'2026-12-19T00:00:00Z'
    }));
    await screen.findByText(/change is recorded in the audit trail/);
  });
  it('closes a selected unused assignment without deleting it',()=>{
    state.rows=[blank('one','Calcium'),blank('two','Magnesium')];
    mount();fireEvent.click(screen.getByRole('button',{name:'Remove Unused Tests'}));
    fireEvent.click(screen.getByRole('button',{name:/S-1 — Calcium/}));
    expect(screen.getByRole('button',{name:'Confirm removal'})).toBeEnabled();
    expect(state.rpc).not.toHaveBeenCalled();
    fireEvent.click(screen.getByText('Close',{selector:'button'}));
    expect(state.rpc).not.toHaveBeenCalled();
  });
  it('refuses stale selection, non-admin role and unconfirmed deletion',async()=>{
    state.rows=[blank('one','Calcium'),blank('two','Magnesium')];
    const view=mount();fireEvent.click(screen.getByRole('button',{name:'Remove Unused Tests'}));
    fireEvent.click(screen.getByRole('button',{name:/S-1 — Calcium/}));
    state.rows=[{...blank('one','Calcium'),updated_at:'2026-12-19T00:00:01Z'},blank('two','Magnesium')];
    view.refresh();expect(screen.getByRole('button',{name:'Confirm removal'})).toBeDisabled();
    fireEvent.click(screen.getByRole('button',{name:/S-1 — Calcium/}));
    state.rpc.mockResolvedValue({data:null,error:{code:'42501'}});
    fireEvent.click(screen.getByRole('button',{name:'Confirm removal'}));
    await screen.findByText(/Removal was refused/);
    state.role='qa_officer';view.refresh();
    expect(screen.queryByRole('button',{name:'Remove Unused Tests'})).not.toBeInTheDocument();
  });
});
