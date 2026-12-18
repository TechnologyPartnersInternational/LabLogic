import {act,cleanup,fireEvent,render,screen,waitFor} from '@testing-library/react';
import {afterEach,beforeEach,describe,expect,it,vi} from 'vitest';
import {COAExportDialog} from './COAExportDialog';
import {buildCOAWorkbook} from '@/lib/coaExcelBuilder';

const state=vi.hoisted(()=>{
  const roles=[{role:'lab_supervisor',department_id:'wet',lab_section:'wet_chemistry'}];
  const organization={id:'lab',name:'Synthetic Laboratory',logo_url:null,accreditation:null};
  const sample={id:'sample',sample_id:'SYN-1',field_id:'F1',matrix:'surface_water',depth:null};
  const result={id:'result',sample_id:'sample',sample_name:'SYN-1',matrix:'surface_water',parameter_abbr:'Ca',
    parameter_name:'Calcium',lab_section:'wet_chemistry',canonical_unit:'mg/L',
    mdl:0.1,loq:0.5,method_code:'SYN',report_value:'40',approval_metadata_source:'snapshot'};
  const report={project:{id:'project',code:'SYN',results_issued_date:null},samples:[sample],
    results:[result],summary:{allApproved:true,totalSamples:1,approvedResults:1,pendingResults:0,legacyWorkingCopy:false}};
  return {roles,organization,report,auth:{user:{id:'reader'},profile:{id:'reader',organization_id:'lab'},
    roles,loading:false,isAdmin:false,isLabSupervisor:true,isQaOfficer:false},
    grants:[...roles],refetch:vi.fn(),settings:vi.fn(),getUser:vi.fn(),from:vi.fn(),writeBuffer:vi.fn(),notify:vi.fn()};
});
vi.mock('@/hooks/useAuth',()=>({useAuth:()=>state.auth}));
vi.mock('@/hooks/useOrganization',()=>({useOrganization:()=>({organization:state.organization})}));
vi.mock('@/hooks/useReportData',()=>({useProjectReportData:()=>({data:state.report,isLoading:false,isFetching:false,error:null,refetch:state.refetch})}));
vi.mock('@/hooks/useLabSettings',()=>({useLabSettings:()=>({refetch:state.settings})}));
vi.mock('@/lib/coaExcelBuilder',()=>({buildCOAWorkbook:vi.fn(async()=>({xlsx:{writeBuffer:state.writeBuffer}}))}));
vi.mock('@/lib/coaPdfBuilder',()=>({buildCOAPdf:vi.fn()}));
vi.mock('sonner',()=>({toast:{error:state.notify,success:vi.fn()}}));
vi.mock('@/integrations/supabase/client',()=>({supabase:{auth:{getUser:state.getUser},from:state.from}}));

