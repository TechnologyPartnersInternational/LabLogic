import {afterEach,beforeEach,describe,expect,it,vi} from 'vitest';
import {cleanup,fireEvent,render,screen,waitFor,within} from '@testing-library/react';
import ExcelJS from 'exceljs';
import {BulkUploadDialog} from './BulkUploadDialog';
import {bulkScopeRows,BULK_SCOPE_SHEET,BULK_ID_HEADERS} from '@/lib/bulkTemplate';
import {bulkColumnHeader} from '@/lib/bulkColumns';
const state=vi.hoisted(()=>({status:'draft',version:'v1',actor:'analyst',owner:'analyst',save:vi.fn()}));
const parameter={id:'p',name:'Calcium',abbreviation:'Ca',department_id:'dept',analyte_group:'Physico-Chemical',lab_section:'wet_chemistry',result_type:'numeric'};
const method={code:'HARD-M',name:'Measured calcium'};
const config={id:'config',updated_at:'config-v1',parameter_id:'p',matrix:'surface_water',method_id:'m',canonical_unit:'mg/L',allowed_units:null,mdl:0.1,loq:0.5,min_value:0,max_value:100,decimal_places:2,significant_figures:null,report_below_mdl_as:'ND',report_below_loq_as:'<LOQ',loq_reporting_reference:null,parameter,method};
const sample={id:'sample-record',sample_id:'S-01',field_id:'F-01',matrix:'surface_water',depth:'2 m'};
vi.mock('@/hooks/useAuth',()=>({useAuth:()=>({user:{id:state.actor},profile:{id:state.actor,organization_id:'lab'},roles:[{role:'wet_chemistry_analyst',department_id:'dept',lab_section:null}],loading:false})}));
vi.mock('@/hooks/useSamples',()=>({useSamplesByProject:()=>({data:[sample],isError:false})}));
vi.mock('@/hooks/useParameterConfigs',()=>({useParameterConfigs:()=>({data:[config],isError:false})}));
vi.mock('@/hooks/useResults',()=>({useResultsByProject:()=>({data:[{id:'result',sample_id:sample.id,parameter_config_id:config.id,parameter_config:config,status:state.status,updated_at:state.version,entered_by:state.owner,entered_value:'3',entered_unit:'mg/L',canonical_value:3,is_calculated:false}],isError:false}),useSaveDraftResults:()=>({mutateAsync:state.save})}));
vi.mock('sonner',()=>({toast:{error:vi.fn(),success:vi.fn(),warning:vi.fn()}}));
const component=()=> <BulkUploadDialog projectId="project" projectCode="P-01" departmentId="dept" labSection="wet_chemistry" labLabel="Wet chemistry" analyteGroups={['Physico-Chemical']}/>;
const input=()=>screen.getByLabelText('Completed bulk results workbook');
const save=()=>screen.getByRole('button',{name:'Upload Results'});
const explain=()=>fireEvent.change(screen.getByLabelText('Reason for changing saved results'),{target:{value:'Verified transcription correction'}});
const revision=JSON.stringify([config.updated_at,config.parameter_id,config.matrix,config.method_id,config.canonical_unit,config.allowed_units,config.mdl,config.loq,config.min_value,config.max_value,config.decimal_places,config.significant_figures,config.report_below_mdl_as,config.report_below_loq_as,config.loq_reporting_reference,parameter.result_type,parameter.abbreviation,parameter.name,parameter.department_id,parameter.analyte_group,parameter.lab_section,method.code,method.name]);
async function workbook(value:ExcelJS.CellValue,identity=[sample.sample_id,sample.field_id,sample.matrix,sample.depth,sample.id],project='project',configRevision=revision){
  const book=new ExcelJS.Workbook();
  const sheet=book.addWorksheet('Results');
  sheet.addRow([...BULK_ID_HEADERS,bulkColumnHeader(config)]);
  sheet.addRow(['','','','','','(mg/L)']);
  sheet.addRow([...identity,value]);
  bulkScopeRows('lab',project,'department:dept',[{id:config.id,revision:configRevision}]).forEach(row=>{
    // The same scope sheet is written by the real template generator.
    const scope=book.getWorksheet(BULK_SCOPE_SHEET)??book.addWorksheet(BULK_SCOPE_SHEET);
    scope.addRow(row);
  });
  const bytes=Uint8Array.from(new Uint8Array(await book.xlsx.writeBuffer()));
  const file=new File([bytes], 'results.xlsx',{type:'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'});
  Object.defineProperty(file,'arrayBuffer',{value:async()=>bytes.buffer});
  return file;
}
async function upload(file:File){fireEvent.change(input(),{target:{files:[file]}});}
function mount(){const view=render(component());fireEvent.click(screen.getByRole('button',{name:'Bulk Upload'}));return view;}
beforeEach(()=>{state.status='draft';state.version='v1';state.actor='analyst';state.owner='analyst';state.save.mockReset().mockResolvedValue(1);});
afterEach(cleanup);
describe('real XLSX bulk import with revision-bound preview (#28)',()=>{
  it('shows prior and proposed values, preserves non-detect and sends exactly the previewed atomic patch',async()=>{
    mount();await upload(await workbook('ND'));
    const preview=await screen.findByRole('table',{name:'Bulk import preview'});
    expect(within(preview).getByText('3 mg/L')).toBeInTheDocument();
    expect(within(preview).getByText('ND mg/L')).toBeInTheDocument();
    expect(within(preview).getByText('— / ND')).toBeInTheDocument();
    expect(save()).toBeDisabled();explain();
    fireEvent.click(save());
    await waitFor(()=>expect(state.save).toHaveBeenCalledWith([{id:'result',expectedUpdatedAt:'v1',entered_value:'ND',entered_unit:'mg/L',canonical_value:null,canonical_unit:'mg/L',qualifier:'ND',is_below_mdl:true,draft_edit_reason:'Verified transcription correction'}]));
    expect(state.save).toHaveBeenCalledTimes(1);
  });
  it('round-trips the actual generated template with a measured value',async()=>{
    mount();
    const originalCreate=Object.getOwnPropertyDescriptor(URL,'createObjectURL');
    const originalRevoke=Object.getOwnPropertyDescriptor(URL,'revokeObjectURL');
    const create=vi.fn((_blob:Blob)=>'blob:synthetic-template');
    const revoke=vi.fn();
    const click=vi.spyOn(HTMLAnchorElement.prototype,'click').mockImplementation(()=>{});
    Object.defineProperty(URL,'createObjectURL',{configurable:true,writable:true,value:create});
    Object.defineProperty(URL,'revokeObjectURL',{configurable:true,writable:true,value:revoke});
    try {
      fireEvent.click(screen.getByRole('button',{name:'Download'}));
      await waitFor(()=>expect(create).toHaveBeenCalledTimes(1));
      expect(click).toHaveBeenCalledTimes(1);
      expect(revoke).toHaveBeenCalledWith('blob:synthetic-template');
      const bytes=await new Promise<ArrayBuffer>((resolve,reject)=>{
        const reader=new FileReader();
        reader.onload=()=>typeof reader.result==='string'||reader.result==null?reject(new Error('Expected workbook bytes')):resolve(reader.result);
        reader.onerror=()=>reject(reader.error);
        reader.readAsArrayBuffer(create.mock.calls[0][0]);
      });
      const book=new ExcelJS.Workbook();
      await book.xlsx.load(bytes);
      expect(book.getWorksheet(BULK_SCOPE_SHEET)).toBeDefined();
      const sheet=book.getWorksheet('Results')!;
      expect(sheet.getCell('E3').value).toBe(sample.id);
      expect(sheet.getCell('F1').value).toBe(bulkColumnHeader(config));
      sheet.getCell('F3').value=25;
      const completed=Uint8Array.from(new Uint8Array(await book.xlsx.writeBuffer()));
      const file=new File([completed],'completed.xlsx',{type:'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'});
      Object.defineProperty(file,'arrayBuffer',{value:async()=>completed.buffer});
      await upload(file);
      const preview=await screen.findByRole('table',{name:'Bulk import preview'});
      expect(within(preview).getByText('25 mg/L')).toBeInTheDocument();
      explain();fireEvent.click(save());
      await waitFor(()=>expect(state.save).toHaveBeenCalledWith([{id:'result',expectedUpdatedAt:'v1',entered_value:'25',entered_unit:'mg/L',canonical_value:25,canonical_unit:'mg/L',qualifier:null,is_below_mdl:false,draft_edit_reason:'Verified transcription correction'}]));
    } finally {
      click.mockRestore();
      if(originalCreate)Object.defineProperty(URL,'createObjectURL',originalCreate);else Reflect.deleteProperty(URL,'createObjectURL');
      if(originalRevoke)Object.defineProperty(URL,'revokeObjectURL',originalRevoke);else Reflect.deleteProperty(URL,'revokeObjectURL');
    }
  });
  it('prevents saving when the result revision changes after preview',async()=>{
    const view=mount();await upload(await workbook(25));
    await screen.findByRole('table',{name:'Bulk import preview'});
    explain();state.version='v2';view.rerender(component());fireEvent.click(save());
    await screen.findByText(/result changed or is no longer editable/);
    expect(state.save).not.toHaveBeenCalled();
    expect(save()).toBeDisabled();
  });
  it.each(['pending_review','approved'])('refuses a %s row rather than mutating it',async(status)=>{
    state.status=status;mount();await upload(await workbook(25));
    await screen.findByText(/result is missing, locked, calculated/);
    expect(save()).toBeDisabled();
    expect(state.save).not.toHaveBeenCalled();
  });
  it('refuses a filled draft belonging to another analyst',async()=>{
    state.owner='other';mount();await upload(await workbook(25));
    await screen.findByText(/assigned to another analyst/);
    expect(save()).toBeDisabled();
    expect(state.save).not.toHaveBeenCalled();
  });
  it.each(['bad text','N/A',' '])('reports invalid numeric cells including %s instead of dropping or clearing them',async(value)=>{
    mount();await upload(await workbook(value));
    await screen.findByText(/Row 3, Ca/);
    expect(save()).toBeDisabled();
    expect(state.save).not.toHaveBeenCalled();
  });
  it('refuses an unknown sample and a wrong matrix, with the original Excel row number',async()=>{
    mount();await upload(await workbook(25,['S-01','F-01','surface_water','2 m','other-sample']));
    await screen.findByText(/Row 3: sample record ID/);
    await upload(await workbook(25,['S-01','F-01','soil','2 m','sample-record']));
    await screen.findByText(/Row 3: sample record ID/);
    expect(save()).toBeDisabled();
  });
  it('retains an uncertain upload and blocks blind resubmission',async()=>{
    state.save.mockRejectedValueOnce(new Error('lost response'));
    mount();await upload(await workbook(25));await screen.findByRole('table',{name:'Bulk import preview'});
    explain();fireEvent.click(save());await screen.findByText('Save outcome not confirmed');
    expect(save()).toBeDisabled();expect(input()).toBeDisabled();
    expect(state.save).toHaveBeenCalledTimes(1);
  });
  it('refuses a workbook prepared under a different qualified-LOQ policy before offering save',async()=>{
    const stale=JSON.parse(revision) as unknown[];
    stale[13]='qualified_value';
    stale[14]='Synthetic previous SOP';
    mount();await upload(await workbook(25,undefined,'project',JSON.stringify(stale)));
    await screen.findByText(/parameter settings changed/);
    expect(save()).toBeDisabled();
    expect(state.save).not.toHaveBeenCalled();
  });
  it('refuses another project workbook and oversized files before offering save',async()=>{
    mount();await upload(await workbook(25,undefined,'other-project'));
    await screen.findByText(/belongs to another project/);
    const big=new File([new Uint8Array(5*1024*1024+1)],'large.xlsx',{type:'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'});
    await upload(big);await screen.findByText(/limit is 5 MB/);
    expect(save()).toBeDisabled();
    expect(state.save).not.toHaveBeenCalled();
  });
});
