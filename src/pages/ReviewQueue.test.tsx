import {afterEach,beforeEach,describe,expect,it,vi} from 'vitest';
import {act,cleanup,fireEvent,render,screen,waitFor} from '@testing-library/react';
import {QueryClient,QueryClientProvider} from '@tanstack/react-query';
import type {ReactNode} from 'react';
import ReviewQueue from './ReviewQueue';

const state=vi.hoisted(()=>({
  actor:'qa',role:'qa_officer',projectStatus:'active',issued:null as string|null,
  rows:[] as Record<string,unknown>[],rpc:vi.fn(),from:vi.fn(),
}));
vi.mock('@/hooks/useDepartments',()=>({useDepartments:()=>({data:[{id:'wet',name:'Wet Chemistry'}]})}));
vi.mock('@/hooks/useAuth',()=>({useAuth:()=>({
  user:{id:state.actor},profile:{id:state.actor,organization_id:'lab'},
  roles:[{role:state.role,department_id:state.role==='lab_supervisor'?'wet':null,lab_section:null}],
  loading:false,isQaOfficer:state.role==='qa_officer',isAdmin:false,isLabSupervisor:state.role==='lab_supervisor',
})}));
vi.mock('@/hooks/useProjects',()=>({useProjects:()=>({data:[{id:'project',code:'SYN',title:'Synthetic test',status:state.projectStatus,results_issued_date:state.issued}]})}));
vi.mock('@/hooks/useSamples',()=>({useSamplesByProject:()=>({
  data:[{id:'sample',sample_id:'SYN-1',matrix:'surface_water',status:'completed'}],
  isLoading:false,isSuccess:true,isError:false,isFetching:false,
})}));
vi.mock('@/integrations/supabase/client',()=>({supabase:{from:state.from,rpc:state.rpc}}));
vi.mock('sonner',()=>({toast:{success:vi.fn(),error:vi.fn()}}));
// Replace only the Radix project picker with a native select; keep the actual
// review page, correction controls, grid and mutation state.
vi.mock('@/components/ui/select',()=>({
  Select:({value,onValueChange,disabled,children}:{value:string;onValueChange:(v:string)=>void;disabled?:boolean;children:ReactNode})=>
    <select aria-label="Synthetic project" value={value} disabled={disabled} onChange={e=>onValueChange(e.target.value)}><option value="">Choose project</option>{children}</select>,
  SelectTrigger:()=>null,SelectValue:()=>null,
  SelectContent:({children}:{children:ReactNode})=><>{children}</>,
  SelectItem:({value,children}:{value:string;children:ReactNode})=><option value={value}>{children}</option>,
}));
const updated='2026-12-12T10:00:00Z',approved='2026-12-12T09:00:00Z';
const row=(id:string,name:string,value:number,calculated=false,status='approved')=>({
  id,sample_id:'sample',entered_value:String(value),canonical_value:value,canonical_unit:'mg/L as CaCO3',
  is_below_mdl:false,status,analyst_notes:null,entered_by:'analyst',reviewed_by:'supervisor',
  updated_at:updated,approved_at:status==='approved'?approved:null,is_calculated:calculated,
  calculation_provenance_id:calculated?'provenance':null,
  parameter_config:{id:'cfg-'+id,mdl:0,canonical_unit:'mg/L as CaCO3',parameter:{id:'p-'+id,name,abbreviation:id,lab_section:'wet_chemistry',department_id:'wet'}},
});
function mount(){
  const client=new QueryClient({defaultOptions:{queries:{retry:false},mutations:{retry:false}}});
  const component=()=> <QueryClientProvider client={client}><ReviewQueue/></QueryClientProvider>;
  const view=render(component());
  return {...view,refresh:()=>view.rerender(component())};
}
async function project(){
  fireEvent.change(screen.getByLabelText('Synthetic project'),{target:{value:'project'}});
}
describe('separate-role controlled correction and QA review (#37 #47)',()=>{
 beforeEach(()=>{
  state.actor='qa';state.role='qa_officer';state.projectStatus='active';state.issued=null;
  state.rows=[row('measured','Measured hardness',150),row('calculated','Calculated hardness',174.3,true),row('pending','Other analyte',2,false,'reviewed')];
  state.rpc.mockReset();state.rpc.mockImplementation(async(name:string)=>({data:name==='transition_review_results_for_actor'?1:null,error:null}));
  state.from.mockReset();state.from.mockImplementation((table:string)=>{
    const chain={select:()=>chain,eq:()=>chain,in:()=>chain,order:()=>chain,
      range:async()=>{const data=table==='samples'?[{id:'sample'}]:state.rows;return {data,count:data.length,error:null};}};
    return chain;
  });
 });
 afterEach(cleanup);
 it('requires a fresh reason per target and sends exact original approval and result versions as QA only',async()=>{
  mount();await project();
  const target=await screen.findByLabelText('Approved result');
  fireEvent.change(target,{target:{value:'measured'}});
  const reason=screen.getByLabelText('Reason for correction (required)');
  fireEvent.change(reason,{target:{value:'Reason for measured result'}});
  expect(screen.getByRole('button',{name:'Return approval for correction'})).toBeEnabled();
  fireEvent.change(target,{target:{value:'calculated'}});
  expect(reason).toHaveValue('');
  expect(screen.getByRole('button',{name:'Return approval for correction'})).toBeDisabled();
  fireEvent.change(reason,{target:{value:'Recalculate against independently approved source'}});
  fireEvent.click(screen.getByRole('button',{name:'Return approval for correction'}));
  await waitFor(()=>expect(state.rpc).toHaveBeenCalledWith('reopen_approval_for_actor',{
   _expected_actor:'qa',_expected_lab:'lab',_project_id:'project',_result_id:'calculated',_expected_updated_at:updated,_expected_approved_at:approved,
   _reason:'Recalculate against independently approved source',
  }));
  expect(state.rpc).toHaveBeenCalledTimes(1);
 });
 it('selects only eligible cells by row and column and keeps decisions explicit',async()=>{
  state.rows.push(row('second','Second analyte',3,false,'reviewed'),
    {...row('own','Own analyte',4,false,'reviewed'),entered_by:'qa'});
  mount();await project();
  fireEvent.click(await screen.findByLabelText('Select row SYN-1'));
  expect(screen.getByLabelText('Select SYN-1 / Other analyte')).toBeChecked();
  expect(screen.getByLabelText('Select SYN-1 / Second analyte')).toBeChecked();
  expect(screen.getByLabelText('Select SYN-1 / Own analyte')).not.toBeChecked();
  fireEvent.click(screen.getByLabelText('Select column Second analyte'));
  expect(screen.getByLabelText('Select SYN-1 / Second analyte')).not.toBeChecked();
  expect(screen.getByLabelText('Select SYN-1 / Other analyte')).toBeChecked();
  expect(state.rpc).not.toHaveBeenCalled();
 });
 it('limits bulk actions to the displayed department',async()=>{
  const extra=row('metal','Metal',3,false,'reviewed');
  extra.parameter_config.parameter.department_id='instrumentation';
  extra.parameter_config.parameter.lab_section='instrumentation';
  state.rows.push(extra);
  mount();await project();
  fireEvent.change(await screen.findByLabelText('Department'),{target:{value:'wet'}});
  expect(screen.queryByLabelText('Select SYN-1 / Metal')).not.toBeInTheDocument();
  fireEvent.click(screen.getByRole('button',{name:'Select eligible (1)'}));
  expect(screen.getByLabelText('Department')).toBeDisabled();
  expect(screen.getByLabelText('Select SYN-1 / Other analyte')).toBeChecked();
 });
 it('allows an independent QA-only user to authorize reviewed results without supervisor rights',async()=>{
  mount();await project();
  fireEvent.click(await screen.findByRole('button',{name:'Select eligible (1)'}));
  fireEvent.click(screen.getByRole('button',{name:'Final Approve Selected'}));
  fireEvent.click(await screen.findByRole('button',{name:'Confirm approval'}));
  await waitFor(()=>expect(state.rpc).toHaveBeenCalledWith('transition_review_results_for_actor',{
   _expected_actor:'qa',_expected_lab:'lab',_project_id:'project',_stage:'reviewed',_action:'approve',_items:[{id:'pending',expectedUpdatedAt:updated}],
  }));
 });
 it('serializes rapid correction confirmations before the mutation state renders',async()=>{
  let resolve!: (v:{data:null;error:null})=>void;
  state.rpc.mockReturnValue(new Promise(r=>{resolve=r;}));
  mount();await project();
  fireEvent.change(await screen.findByLabelText('Approved result'),{target:{value:'measured'}});
  fireEvent.change(screen.getByLabelText('Reason for correction (required)'),{target:{value:'Synthetic correction'}});
  const button=screen.getByRole('button',{name:'Return approval for correction'});
  act(()=>{button.click();button.click();});
  await waitFor(()=>expect(state.rpc).toHaveBeenCalledTimes(1));
  await act(async()=>{resolve({data:null,error:null});});
  await waitFor(()=>expect(screen.queryByLabelText('Reason for correction (required)')).not.toBeInTheDocument());
 });
 it('discards the previous account selection and reason on identity change',async()=>{
  const view=mount();await project();
  fireEvent.change(await screen.findByLabelText('Approved result'),{target:{value:'measured'}});
  fireEvent.change(screen.getByLabelText('Reason for correction (required)'),{target:{value:'Previous user reason'}});
  state.actor='other-qa';view.refresh();
  expect(screen.getByLabelText('Synthetic project')).toHaveValue('');
  expect(screen.queryByLabelText('Reason for correction (required)')).not.toBeInTheDocument();
  await project();
  fireEvent.change(await screen.findByLabelText('Approved result'),{target:{value:'measured'}});
  expect(screen.getByLabelText('Reason for correction (required)')).toHaveValue('');
  expect(screen.getByRole('button',{name:'Return approval for correction'})).toBeDisabled();
  expect(state.rpc).not.toHaveBeenCalled();
 });
 it('does not offer correction to a supervisor-only identity or on a released project',async()=>{
  state.role='lab_supervisor';const view=mount();await project();
  await screen.findByText('No results pending review');
  expect(screen.queryByLabelText('Approved result')).not.toBeInTheDocument();
  state.role='qa_officer';state.projectStatus='completed';state.issued='2026-12-12';view.refresh();await project();
  await screen.findByRole('button',{name:'Final Approve Selected'});
  expect(screen.queryByLabelText('Approved result')).not.toBeInTheDocument();
  expect(state.rpc).not.toHaveBeenCalled();
 });
});
