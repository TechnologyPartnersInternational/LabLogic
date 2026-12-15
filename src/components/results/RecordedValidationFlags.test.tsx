import {render,screen,fireEvent,waitFor} from '@testing-library/react';
import {QueryClient,QueryClientProvider} from '@tanstack/react-query';
import {MemoryRouter} from 'react-router-dom';
import {describe,it,expect,vi,beforeEach} from 'vitest';
import {RecordedValidationFlags} from './RecordedValidationFlags';
const state=vi.hoisted(()=>({rpc:vi.fn(),qa:true}));
vi.mock('@/integrations/supabase/client',()=>({supabase:{rpc:state.rpc}}));
vi.mock('@/hooks/useAuth',()=>({useAuth:()=>({user:{id:'actor'},profile:{id:'actor',organization_id:'lab'},roles:[{role:state.qa?'qa_officer':'admin',department_id:null,lab_section:null}],loading:false,isAdmin:!state.qa,isQaOfficer:state.qa})}));
const id='00000000-0000-4000-8000-000000000001';
const project='00000000-0000-4000-8000-000000000002';
const row={id,actor_id:'actor',organization_id:'lab',project_id:project,project_code:'TEST',sample_name:'Sample A',parameter_name:'pH',result_id:'00000000-0000-4000-8000-000000000003',result_updated_at:'2026-12-15T01:02:03+00:00',code:'SYN',message:'Synthetic warning',severity:'warning',created_at:'2026-12-15T01:00:00+00:00',resolved:false,reason:null,resolved_at:null,resolved_by:null,resolved_by_name:null,resolved_result_updated_at:null,can_acknowledge:true};
function mount(){const client=new QueryClient({defaultOptions:{queries:{retry:false}}});return render(<QueryClientProvider client={client}><MemoryRouter><RecordedValidationFlags/></MemoryRouter></QueryClientProvider>);}
describe('recorded validation flags',()=>{
 beforeEach(()=>{state.rpc.mockReset();state.qa=true;});
 it('requires a reason and submits actor, project and exact revision; refresh shows retained evidence',async()=>{
   let resolved=false;
   state.rpc.mockImplementation(async(name:string)=>{
     if(name==='acknowledge_recorded_validation_flag_for_actor'){resolved=true;return {data:id,error:null};}
     return {data:[resolved?{...row,resolved:true,reason:'Checked source',resolved_at:row.created_at,resolved_by:'actor',resolved_by_name:'Synthetic QA',resolved_result_updated_at:row.result_updated_at,can_acknowledge:false}:row],error:null};
   });
   mount();fireEvent.click(await screen.findByRole('button',{name:'Acknowledge recorded flag'}));
   expect(screen.getByRole('button',{name:'Confirm acknowledgement'})).toBeDisabled();
   fireEvent.change(screen.getByLabelText(/Reason \(required/),{target:{value:'  Checked source  '}});
   fireEvent.click(screen.getByRole('button',{name:'Confirm acknowledgement'}));
   await waitFor(()=>expect(state.rpc).toHaveBeenCalledWith('acknowledge_recorded_validation_flag_for_actor',{_expected_actor:'actor',_expected_lab:'lab',_project_id:project,_flag_id:id,_expected_result_updated_at:row.result_updated_at,_reason:'Checked source'}));
   expect(await screen.findByText(/Recorded reason: Checked source/)).toBeInTheDocument();
   expect(screen.getByText(/Acknowledged at this result revision/)).toBeInTheDocument();
 });
 it('does not apply an old acknowledgement draft to a new result revision after a rejected request',async()=>{
   let changed=false;
   state.rpc.mockImplementation(async(name:string)=>{
     if(name==='acknowledge_recorded_validation_flag_for_actor'){changed=true;return {data:null,error:{message:'stale revision'}};}
     return {data:[changed?{...row,result_updated_at:'2026-12-15T01:03:03+00:00'}:row],error:null};
   });
   mount();fireEvent.click(await screen.findByRole('button',{name:'Acknowledge recorded flag'}));
   fireEvent.change(screen.getByLabelText(/Reason \(required/),{target:{value:'Old revision only'}});
   fireEvent.click(screen.getByRole('button',{name:'Confirm acknowledgement'}));
   expect(await screen.findByText(/The result revision changed/)).toBeInTheDocument();
   expect(screen.queryByRole('button',{name:'Confirm acknowledgement'})).not.toBeInTheDocument();
   fireEvent.click(screen.getByRole('button',{name:'Acknowledge recorded flag'}));
   expect(screen.getByLabelText(/Reason \(required/)).toHaveValue('');
   expect(screen.getByRole('button',{name:'Confirm acknowledgement'})).toBeDisabled();
 });
 it('admin is read-only even if an inconsistent response advertises an action',async()=>{
   state.qa=false;state.rpc.mockResolvedValue({data:[row],error:null});mount();
   expect(await screen.findByText('Synthetic warning')).toBeInTheDocument();
   expect(screen.queryByRole('button',{name:'Acknowledge recorded flag'})).not.toBeInTheDocument();
 });
 it('withholds misdirected flag responses',async()=>{
   state.rpc.mockResolvedValue({data:[{...row,organization_id:'other'}],error:null});mount();
   expect(await screen.findByRole('alert')).toHaveTextContent('Recorded flags unavailable');
   expect(screen.queryByText('Synthetic warning')).not.toBeInTheDocument();
 });
});