describe('authenticated analytical working-copy delivery',()=>{
  beforeEach(()=>{
    state.auth={user:{id:'reader'},profile:{id:'reader',organization_id:'lab'},
      roles:[...state.roles],loading:false,isAdmin:false,isLabSupervisor:true,isQaOfficer:false};
    state.grants=[...state.roles];
    state.refetch.mockReset().mockResolvedValue({data:state.report,isError:false});
    state.settings.mockReset().mockResolvedValue({data:{lab_name:'Synthetic Laboratory'},isError:false});
    state.getUser.mockReset().mockResolvedValue({data:{user:{id:'reader'}},error:null});
    state.writeBuffer.mockReset().mockResolvedValue(new ArrayBuffer(8));
    state.notify.mockReset();
    state.from.mockReset().mockImplementation((table:string)=>{
      const query={
        select:()=>query,eq:()=>query,
        single:async()=>({data:table==='profiles'?{organization_id:'lab'}:state.organization,error:null}),
        then:(resolve:(v:unknown)=>unknown)=>Promise.resolve({data:state.grants,count:state.grants.length,error:null}).then(resolve),
      };
      return query;
    });
    vi.stubGlobal('URL',Object.assign(class extends URL {},{
      createObjectURL:vi.fn(()=> 'blob:synthetic'),revokeObjectURL:vi.fn(),
    }));
    vi.spyOn(HTMLAnchorElement.prototype,'click').mockImplementation(()=>{});
  });
  afterEach(()=>{cleanup();vi.restoreAllMocks();vi.unstubAllGlobals()});
  function start(){
    const view=render(<COAExportDialog projectId="project" projectCode="SYN"/>);
    fireEvent.click(screen.getByRole('button',{name:'Export Results'}));
    fireEvent.click(screen.getByRole('button',{name:'Export Report'}));
    return view;
  }
  it('delivers once only after serialization and a second fresh evidence read',async()=>{
    start();
    await waitFor(()=>expect(HTMLAnchorElement.prototype.click).toHaveBeenCalledTimes(1));
    expect(state.refetch).toHaveBeenCalledTimes(2);
    expect(state.getUser).toHaveBeenCalledTimes(2);
    expect(state.writeBuffer).toHaveBeenCalledTimes(1);
  });
  it('uses the current registered laboratory name instead of a legacy alias in exports',async()=>{
    state.settings.mockResolvedValue({data:{lab_name:'Wrong Legacy Name',lab_accreditation:'Old reference'},isError:false});
    start();
    await waitFor(()=>expect(HTMLAnchorElement.prototype.click).toHaveBeenCalledTimes(1));
    expect(buildCOAWorkbook).toHaveBeenLastCalledWith(expect.anything(),expect.objectContaining({labSettings:expect.objectContaining({lab_name:'Synthetic Laboratory'})}));
  });
  it('does not deliver when the approved evidence changes without a count change',async()=>{
    state.refetch.mockResolvedValueOnce({data:state.report,isError:false}).mockResolvedValueOnce({
      data:{...state.report,results:[{...state.report.results[0],report_value:'50'}]},isError:false});
    start();
    await waitFor(()=>expect(state.notify).toHaveBeenCalled());
    expect(HTMLAnchorElement.prototype.click).not.toHaveBeenCalled();
  });
  it('does not deliver when the reporting grant is revoked while Excel is being serialized',async()=>{
    let resolve!: (b:ArrayBuffer)=>void;
    state.writeBuffer.mockReturnValueOnce(new Promise(r=>{resolve=r}));
    start();
    await waitFor(()=>expect(state.writeBuffer).toHaveBeenCalledTimes(1));
    state.grants=[];
    await act(async()=>resolve(new ArrayBuffer(8)));
    await waitFor(()=>expect(state.notify).toHaveBeenCalled());
    expect(HTMLAnchorElement.prototype.click).not.toHaveBeenCalled();
  });
  it('does not deliver bytes from a project that was abandoned and reopened',async()=>{
    let resolve!: (b:ArrayBuffer)=>void;
    state.writeBuffer.mockReturnValueOnce(new Promise(r=>{resolve=r}));
    const view=start();
    await waitFor(()=>expect(state.writeBuffer).toHaveBeenCalledTimes(1));
    view.rerender(<COAExportDialog projectId="other" projectCode="OTHER"/>);
    view.rerender(<COAExportDialog projectId="project" projectCode="SYN"/>);
    await act(async()=>resolve(new ArrayBuffer(8)));
    expect(HTMLAnchorElement.prototype.click).not.toHaveBeenCalled();
  });
  it('allows a clearly labelled historical working copy without enabling a new release',async()=>{
    const original=state.report;
    state.report={...original,summary:{...original.summary,allApproved:false,legacyWorkingCopy:true}};
    state.refetch.mockResolvedValue({data:state.report,isError:false});
    try {
      start();
      expect(screen.getByText('Unverified historical working copy')).toBeInTheDocument();
      await waitFor(()=>expect(HTMLAnchorElement.prototype.click).toHaveBeenCalledTimes(1));
    } finally {state.report=original;}
  });
  it('keeps incomplete new work blocked and refuses a historical copy whose evidence changes',async()=>{
    const original=state.report;
    try {
      state.report={...original,summary:{...original.summary,allApproved:false,legacyWorkingCopy:false}};
      start();
      expect(screen.getByRole('button',{name:'Export Report'})).toBeDisabled();
      expect(state.refetch).not.toHaveBeenCalled();
      cleanup();
      state.report={...original,summary:{...original.summary,allApproved:false,legacyWorkingCopy:true}};
      state.refetch.mockResolvedValueOnce({data:state.report,isError:false}).mockResolvedValueOnce({data:original,isError:false});
      start();
      await waitFor(()=>expect(state.notify).toHaveBeenCalled());
      expect(HTMLAnchorElement.prototype.click).not.toHaveBeenCalled();
    } finally {state.report=original;}
  });
  it('does not expose export to an analyst-only session',()=>{
    state.auth={...state.auth,isLabSupervisor:false,roles:[{role:'wet_chemistry_analyst',department_id:'wet',lab_section:'wet_chemistry'}]};
    render(<COAExportDialog projectId="project" projectCode="SYN"/>);
    expect(screen.queryByRole('button',{name:'Export Results'})).not.toBeInTheDocument();
  });
});
