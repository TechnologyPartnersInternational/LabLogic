import {afterEach,beforeEach,describe,expect,it,vi} from 'vitest';
import {act,cleanup,fireEvent,render,screen,waitFor,within} from '@testing-library/react';
import {ResultsEntryGrid} from './ResultsEntryGrid';
import {UNCONFIRMED_DRAFT_SAVE} from '@/lib/draftSaveError';

const state=vi.hoisted(()=>({
  save:vi.fn(),errorToast:vi.fn(),successToast:vi.fn(),activity:vi.fn(),
  owner:'analyst',value:'3' as string|null,canonical:3 as number|null,
  role:'wet_chemistry_analyst',department:'dept',version:'v1',configVersion:'c1',
  qualifier:null as string|null,belowMdl:false,
  unavailable:false,group:'Physico-Chemical',status:'draft',resultType:'numeric',allowedUnits:[] as string[],reportBelowLoq:'<LOQ',loqReference:null as string|null,
}));
const sample={id:'sample',sample_id:'S-01',field_id:'F-01',matrix:'surface_water',depth:'2 m',location:null,collection_date:'2026-12-01'};
const config=()=>({
  id:'config',updated_at:state.configVersion,parameter_id:'p',matrix:'surface_water',method_id:'m',
  canonical_unit:'mg/L',allowed_units:state.allowedUnits,mdl:0.1,loq:0.5,min_value:0,max_value:100,decimal_places:2,report_below_mdl_as:'ND',report_below_loq_as:state.reportBelowLoq,loq_reporting_reference:state.loqReference,
  parameter:{id:'p',name:'Calcium',abbreviation:'Ca',department_id:'dept',analyte_group:state.group,lab_section:'wet_chemistry',result_type:state.resultType},
  method:{code:'MEASURED',name:'Measured calcium'},
});
vi.mock('@/hooks/useAuth',()=>({useAuth:()=>({user:{id:'analyst'},profile:{id:'analyst',organization_id:'lab'},roles:[{role:state.role,department_id:state.department,lab_section:null}],loading:false})}));
vi.mock('@/hooks/useSamples',()=>({useSamplesByProject:()=>({data:[sample],isError:state.unavailable,isLoading:false,refetch:vi.fn()})}));
vi.mock('@/hooks/useParameterConfigs',()=>({useParameterConfigs:()=>({data:[config()],isError:false,isLoading:false,refetch:vi.fn()})}));
vi.mock('@/hooks/useResults',()=>({
  useResultsByProject:()=>({data:[{id:'result',sample_id:sample.id,parameter_config_id:'config',parameter_config:config(),status:state.status,updated_at:state.version,entered_by:state.owner,entered_value:state.value,entered_unit:'mg/L',canonical_value:state.canonical,qualifier:state.qualifier,is_below_mdl:state.belowMdl,is_calculated:false}],isError:false,isLoading:false,refetch:vi.fn()}),
  useSaveDraftResults:()=>({mutateAsync:state.save,isPending:false}),
}));
vi.mock('@/hooks/useScientificValidation',()=>({useScientificValidation:()=>({validations:[],warningCount:0,readiness:'ready'})}));
vi.mock('@/hooks/useLabCalculations',()=>({useLabCalculations:()=>({calculatedValues:[],calculatedBySample:new Map(),skippedBySample:new Map(),readiness:'ready'})}));
vi.mock('./ScientificValidationPanel',()=>({ScientificValidationPanel:()=>null}));
vi.mock('./CalculatedResultsPanel',()=>({CalculatedResultsPanel:()=>null}));
vi.mock('./RejectedResultsAlert',()=>({RejectedResultsAlert:()=>null}));
vi.mock('./ResultFeedbackHistory',()=>({ResultFeedbackHistory:()=>null}));
vi.mock('./PersistHardnessPanel',()=>({PersistHardnessPanel:()=>null,isHardnessTarget:()=>false,isReservedCalculationTarget:()=>false}));
vi.mock('sonner',()=>({toast:{error:state.errorToast,success:state.successToast,info:vi.fn()}}));

