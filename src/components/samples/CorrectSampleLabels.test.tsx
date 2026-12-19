import { afterEach,describe,expect,it,vi } from 'vitest';
import { cleanup,fireEvent,render,screen,waitFor } from '@testing-library/react';
import { QueryClient,QueryClientProvider } from '@tanstack/react-query';
import type { Sample } from '@/hooks/useSamples';
import { CorrectSampleLabels } from './CorrectSampleLabels';
const state=vi.hoisted(()=>({role:'admin',rpc:vi.fn()}));
vi.mock('@/hooks/useAuth',()=>({useAuth:()=>({user:{id:'actor'},profile:{id:'actor',organization_id:'lab'},roles:[{role:state.role}],loading:false})}));
vi.mock('@/integrations/supabase/client',()=>({supabase:{rpc:state.rpc}}));
const sample:Sample={id:'s1',sample_id:'S1',field_id:'W1',project_id:'p1',matrix:'surface_water',location:'Old',depth:null,
 collection_date:'2026-12-01',collection_time:null,status:'received',sample_type:'grab',preservation_type:null,container_type:null,
 created_at:'2026-12-01T00:00:00Z',updated_at:'2026-12-01T00:00:00Z'};
function mount(){const c=new QueryClient();const ui=(s:Sample)=><QueryClientProvider client={c}><CorrectSampleLabels sample={s}/></QueryClientProvider>;
 const v=render(ui(sample));return {...v,refresh:(s:Sample)=>v.rerender(ui(s))};}
afterEach(()=>{cleanup();state.role='admin';state.rpc.mockReset();});
describe('registration label correction',()=>{
 it('confirms exact revision and leaves identity outside the request',async()=>{
  state.rpc.mockResolvedValue({data:'s1',error:null});mount();
  fireEvent.click(screen.getByRole('button',{name:'Correct registration labels'}));
  expect(screen.getByRole('button',{name:'Confirm correction'})).toBeDisabled();
  fireEvent.change(screen.getByLabelText('Corrected station'),{target:{value:'New station'}});
  fireEvent.click(screen.getByRole('button',{name:'Confirm correction'}));
  await waitFor(()=>expect(state.rpc).toHaveBeenCalledWith('correct_sample_registration_labels',{
   _expected_actor:'actor',_expected_lab:'lab',_project_id:'p1',_sample_id:'s1',_expected_updated_at:sample.updated_at,
   _field_id:'W1',_location:'New station',_depth:''}));
  await screen.findByText(/Previous and new details/);
 });
 it('blocks stale revisions, started records and QA-only access',()=>{
  const v=mount();fireEvent.click(screen.getByRole('button',{name:'Correct registration labels'}));
  fireEvent.change(screen.getByLabelText('Corrected station'),{target:{value:'New'}});
  v.refresh({...sample,updated_at:'2026-12-02T00:00:00Z'});
  expect(screen.getByRole('button',{name:'Confirm correction'})).toBeDisabled();
  fireEvent.click(screen.getByRole('button',{name:'Cancel correction'}));v.refresh({...sample,status:'in_progress'});
  expect(screen.queryByRole('button',{name:'Correct registration labels'})).not.toBeInTheDocument();
  state.role='qa_officer';v.refresh(sample);
  expect(screen.queryByRole('button',{name:'Correct registration labels'})).not.toBeInTheDocument();
  expect(state.rpc).not.toHaveBeenCalled();
 });
});
