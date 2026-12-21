import {cleanup,fireEvent,render,screen,waitFor} from '@testing-library/react';
import {QueryClient,QueryClientProvider} from '@tanstack/react-query';
import {afterEach,beforeEach,describe,expect,it,vi} from 'vitest';
import {LabSettingsCard} from './LabSettingsCard';

const state=vi.hoisted(()=>({actor:'admin',lab:'lab-a',admin:true,orgName:'Registered Laboratory',rows:[{setting_key:'lab_name',setting_value:'Wrong Legacy Name'}],rpc:vi.fn(),from:vi.fn(),notify:vi.fn()}));
vi.mock('@/hooks/useAuth',()=>({useAuth:()=>({user:{id:state.actor},profile:{id:state.actor,organization_id:state.lab},roles:[{role:state.admin?'admin':'qa_officer',department_id:null,lab_section:null}],loading:false,isAdmin:state.admin})}));
vi.mock('@/integrations/supabase/client',()=>({supabase:{from:state.from,rpc:state.rpc}}));
vi.mock('sonner',()=>({toast:{success:vi.fn(),error:state.notify}}));

function mount(){
 const client=new QueryClient({defaultOptions:{queries:{retry:false}}});
 const view=()=> <QueryClientProvider client={client}><LabSettingsCard/></QueryClientProvider>;
 const result=render(view());return {...result,refresh:()=>result.rerender(view())};
}
beforeEach(()=>{
 state.actor='admin';state.lab='lab-a';state.admin=true;state.orgName='Registered Laboratory';state.rows=[{setting_key:'lab_name',setting_value:'Wrong Legacy Name'}];
 state.notify.mockReset();state.rpc.mockReset().mockImplementation(async(_n:string,a:{_key:string;_value:string})=>{
   if(a._key==='lab_name')state.orgName=a._value.trim();
   state.rows=[...state.rows.filter(r=>r.setting_key!==a._key),{setting_key:a._key,setting_value:a._value.trim()}];
   return {data:a._value.trim(),error:null};
 });
 state.from.mockReset().mockImplementation((table:string)=>{
   const chain={select:()=>chain,eq:()=>chain,in:async()=>({data:state.rows,error:null}),single:async()=>({data:{id:state.lab,name:state.orgName,accreditation:null},error:null})};return chain;
 });
});
afterEach(()=>cleanup());

