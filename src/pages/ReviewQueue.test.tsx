import {afterEach,beforeEach,describe,expect,it,vi} from 'vitest';
import {act,cleanup,fireEvent,render,screen,waitFor} from '@testing-library/react';
import {QueryClient,QueryClientProvider} from '@tanstack/react-query';
import type {ReactNode} from 'react';
import ReviewQueue from './ReviewQueue';
import {toast} from 'sonner';

const state=vi.hoisted(()=>({
  actor:'qa',role:'qa_officer',additionalRoles:[] as string[],projectStatus:'active',issued:null as string|null,
  rows:[] as Record<string,unknown>[],samples:[] as {id:string;sample_id:string;matrix:string;status:string}[],rpc:vi.fn(),from:vi.fn(),evidenceRpc:vi.fn(),selects:[] as {table:string;columns:string}[],
}));
vi.mock('@/hooks/useDepartments',()=>({useDepartments:()=>({data:[{id:'wet',name:'Wet Chemistry'}]})}));
vi.mock('@/hooks/useAuth',()=>({useAuth:()=>({
  user:{id:state.actor},profile:{id:state.actor,organization_id:'lab'},
  roles:[state.role,...state.additionalRoles].map(role=>({role,department_id:role==='lab_supervisor'?'wet':null,lab_section:null})),
  loading:false,isQaOfficer:[state.role,...state.additionalRoles].includes('qa_officer'),isAdmin:[state.role,...state.additionalRoles].includes('admin'),isLabSupervisor:[state.role,...state.additionalRoles].includes('lab_supervisor'),
})}));
vi.mock('@/hooks/useProjects',()=>({useProjects:()=>({data:[{id:'project',code:'SYN',title:'Synthetic test',status:state.projectStatus,results_issued_date:state.issued}]})}));
vi.mock('@/hooks/useSamples',()=>({useSamplesByProject:()=>({
  data:state.samples,
  isLoading:false,isSuccess:true,isError:false,isFetching:false,
  refetch:async()=>({isSuccess:true,data:state.samples}),
})}));
vi.mock('@/hooks/useValidationRuleConfigs',()=>({useValidationRuleConfigs:()=>({data:[],isSuccess:true,isError:false,isFetching:false})}));
vi.mock('@/hooks/useCalculationRuleConfigs',()=>({useCalculationRuleConfigs:()=>({data:[],isSuccess:true,isError:false,isFetching:false})}));
vi.mock('@/integrations/supabase/client',()=>({supabase:{from:state.from,rpc:(name:string,args:unknown)=>name==='review_result_evidence_for_actor'?state.evidenceRpc(name,args):state.rpc(name,args)}}));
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
  id,sample_id:'sample',entered_value:String(value),entered_unit:'mg/L as CaCO3',qualifier:null,canonical_value:value,canonical_unit:'mg/L as CaCO3',
  is_below_mdl:false,status,analyst_notes:null,rejection_reason:null as string|null,entered_by:'analyst',reviewed_by:'supervisor',
  updated_at:updated,approved_at:status==='approved'?approved:null,is_calculated:calculated,
  calculation_provenance_id:calculated?'provenance':null,
  parameter_config:{id:'cfg-'+id,mdl:0,loq:0,matrix:'surface_water',canonical_unit:'mg/L as CaCO3',parameter:{id:'p-'+id,name,abbreviation:id,analyte_group:'Physico-Chemical',lab_section:'wet_chemistry',department_id:'wet'}},
});
const evidenceFor=(r:Record<string,unknown>)=>({
      result_id:r.id,result_updated_at:r.updated_at,analyst_name:'Synthetic Analyst',flag_count:r.id==='pending'?1:0,
      flags:r.id==='pending'?[{id:'flag',code:'SYN',message:'Synthetic advisory record',severity:'warning',resolved:false,reason:null,created_at:updated,resolved_by:null,resolved_at:null,resolved_by_name:null,resolved_result_updated_at:null}]:[],
      proof:r.is_calculated?{id:r.calculation_provenance_id,rule_id:'CALC_TH',formula_version:'hardness-v1',calculated_at:updated,output_value:'174.3',output_unit:'mg/L as CaCO3',inputs:[{result_id:'ca',parameter:'Calcium',value:'50',unit:'mg/L',approved_at:approved}]}:null,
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
  state.actor='qa';state.role='qa_officer';state.additionalRoles=[];state.projectStatus='active';state.issued=null;
  state.samples=[{id:'sample',sample_id:'SYN-1',matrix:'surface_water',status:'completed'}];
  state.rows=[row('measured','Measured hardness',150),row('calculated','Calculated hardness',174.3,true),row('pending','Other analyte',2,false,'reviewed')];
  state.evidenceRpc.mockReset();state.evidenceRpc.mockImplementation(async(_name:string,args:{_result_ids:string[]})=>({
    data:state.rows.filter(r=>args._result_ids.includes(String(r.id))).map(evidenceFor),error:null,
  }));
  vi.clearAllMocks();
  state.rpc.mockReset();state.rpc.mockImplementation(async(name:string)=>({data:['transition_review_results_for_actor','approve_confirmed_review_for_actor'].includes(name)?1:null,error:null}));
  state.selects=[];
  state.from.mockReset();state.from.mockImplementation((table:string)=>{
    let ids:string[]|undefined;
    let excludedStatus:string|undefined;
    const chain={select:(columns:string)=>{state.selects.push({table,columns});return chain;},eq:()=>chain,neq:(column:string,value:string)=>{if(column==='status')excludedStatus=value;return chain;},in:(_column:string,values:string[])=>{ids=values;return chain;},order:()=>chain,
      range:async(from:number,to:number)=>{const data=table==='samples'?state.samples.filter(s=>s.status!==excludedStatus).map(s=>({id:s.id})):state.rows.filter(r=>!ids||ids.includes(String(r.sample_id)));return {data:data.slice(from,to+1),count:data.length,error:null};}};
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
  expect(await screen.findByRole('alertdialog')).toHaveTextContent('Recalculate against independently approved source');
  expect(state.rpc).not.toHaveBeenCalled();
  fireEvent.click(screen.getByRole('button',{name:'Cancel'}));
  expect(state.rpc).not.toHaveBeenCalled();
  fireEvent.click(screen.getByRole('button',{name:'Return approval for correction'}));
  fireEvent.click(await screen.findByRole('button',{name:'Confirm return'}));
  await waitFor(()=>expect(state.rpc).toHaveBeenCalledWith('reopen_approval_for_actor',{
   _expected_actor:'qa',_expected_lab:'lab',_project_id:'project',_result_id:'calculated',_expected_updated_at:updated,_expected_approved_at:approved,
   _reason:'Recalculate against independently approved source',
  }));
  expect(state.rpc).toHaveBeenCalledTimes(1);
 });
 it('loads documented below-LOQ policy and previews the qualified estimate without changing the value (#25)',async()=>{
  const measured=row('estimate','Synthetic estimate',0.23456,false,'reviewed');
  state.rows=[{...measured,qualifier:'below_loq',parameter_config:{...measured.parameter_config,mdl:0.1,loq:0.5,decimal_places:3,report_below_loq_as:'qualified_value',loq_reporting_reference:'Synthetic SOP v1'}}];
  mount();await project();
  expect(await screen.findByText('Report preview: 0.235 (estimated, below LOQ) mg/L as CaCO3')).toBeInTheDocument();
  expect(state.selects.find(q=>q.table==='results')?.columns).toContain('report_below_loq_as,loq_reporting_reference');
  expect(state.rows[0].canonical_value).toBe(0.23456);
  expect(state.rpc).not.toHaveBeenCalled();
 });
 it('shows separate measured and calculated results, reviewer evidence and exact units for QA only',async()=>{
  state.rows.push(row('derived','Derived hardness',174.3,true,'reviewed'));
  mount();await project();
  expect(await screen.findByText('Calculated')).toBeInTheDocument();
  expect(screen.getByText('Measured · 1 recorded flag(s)')).toBeInTheDocument();
  fireEvent.click(screen.getByRole('button',{name:'SYN-1 · Derived hardness · 174.3 · Feedback'}));
  expect(await screen.findByText('Synthetic Analyst')).toBeInTheDocument();
  expect(screen.getByText('CALC_TH · hardness-v1')).toBeInTheDocument();
  expect(screen.getByText('Calcium: 50 mg/L')).toBeInTheDocument();
  fireEvent.click(screen.getByRole('button',{name:'SYN-1 · Other analyte · 2 · Feedback'}));
  expect(await screen.findByText('Synthetic advisory record')).toBeInTheDocument();
  expect(state.evidenceRpc).toHaveBeenCalledWith('review_result_evidence_for_actor',{
    _expected_actor:'qa',_expected_lab:'lab',_project_id:'project',_result_ids:['measured','calculated','pending','derived'],
  });
  expect(state.rpc).not.toHaveBeenCalled();
 });
 it('renders saved analyst and return notes as literal text, not markup (#44 SEC-10)',async()=>{
  const note='<script data-ll-probe="note">synthetic</script> =1+1';
  const rejection='<img data-ll-probe="return" src="invalid"> =2+2';
  state.rows=[{...row('pending','Other analyte',2,false,'reviewed'),analyst_notes:note,rejection_reason:rejection}];
  mount();await project();
  fireEvent.click(await screen.findByRole('button',{name:'SYN-1 · Other analyte · 2 · Feedback'}));
  expect(await screen.findByText(note)).toBeInTheDocument();
  expect(screen.getByText(rejection)).toBeInTheDocument();
  expect(document.querySelector('[data-ll-probe]')).toBeNull();
  expect(state.rpc).not.toHaveBeenCalled();
 });
 it('shows all REV-01 measured and calculated evidence to a supervisor-only reviewer',async()=>{
  state.actor='supervisor';state.role='lab_supervisor';
  const measured=row('pending','Measured analyte',2,false,'pending_review');
  state.rows=[{...measured,analyst_notes:'Synthetic bench observation retained',
    parameter_config:{...measured.parameter_config,mdl:0.1,loq:0.5}},
    row('derived','Derived hardness',174.3,true,'pending_review')];
  mount();await project();
  fireEvent.click(await screen.findByRole('button',{name:'SYN-1 · Measured analyte · 2 · Feedback'}));
  const field=(label:string)=>screen.getByText(label,{exact:true}).nextElementSibling;
  expect(field('Source')).toHaveTextContent('Measured');
  expect(field('Analyst (current name)')).toHaveTextContent('Synthetic Analyst');
  expect(field('Analyst (current name)')).toHaveTextContent('Recorded actor: analyst');
  expect(field('Stored canonical value (not a reporting decision)')).toHaveTextContent('2 mg/L as CaCO3');
  expect(field('MDL / LOQ')).toHaveTextContent('0.1 / 0.5 mg/L as CaCO3');
  expect(screen.getByText('Synthetic bench observation retained')).toBeInTheDocument();
  expect(screen.getByText('Synthetic advisory record')).toBeInTheDocument();
  fireEvent.click(screen.getByRole('button',{name:'SYN-1 · Measured analyte · 2 · Feedback'}));
  fireEvent.click(screen.getByRole('button',{name:'SYN-1 · Derived hardness · 174.3 · Feedback'}));
  expect(field('Source')).toHaveTextContent('Calculated');
  expect(field('Stored canonical value (not a reporting decision)')).toHaveTextContent('174.3 mg/L as CaCO3');
  expect(screen.getByText('Authoritative calculation evidence')).toBeInTheDocument();
  expect(screen.getByText('CALC_TH · hardness-v1')).toBeInTheDocument();
  expect(screen.getByText('Output: 174.3 mg/L as CaCO3')).toBeInTheDocument();
  expect(screen.getByText('Calcium: 50 mg/L')).toBeInTheDocument();
  expect(state.rpc).not.toHaveBeenCalled();
 });
 it('fails closed when review evidence is missing or no longer matches the result revision',async()=>{
  state.evidenceRpc.mockResolvedValue({data:[],error:null});
  mount();await project();
  expect(await screen.findByText('Complete review data and evidence could not be verified. Reload before acting.')).toBeInTheDocument();
  expect(screen.queryByRole('button',{name:'Final Approve Selected'})).not.toBeInTheDocument();
  expect(state.rpc).not.toHaveBeenCalled();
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
 it('pages a 100-sample 40-test project and retains exact cross-page selections and completeness',async()=>{
  state.samples=Array.from({length:100},(_,i)=>({id:'sample-'+i,sample_id:'SYN-'+String(i+1).padStart(3,'0'),matrix:'surface_water',status:'completed'}));
  state.rows=state.samples.flatMap((s,i)=>Array.from({length:40},(_,j)=>{
   const base=row('p'+j,'Test '+j,j+1,false,i===99&&j===39?'draft':'reviewed');
   return {...base,id:s.id+'-p'+j,sample_id:s.id};
  }));
  state.rpc.mockImplementation(async(_name:string,args:{_items?:unknown[]})=>({data:args._items?.length??null,error:null}));
  mount();await project();
  const first=await screen.findByLabelText('Select SYN-001 / Test 0',{}, {timeout:15000});
  expect(screen.getByText('Showing samples 1–10 of 100 · Page 1 of 10')).toBeInTheDocument();
  expect(screen.getAllByRole('row')).toHaveLength(11);
  expect(screen.queryByLabelText('Select SYN-011 / Test 0')).not.toBeInTheDocument();
  fireEvent.click(first);
  fireEvent.click(screen.getByRole('button',{name:'Next samples'}));
  expect(screen.getByText('Showing samples 11–20 of 100 · Page 2 of 10')).toBeInTheDocument();
  fireEvent.click(screen.getByLabelText('Select SYN-011 / Test 0'));
  fireEvent.click(screen.getByRole('button',{name:'Previous samples'}));
  expect(screen.getByLabelText('Select SYN-001 / Test 0')).toBeChecked();
  expect(screen.getByRole('button',{name:'Clear (2)'})).toBeInTheDocument();
  fireEvent.click(screen.getByRole('button',{name:'Final Approve Selected'}));
  expect(await screen.findByText(/99 complete samples, 1 incomplete samples/)).toBeInTheDocument();
  fireEvent.click(screen.getByRole('button',{name:'Confirm approval'}));
  await waitFor(()=>expect(state.rpc).toHaveBeenCalledWith('approve_confirmed_review_for_actor',{
   _expected_actor:'qa',_expected_lab:'lab',_project_id:'project',_stage:'reviewed',
   _items:[{id:'sample-0-p0',expectedUpdatedAt:updated},{id:'sample-10-p0',expectedUpdatedAt:updated}],
   _snapshot:{samples:state.samples.map(({id,status,matrix})=>({id,status,matrix})),
     results:state.rows.map(r=>({id:r.id,sample_id:r.sample_id,updated_at:r.updated_at,status:r.status,
       entered_value:r.entered_value,entered_by:r.entered_by,reviewed_by:r.reviewed_by,
       parameter_config_id:(r.parameter_config as {id:string}).id})),
     evidence:state.rows.filter(r=>['sample-0-p0','sample-10-p0'].includes(String(r.id))).map(evidenceFor)},
  }));
 },30000);
 it('sends only selected result feedback, retains returned analyst notes and identifies each specific reason',async()=>{
  state.rows.push(row('second','Second analyte',3,false,'reviewed'),row('third','Unselected analyte',4,false,'reviewed'));
  state.rows[2].analyst_notes='Analyst reply to supervisor';
  state.rows[2].rejection_reason='Earlier reason';
  state.rpc.mockResolvedValue({data:2,error:null});
  mount();await project();
  fireEvent.click(await screen.findByRole('button',{name:'SYN-1 · Other analyte · 2 · Feedback'}));
  expect(await screen.findByText('Analyst reply to supervisor')).toBeInTheDocument();
  expect(screen.getByText('Earlier reason')).toBeInTheDocument();
  fireEvent.change(screen.getByLabelText('Feedback draft'),{target:{value:'Check transcription'}});
  fireEvent.click(screen.getByRole('button',{name:'Save draft'}));
  fireEvent.click(screen.getByRole('button',{name:'SYN-1 · Second analyte · 3 · Feedback'}));
  fireEvent.change(await screen.findByLabelText('Feedback draft'),{target:{value:'Check dilution'}});
  fireEvent.click(screen.getByRole('button',{name:'Save draft'}));
  fireEvent.click(screen.getByLabelText('Select SYN-1 / Other analyte'));
  fireEvent.click(screen.getByLabelText('Select SYN-1 / Second analyte'));
  fireEvent.click(screen.getByRole('button',{name:'Reject Selected'}));
  fireEvent.change(await screen.findByLabelText('General rejection reason'),{target:{value:'Repeat checks'}});
  fireEvent.click(screen.getByRole('button',{name:'Reject Selected Results'}));
  await waitFor(()=>expect(state.rpc).toHaveBeenCalledWith('transition_review_results_for_actor',{
    _expected_actor:'qa',_expected_lab:'lab',_project_id:'project',_stage:'reviewed',_action:'reject',
    _items:[{id:'pending',expectedUpdatedAt:updated,reason:'Repeat checks\n\nSpecific issue: Check transcription'},{id:'second',expectedUpdatedAt:updated,reason:'Repeat checks\n\nSpecific issue: Check dilution'}],
  }));
 });
 it('routes a QA review deficiency to supervisory review with exact selected revision',async()=>{
  mount();await project();
  fireEvent.click(await screen.findByRole('button',{name:'Select eligible (1)'}));
  fireEvent.click(screen.getByRole('button',{name:'Reject Selected'}));
  fireEvent.click(await screen.findByRole('radio',{name:'Review deficiency - supervisor review'}));
  fireEvent.change(screen.getByLabelText('General rejection reason'),{target:{value:'Verify the method record'}});
  expect(screen.getByRole('alertdialog')).toHaveTextContent('without editing values');
  fireEvent.click(screen.getByRole('button',{name:'Reject Selected Results'}));
  await waitFor(()=>expect(state.rpc).toHaveBeenCalledWith('transition_review_results_for_actor',{
    _expected_actor:'qa',_expected_lab:'lab',_project_id:'project',_stage:'reviewed',_action:'return_supervisor',
    _items:[{id:'pending',expectedUpdatedAt:updated,reason:'Verify the method record'}],
  }));
 });
 it('does not reject selected reviewed results if the confirmation is cancelled',async()=>{
  mount();await project();
  fireEvent.click(await screen.findByRole('button',{name:'Select eligible (1)'}));
  fireEvent.click(screen.getByRole('button',{name:'Reject Selected'}));
  const dialog=await screen.findByRole('alertdialog',{name:'Reject Selected Results'});
  fireEvent.change(screen.getByLabelText('General rejection reason'),{target:{value:'Synthetic correction reason'}});
  expect(screen.getByRole('button',{name:'Reject Selected Results'})).toBeEnabled();
  fireEvent.click(screen.getByRole('button',{name:'Cancel'}));
  await waitFor(()=>expect(dialog).not.toBeInTheDocument());
  expect(state.rpc.mock.calls.some(call=>call[0]==='transition_review_results_for_actor')).toBe(false);
  expect(screen.getByLabelText('Select SYN-1 / Other analyte')).toBeChecked();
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
 it('allows selection only for the assigned department in a three-department review',async()=>{
  state.actor='supervisor';state.role='lab_supervisor';
  const wet=row('wet','Wet analyte',2,false,'pending_review'),metal=row('metal','Metal',3,false,'pending_review'),micro=row('micro','Microbial count',4,false,'pending_review');
  metal.parameter_config.parameter.department_id='instrumentation';metal.parameter_config.parameter.lab_section='instrumentation';
  micro.parameter_config.parameter.department_id='microbiology';micro.parameter_config.parameter.lab_section='microbiology';
  state.rows=[wet,metal,micro];
  mount();await project();
  fireEvent.click(await screen.findByRole('button',{name:'Select eligible (1)'}));
  expect(screen.getByLabelText('Select SYN-1 / Wet analyte')).toBeChecked();
  for(const label of ['Select SYN-1 / Metal','Select SYN-1 / Microbial count']){
    const cell=screen.queryByLabelText(label);if(cell)expect(cell).toBeDisabled();
  }
  expect(state.rpc).not.toHaveBeenCalled();
 });
 it('does not give an administrator-only account analytical approval controls',async()=>{
  state.actor='admin';state.role='admin';state.rows=[row('waiting','Waiting result',2,false,'pending_review')];
  mount();await project();
  expect(await screen.findByText(/Read-only review stage/)).toBeInTheDocument();
  expect(screen.queryByRole('button',{name:'Approve Selected for QA'})).not.toBeInTheDocument();
  expect(screen.queryByRole('button',{name:'Reject Selected'})).not.toBeInTheDocument();
  expect(state.rpc).not.toHaveBeenCalled();
 });
 it('allows a combined supervisor and QA identity to approve only another reviewer’s result',async()=>{
  state.actor='combined';state.role='lab_supervisor';state.additionalRoles=['qa_officer'];
  const own=row('own','Own review',2,false,'reviewed');own.reviewed_by='combined';
  const independent=row('independent','Independent review',3,false,'reviewed');
  state.rows=[own,independent];
  mount();await project();
  const tab=await screen.findByRole('tab',{name:'Reviewed (QA Pending)'});
  fireEvent.mouseDown(tab,{button:0,ctrlKey:false});fireEvent.click(tab);
  fireEvent.click(await screen.findByRole('button',{name:'Select eligible (1)'}));
  expect(screen.getByLabelText('Select SYN-1 / Independent review')).toBeChecked();
  const ownCell=screen.queryByLabelText('Select SYN-1 / Own review');if(ownCell)expect(ownCell).toBeDisabled();
  fireEvent.click(screen.getByRole('button',{name:'Final Approve Selected'}));
  fireEvent.click(await screen.findByRole('button',{name:'Confirm approval'}));
  await waitFor(()=>expect(state.rpc.mock.calls[0]?.[1]).toMatchObject({_expected_actor:'combined',_stage:'reviewed',_items:[{id:'independent',expectedUpdatedAt:updated}]}));
 });
 it('allows an independent QA-only user to authorize reviewed results without supervisor rights',async()=>{
  mount();await project();
  fireEvent.click(await screen.findByRole('button',{name:'Select eligible (1)'}));
  fireEvent.click(screen.getByRole('button',{name:'Final Approve Selected'}));
  fireEvent.click(await screen.findByRole('button',{name:'Confirm approval'}));
  await waitFor(()=>expect(state.rpc).toHaveBeenCalledWith('approve_confirmed_review_for_actor',{
   _expected_actor:'qa',_expected_lab:'lab',_project_id:'project',_stage:'reviewed',_items:[{id:'pending',expectedUpdatedAt:updated}],
   _snapshot:{samples:state.samples.map(({id,status,matrix})=>({id,status,matrix})),
     results:state.rows.map(r=>({id:r.id,sample_id:r.sample_id,updated_at:r.updated_at,status:r.status,
       entered_value:r.entered_value,entered_by:r.entered_by,reviewed_by:r.reviewed_by,
       parameter_config_id:(r.parameter_config as {id:string}).id})),
     evidence:state.rows.filter(r=>r.id==='pending').map(evidenceFor)},
  }));
 });
 it('requires renewed confirmation on the server conflict without falling back to the old approval route',async()=>{
  state.rpc.mockResolvedValue({data:null,error:{code:'PT409',message:'Review confirmation expired'}});
  mount();await project();
  fireEvent.click(await screen.findByRole('button',{name:'Select eligible (1)'}));
  fireEvent.click(screen.getByRole('button',{name:'Final Approve Selected'}));
  fireEvent.click(await screen.findByRole('button',{name:'Confirm approval'}));
  await waitFor(()=>expect(toast.error).toHaveBeenCalledWith('Review data changed or could not be refreshed. Review the current results and confirm approval again.'));
  expect(state.rpc).toHaveBeenCalledTimes(1);
  expect(state.rpc.mock.calls[0][0]).toBe('approve_confirmed_review_for_actor');
  await waitFor(()=>expect(screen.queryByRole('button',{name:'Confirm approval'})).not.toBeInTheDocument());
 });
 it('explains a server-blocked late warning without retrying approval',async()=>{
  state.rpc.mockResolvedValue({data:null,error:{code:'23514',message:'Unexplained recorded warnings require QA disposition before approval'}});
  mount();await project();
  fireEvent.click(await screen.findByRole('button',{name:'Select eligible (1)'}));
  fireEvent.click(screen.getByRole('button',{name:'Final Approve Selected'}));
  fireEvent.click(await screen.findByRole('button',{name:'Confirm approval'}));
  await waitFor(()=>expect(toast.error).toHaveBeenCalledWith('A recorded warning was not explained at submission. Acknowledge it with a reason in Validations or return the result for correction, then review and confirm again.'));
  expect(state.rpc).toHaveBeenCalledTimes(1);
  expect(state.rpc.mock.calls[0][0]).toBe('approve_confirmed_review_for_actor');
  await waitFor(()=>expect(screen.queryByRole('button',{name:'Confirm approval'})).not.toBeInTheDocument());
 });
 it('explains an authoritative configured QC block and does not retry',async()=>{
  state.rpc.mockResolvedValue({data:null,error:{code:'23514',message:'Configured QC failure blocks batch approval'}});
  mount();await project();
  fireEvent.click(await screen.findByRole('button',{name:'Select eligible (1)'}));
  fireEvent.click(screen.getByRole('button',{name:'Final Approve Selected'}));
  fireEvent.click(await screen.findByRole('button',{name:'Confirm approval'}));
  await waitFor(()=>expect(toast.error).toHaveBeenCalledWith('Configured QC has failed for this analytical batch. Review the blank, duplicate or spike evidence and resolve the failure before confirming approval again.'));
  expect(state.rpc).toHaveBeenCalledTimes(1);
  await waitFor(()=>expect(screen.queryByRole('button',{name:'Confirm approval'})).not.toBeInTheDocument());
 });
 it('requires renewed confirmation when an unselected result changes after the completeness preview',async()=>{
  mount();await project();
  fireEvent.click(await screen.findByRole('button',{name:'Select eligible (1)'}));
  fireEvent.click(screen.getByRole('button',{name:'Final Approve Selected'}));
  const confirm=await screen.findByRole('button',{name:'Confirm approval'});
  state.rows=state.rows.map(r=>r.id==='measured'?{...r,updated_at:'2026-12-12T11:00:00Z'}:r);
  fireEvent.click(confirm);
  await waitFor(()=>expect(state.evidenceRpc.mock.calls.length).toBeGreaterThanOrEqual(2));
  await waitFor(()=>expect(toast.error).toHaveBeenCalledWith('Review data changed or could not be refreshed. Review the current results and confirm approval again.'));
  expect(state.rpc).not.toHaveBeenCalled();
 });
 it('refuses approval if the project gains a sample after confirmation is shown',async()=>{
  mount();await project();
  fireEvent.click(await screen.findByRole('button',{name:'Select eligible (1)'}));
  fireEvent.click(screen.getByRole('button',{name:'Final Approve Selected'}));
  const confirm=await screen.findByRole('button',{name:'Confirm approval'});
  state.samples=[...state.samples,{id:'new-sample',sample_id:'SYN-2',matrix:'surface_water',status:'received'}];
  fireEvent.click(confirm);
  await waitFor(()=>expect(state.evidenceRpc.mock.calls.length).toBeGreaterThanOrEqual(2));
  await waitFor(()=>expect(toast.error).toHaveBeenCalledWith('Review data changed or could not be refreshed. Review the current results and confirm approval again.'));
  expect(state.rpc).not.toHaveBeenCalled();
 });
 it('requires new confirmation when selected recorded evidence changes without an analytical revision change',async()=>{
  mount();await project();
  fireEvent.click(await screen.findByRole('button',{name:'Select eligible (1)'}));
  fireEvent.click(screen.getByRole('button',{name:'Final Approve Selected'}));
  const confirm=await screen.findByRole('button',{name:'Confirm approval'});
  state.evidenceRpc.mockImplementation(async(_name:string,args:{_result_ids:string[]})=>({
    data:state.rows.filter(r=>args._result_ids.includes(String(r.id))).map(r=>{
      const e=evidenceFor(r);
      return r.id==='pending'?{...e,flags:e.flags.map(flag=>({...flag,resolved:true,reason:'Recorded QA acknowledgement'}))}:e;
    }),error:null,
  }));
  fireEvent.click(confirm);
  await waitFor(()=>expect(toast.error).toHaveBeenCalledWith('Review data changed or could not be refreshed. Review the current results and confirm approval again.'));
  expect(state.rpc).not.toHaveBeenCalled();
 });
 it('refuses approval when fresh review evidence cannot be retrieved',async()=>{
  mount();await project();
  fireEvent.click(await screen.findByRole('button',{name:'Select eligible (1)'}));
  fireEvent.click(screen.getByRole('button',{name:'Final Approve Selected'}));
  const confirm=await screen.findByRole('button',{name:'Confirm approval'});
  state.evidenceRpc.mockResolvedValue({data:[],error:null});
  fireEvent.click(confirm);
  await waitFor(()=>expect(state.evidenceRpc.mock.calls.length).toBeGreaterThanOrEqual(2));
  await waitFor(()=>expect(toast.error).toHaveBeenCalledWith('Review data changed or could not be refreshed. Review the current results and confirm approval again.'));
  expect(state.rpc).not.toHaveBeenCalled();
 });
 it('serializes rapid correction confirmations before the mutation state renders',async()=>{
  let resolve!: (v:{data:null;error:null})=>void;
  state.rpc.mockReturnValue(new Promise(r=>{resolve=r;}));
  mount();await project();
  fireEvent.change(await screen.findByLabelText('Approved result'),{target:{value:'measured'}});
  fireEvent.change(screen.getByLabelText('Reason for correction (required)'),{target:{value:'Synthetic correction'}});
  fireEvent.click(screen.getByRole('button',{name:'Return approval for correction'}));
  const button=await screen.findByRole('button',{name:'Confirm return'});
  act(()=>{button.click();button.click();});
  await waitFor(()=>expect(state.rpc).toHaveBeenCalledTimes(1));
  await act(async()=>{resolve({data:null,error:null});});
  await waitFor(()=>expect(screen.queryByLabelText('Reason for correction (required)')).not.toBeInTheDocument());
 });
 it('discards the previous account selection and reason on identity change',async()=>{
  const view=mount();await project();
  fireEvent.change(await screen.findByLabelText('Approved result'),{target:{value:'measured'}});
  fireEvent.change(screen.getByLabelText('Reason for correction (required)'),{target:{value:'Previous user reason'}});
  fireEvent.click(screen.getByRole('button',{name:'Return approval for correction'}));
  expect(await screen.findByRole('alertdialog')).toBeInTheDocument();
  state.actor='other-qa';view.refresh();
  expect(screen.queryByRole('button',{name:'Confirm return'})).not.toBeInTheDocument();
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
