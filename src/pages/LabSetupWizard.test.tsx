import {afterEach,beforeEach,describe,expect,it,vi} from 'vitest';
import {cleanup,fireEvent,render,screen,waitFor} from '@testing-library/react';
import {MemoryRouter,Routes,Route} from 'react-router-dom';
import {QueryClient,QueryClientProvider} from '@tanstack/react-query';
import LabSetupWizard from './LabSetupWizard';
const mock=vi.hoisted(()=>({rpc:vi.fn(),identity:vi.fn(),success:vi.fn(),error:vi.fn()}));
vi.mock('@/hooks/useCommercialScope',()=>({
  useCommercialScope:()=>({enabled:true,orgId:'lab-a',userId:'actor',key:['actor','lab-a']}),
  requireCommercialIdentity:mock.identity,
}));
vi.mock('@/integrations/supabase/client',()=>({supabase:{rpc:mock.rpc}}));
vi.mock('sonner',()=>({toast:{success:mock.success,error:mock.error}}));
function fill(){
  const client=new QueryClient({defaultOptions:{queries:{retry:false}}});
  render(<QueryClientProvider client={client}><MemoryRouter initialEntries={['/setup']}><Routes><Route path="/setup" element={<LabSetupWizard/>}/><Route path="/" element={<p>Current workspace</p>}/></Routes></MemoryRouter></QueryClientProvider>);
  fireEvent.click(screen.getByRole('button',{name:'Next'}));
  fireEvent.click(screen.getByRole('button',{name:/Environmental Laboratory/}));
  fireEvent.click(screen.getByRole('button',{name:'Next'}));
  fireEvent.change(screen.getByLabelText('Lab Address'),{target:{value:' Synthetic address '}});
  fireEvent.click(screen.getByRole('button',{name:'Next'}));
  fireEvent.click(screen.getByRole('button',{name:'Configure Workspace'}));
  fireEvent.click(screen.getByRole('button',{name:'Confirm & Launch'}));
}
const receipt={lab_id:'lab-a',pack:'environmental',department_slugs:['instrumentation','microbiology','wet-chemistry'],settings:{lab_type:'environmental',lab_address:'Synthetic address'}};
describe('existing workspace setup',()=>{
  beforeEach(()=>{vi.resetAllMocks();mock.identity.mockResolvedValue({orgId:'lab-a',userId:'actor'});});
  afterEach(cleanup);
  it('sends one atomic scoped additive configuration request and verifies its receipt',async()=>{
    mock.rpc.mockResolvedValue({data:receipt,error:null});
    fill();
    expect(await screen.findByText('Current workspace')).toBeInTheDocument();
    expect(mock.rpc).toHaveBeenCalledTimes(1);
    expect(mock.rpc).toHaveBeenCalledWith('configure_existing_lab_workspace',expect.objectContaining({_expected_actor:'actor',_expected_lab:'lab-a',_pack:'environmental',_settings:{lab_address:'Synthetic address'},_departments:expect.arrayContaining([expect.objectContaining({slug:'wet-chemistry'})])}));
    expect(mock.success).toHaveBeenCalledTimes(1);
  });
  it.each([{data:null,error:{message:'private SQL error'}},{data:{...receipt,lab_id:'lab-b'},error:null}])('does not claim success or replay an uncertain write',async response=>{
    mock.rpc.mockResolvedValue(response);
    fill();
    expect(await screen.findByRole('alert')).toHaveTextContent('could not be confirmed');
    expect(screen.getByRole('button',{name:'Configure Workspace'})).toBeDisabled();
    expect(screen.queryByText('private SQL error')).not.toBeInTheDocument();
    expect(mock.success).not.toHaveBeenCalled();
    expect(mock.rpc).toHaveBeenCalledTimes(1);
    fireEvent.click(screen.getByRole('button',{name:'Review current workspace'}));
    await waitFor(()=>expect(screen.getByText('Current workspace')).toBeInTheDocument());
  });
});