describe('administrator laboratory branding',()=>{
 it('displays the registered name, creates a missing address and saves an authorized name change',async()=>{
   mount();
   expect(await screen.findByText('Registered Laboratory')).toBeInTheDocument();
   expect(screen.queryByText('Wrong Legacy Name')).not.toBeInTheDocument();
   fireEvent.click(screen.getByRole('button',{name:'Edit Address'}));
   fireEvent.change(screen.getByLabelText('Address'),{target:{value:'Synthetic address'}});
   fireEvent.click(screen.getByRole('button',{name:'Save Address'}));
   await screen.findByText('Synthetic address');
   expect(state.rpc).toHaveBeenCalledWith('save_lab_setting_for_actor',{_expected_actor:'admin',_expected_lab:'lab-a',_key:'lab_address',_value:'Synthetic address'});
   fireEvent.click(screen.getByRole('button',{name:'Edit Laboratory Name'}));
   fireEvent.change(screen.getByLabelText('Laboratory Name'),{target:{value:' '}});
   expect(screen.getByRole('button',{name:'Save Laboratory Name'})).toBeDisabled();
   fireEvent.change(screen.getByLabelText('Laboratory Name'),{target:{value:'Renamed Laboratory'}});
   fireEvent.click(screen.getByRole('button',{name:'Save Laboratory Name'}));
   await screen.findByText('Renamed Laboratory');
 });
 it('saves and clears informational designations without changing authorization',async()=>{
   mount();await screen.findByText('Registered Laboratory');
   for(const [label,key,value] of [['Laboratory Manager','lab_manager_name','Synthetic Manager'],['QA Contact','lab_qa_contact_name','Synthetic Contact']]){
     fireEvent.click(screen.getByRole('button',{name:'Edit '+label}));
     fireEvent.change(screen.getByLabelText(label),{target:{value}});
     fireEvent.click(screen.getByRole('button',{name:'Save '+label}));
     await screen.findByText(value);
     expect(state.rpc).toHaveBeenCalledWith('save_lab_setting_for_actor',{_expected_actor:'admin',_expected_lab:'lab-a',_key:key,_value:value});
   }
   fireEvent.click(screen.getByRole('button',{name:'Edit QA Contact'}));
   fireEvent.change(screen.getByLabelText('QA Contact'),{target:{value:''}});
   fireEvent.click(screen.getByRole('button',{name:'Save QA Contact'}));
   await waitFor(()=>expect(screen.getByRole('button',{name:'Edit QA Contact'})).toBeEnabled());
   expect(screen.queryByText('Synthetic Contact')).not.toBeInTheDocument();
   expect(state.rpc).toHaveBeenCalledWith('save_lab_setting_for_actor',{_expected_actor:'admin',_expected_lab:'lab-a',_key:'lab_qa_contact_name',_value:''});
 });
 it('does not carry a draft across laboratory or actor changes and hides admin controls after demotion',async()=>{
   const view=mount();await screen.findByText('Registered Laboratory');
   fireEvent.click(screen.getByRole('button',{name:'Edit Address'}));
   fireEvent.change(screen.getByLabelText('Address'),{target:{value:'Previous lab draft'}});
   state.actor='other';state.lab='lab-b';state.orgName='Other Laboratory';state.rows=[];view.refresh();
   await screen.findByText('Other Laboratory');
   expect(screen.queryByDisplayValue('Previous lab draft')).not.toBeInTheDocument();
   state.admin=false;view.refresh();
   expect(screen.queryByRole('button',{name:'Edit Address'})).not.toBeInTheDocument();
   expect(state.rpc).not.toHaveBeenCalled();
 });
 it('blocks editing on retrieval failure and retains the draft if saving fails',async()=>{
   const view=mount();await screen.findByText('Registered Laboratory');
   state.rpc.mockResolvedValue({data:null,error:{code:'42501'}});
   fireEvent.click(screen.getByRole('button',{name:'Edit Address'}));
   fireEvent.change(screen.getByLabelText('Address'),{target:{value:'Unsaved address'}});
   fireEvent.click(screen.getByRole('button',{name:'Save Address'}));
   await waitFor(()=>expect(state.notify).toHaveBeenCalled());
   expect(screen.getByDisplayValue('Unsaved address')).toBeInTheDocument();
   state.from.mockImplementation(()=>{throw Error('unavailable')});
   state.actor='other';state.lab='lab-b';view.refresh();
   expect(await screen.findByRole('alert')).toHaveTextContent('Laboratory settings unavailable');
   expect(screen.queryByRole('button',{name:'Edit Address'})).not.toBeInTheDocument();
 });
});

describe('project number format',()=>{
 it('validates and saves the laboratory format through the actor-bound RPC',async()=>{
   mount();await screen.findByText('PRJ-{YYYY}-{SEQ:4}');
   fireEvent.click(screen.getByRole('button',{name:'Edit Project number format'}));
   fireEvent.change(screen.getByLabelText('Project number format'),{target:{value:'invalid'}});
   expect(screen.getByRole('button',{name:'Save Project number format'})).toBeDisabled();
   expect(state.rpc).not.toHaveBeenCalled();
   fireEvent.change(screen.getByLabelText('Project number format'),{target:{value:'LAB/{YYYY}/{SEQ:3}'}});
   fireEvent.click(screen.getByRole('button',{name:'Save Project number format'}));
   await screen.findByText('LAB/{YYYY}/{SEQ:3}');
   expect(state.rpc).toHaveBeenCalledWith('save_lab_setting_for_actor',{_expected_actor:'admin',_expected_lab:'lab-a',_key:'project_number_format',_value:'LAB/{YYYY}/{SEQ:3}'});
 });
});