const component=(group='Physico-Chemical')=><ResultsEntryGrid projectId="project" departmentId="dept" labSection="wet_chemistry" analyteGroups={[group]} onActivityChange={state.activity}/>;
const cell=()=>screen.getByRole('textbox',{name:'S-01 / Ca'});
const quantitationCell=()=>within(cell().closest('td')!);
const save=()=>screen.getByRole('button',{name:'Save All'});
const explain=()=>fireEvent.change(screen.getByLabelText('Reason for changing saved results'),{target:{value:'Verified transcription correction'}});
beforeEach(()=>{
  state.owner='analyst';state.value='3';state.canonical=3;state.role='wet_chemistry_analyst';state.department='dept';
  state.version='v1';state.configVersion='c1';state.qualifier=null;state.belowMdl=false;state.unavailable=false;state.group='Physico-Chemical';state.status='draft';state.resultType='numeric';state.allowedUnits=[];state.reportBelowLoq='<LOQ';state.loqReference=null;
  state.save.mockReset().mockResolvedValue(1);state.errorToast.mockReset();state.successToast.mockReset();state.activity.mockReset();
});
afterEach(cleanup);
describe('manual analytical entry transaction (#27)',()=>{
  it('saves a claimed empty placeholder using the exact original revision and configured unit',async()=>{
    state.owner='registrar';state.value=null;state.canonical=null;
    render(component());expect(cell()).toBeEnabled();
    fireEvent.change(cell(),{target:{value:'25.00'}});
    fireEvent.click(save());
    await waitFor(()=>expect(state.save).toHaveBeenCalledWith([{
      id:'result',expectedUpdatedAt:'v1',entered_value:'25.00',entered_unit:'mg/L',canonical_unit:'mg/L',
      canonical_value:25,qualifier:null,is_below_mdl:false,analyst_notes:undefined,
    }]));
    await waitFor(()=>expect(state.successToast).toHaveBeenCalledWith('1 result(s) saved'));
  });
  it('previews documented below-LOQ estimates but saves the unrounded measured value (#25)',async()=>{
    state.value=null;state.canonical=null;state.reportBelowLoq='qualified_value';state.loqReference='Synthetic SOP v1';
    render(component());
    fireEvent.change(cell(),{target:{value:'0.23456'}});
    expect(cell()).toHaveValue('0.23456');
    expect(quantitationCell().getByText('Report preview: 0.23 (estimated, below LOQ) mg/L')).toBeInTheDocument();
    expect(quantitationCell().getByText('Below LOQ')).toBeInTheDocument();
    fireEvent.click(save());
    await waitFor(()=>expect(state.save).toHaveBeenCalledWith([expect.objectContaining({entered_value:'0.23456',canonical_value:0.23456,qualifier:'below_loq',is_below_mdl:false})]));
  });
  it('selects an approved alternate unit without reinterpreting the saved number (#19 CFG-10)',async()=>{
    state.allowedUnits=['ug/L','mg/kg'];
    render(component());
    const unit=screen.getByRole('combobox',{name:'Entry unit for S-01 / Ca'});
    expect(within(unit).getByRole('option',{name:'ug/L'})).toBeInTheDocument();
    expect(within(unit).queryByRole('option',{name:'mg/kg'})).not.toBeInTheDocument();
    fireEvent.change(unit,{target:{value:'ug/L'}});
    expect(cell()).toHaveValue('');
    expect(save()).toBeDisabled();
    fireEvent.change(cell(),{target:{value:'1234.56'}});
    expect(quantitationCell().getByText('Report preview: 1.23 mg/L')).toBeInTheDocument();
    expect(save()).toBeDisabled();
    explain();
    fireEvent.click(save());
    await waitFor(()=>expect(state.save).toHaveBeenCalledWith([expect.objectContaining({
      id:'result',expectedUpdatedAt:'v1',entered_value:'1234.56',entered_unit:'ug/L',canonical_unit:'mg/L',
      canonical_value:1.23456,qualifier:null,is_below_mdl:false,draft_edit_reason:'Verified transcription correction'
    })]));
  });
  it('saves analysis details with the same measured draft revision (#26)',async()=>{
    render(component());
    fireEvent.click(screen.getByRole('button',{name:'Analysis details for S-01 / Ca'}));
    fireEvent.change(screen.getByLabelText('Analysis date'),{target:{value:'2026-12-02'}});
    fireEvent.change(screen.getByLabelText('Batch ID'),{target:{value:'B-01'}});
    fireEvent.change(screen.getByLabelText('Instrument ID'),{target:{value:'I-01'}});
    fireEvent.click(save());
    await waitFor(()=>expect(state.save).toHaveBeenCalledWith([{
      id:'result',expectedUpdatedAt:'v1',analysis_date:'2026-12-02',batch_id:'B-01',instrument_id:'I-01',
    }]));
  });
  it('keeps another analyst’s filled draft read-only, including for admin and QA',()=>{
    state.owner='other';const view=render(component());expect(cell()).toBeDisabled();
    state.owner='analyst';state.role='admin';view.rerender(component());expect(cell()).toBeDisabled();
    state.role='qa_officer';view.rerender(component());expect(cell()).toBeDisabled();
    expect(state.save).not.toHaveBeenCalled();
  });
  it.each(['result','configuration'])('retains a local edit and refuses to submit after %s revision drift',kind=>{
    const view=render(component());fireEvent.change(cell(),{target:{value:'25'}});
    expect(save()).toBeDisabled();explain();
    if(kind==='result')state.version='v2';else state.configVersion='c2';
    view.rerender(component());fireEvent.click(save());
    expect(screen.getByText(/changed since editing began/)).toBeInTheDocument();
    expect(cell()).toHaveValue('25');expect(state.save).not.toHaveBeenCalled();
  });
  it('retains edits through a failed read and a lost save response, never asserts rollback',async()=>{
    const view=render(component());fireEvent.change(cell(),{target:{value:'25'}});
    state.unavailable=true;view.rerender(component());
    expect(screen.getByText('Unsaved edits have been retained.')).toBeInTheDocument();
    state.unavailable=false;view.rerender(component());expect(cell()).toHaveValue('25');
    explain();
    state.save.mockRejectedValue(new Error('raw database or network failure'));
    fireEvent.click(save());
    await waitFor(()=>expect(state.errorToast).toHaveBeenCalledWith(UNCONFIRMED_DRAFT_SAVE));
    expect(cell()).toHaveValue('25');expect(state.successToast).not.toHaveBeenCalled();
    expect(screen.getByText('Save outcome not confirmed')).toBeInTheDocument();
    expect(save()).toBeDisabled();expect(cell()).toBeDisabled();
  });
  it('locks input and Save All while an acknowledgement is outstanding',async()=>{
    let finish:()=>void=()=>{};
    state.save.mockImplementation(()=>new Promise<number>(resolve=>{finish=()=>resolve(1);}));
    render(component());fireEvent.change(cell(),{target:{value:'25'}});explain();fireEvent.click(save());
    await waitFor(()=>expect(save()).toBeDisabled());expect(cell()).toBeDisabled();
    expect(state.activity).toHaveBeenCalledWith({dirty:true,saving:true});
    await act(async()=>finish());
    await waitFor(()=>expect(state.successToast).toHaveBeenCalled());
  });
  it('requires a fresh reason for a saved analytical change and records it with the exact patch',async()=>{
    render(component());fireEvent.change(cell(),{target:{value:'25'}});
    expect(save()).toBeDisabled();
    fireEvent.change(screen.getByLabelText('Reason for changing saved results'),{target:{value:'   '}});
    expect(save()).toBeDisabled();expect(state.save).not.toHaveBeenCalled();
    explain();fireEvent.click(save());
    await waitFor(()=>expect(state.save).toHaveBeenCalledWith([expect.objectContaining({id:'result',expectedUpdatedAt:'v1',entered_value:'25',canonical_value:25,draft_edit_reason:'Verified transcription correction'})]));
  });
  it('previews current quantitation rather than reusing the saved qualifier (#19, #25)',()=>{
    state.value='0.2';state.canonical=0.2;state.qualifier='below_loq';
    render(component());expect(quantitationCell().getByText('Below LOQ')).toBeInTheDocument();
    fireEvent.change(cell(),{target:{value:'0.05'}});
    expect(quantitationCell().queryByText('Below LOQ')).not.toBeInTheDocument();
    expect(quantitationCell().getByText('Below MDL')).toBeInTheDocument();
    expect(cell()).toHaveAccessibleDescription('Below MDL');
    fireEvent.change(cell(),{target:{value:'1.23456'}});
    expect(quantitationCell().queryByText('Below MDL')).not.toBeInTheDocument();
    expect(quantitationCell().queryByText('Below LOQ')).not.toBeInTheDocument();
    expect(state.save).not.toHaveBeenCalled();
    fireEvent.change(cell(),{target:{value:'ND'}});
    expect(quantitationCell().getByText('Below MDL')).toBeInTheDocument();
    fireEvent.change(cell(),{target:{value:''}});
    expect(quantitationCell().queryByText('Below MDL')).not.toBeInTheDocument();
    expect(quantitationCell().queryByText('Below LOQ')).not.toBeInTheDocument();
  });
  it.each([['101','Result exceeds the configured maximum.'],['-1','Result is below the configured minimum.'],['12,5','Enter a complete number']])('flags invalid or out-of-range edits before save (#19, #25): %s',(value,message)=>{
    render(component());fireEvent.change(cell(),{target:{value}});
    expect(cell()).toHaveAttribute('aria-invalid','true');
    expect(cell()).toHaveAccessibleDescription(expect.stringContaining(message));
    fireEvent.click(save());expect(state.save).not.toHaveBeenCalled();
    expect(cell()).toHaveValue(value);
    fireEvent.change(cell(),{target:{value:'1.2'}});
    expect(cell()).not.toHaveAttribute('aria-invalid');
  });
  it.each([
    ['presence_absence','Present / Absent','Present',null,'present','Qualitative · Present or Absent'],
    ['presence_absence','Present / Absent','Absent',null,'absent','Qualitative · Present or Absent'],
    ['cfu','Count / ND / TNTC / Nil','7.50x10^1',75,null,'Colony count (CFU)'],
    ['cfu','Count / ND / TNTC / Nil','Nil',null,'Nil','Colony count (CFU)'],
    ['mpn','Count / ND / TNTC / Nil','TNTC',null,'TNTC','Most probable number (MPN)'],
  ] as const)('uses the configured %s entry type and preserves the measured evidence (#25)',async(type,placeholder,raw,number,qualifier,hint)=>{
    state.resultType=type;state.value=null;state.canonical=null;
    render(component());
    expect(cell()).toHaveAttribute('placeholder',placeholder);
    expect(screen.getByText(hint)).toBeInTheDocument();
    fireEvent.change(cell(),{target:{value:type==='presence_absence'?'Nil':'-5'}});
    expect(cell()).toHaveAttribute('aria-invalid','true');
    fireEvent.click(save());expect(state.save).not.toHaveBeenCalled();
    fireEvent.change(cell(),{target:{value:raw}});
    expect(cell()).not.toHaveAttribute('aria-invalid');
    fireEvent.click(save());
    await waitFor(()=>expect(state.save).toHaveBeenCalledWith([expect.objectContaining({
      id:'result',expectedUpdatedAt:'v1',entered_value:raw,canonical_value:number,
      qualifier,is_below_mdl:false,entered_unit:'mg/L',canonical_unit:'mg/L',
    })]));
  });
  it('renders the Other tab for a parameter with no configured analyte group',()=>{
    state.group='';render(component('Other'));expect(cell()).toBeEnabled();
  });
});
