import { fireEvent, render, screen, within, cleanup, waitFor } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { MemoryRouter, useLocation, useNavigate } from 'react-router-dom';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import Projects from './Projects';
import Samples from './Samples';
import Reports from './Reports';
import DepartmentManagement from './DepartmentManagement';

const fixture = vi.hoisted(() => {
  const projects = [
    { id: 'p1', title: 'Offshore seawater monitoring', code: 'LL-001', status: 'active', client: { name: 'Coastal Energy' }, location: 'Lagos', sample_receipt_date: '2026-12-11', tat: null as string|null },
    { id: 'p2', title: 'Sediment baseline', code: 'LL-002', status: 'completed', client: { name: 'Riverine Ltd' }, location: 'Warri', sample_receipt_date: '2026-12-09', tat: null as string|null },
  ];
  const samples = [
    { id: 's1', project_id: 'p1', project: projects[0], sample_id: 'S-001', field_id: 'ST-01', status: 'received', matrix: 'seawater', sample_type: 'grab', collection_date: '2026-12-11' },
    { id: 's2', project_id: 'p1', project: projects[0], sample_id: 'S-002', field_id: 'ST-02', status: 'released', matrix: 'seawater', sample_type: 'DUP', collection_date: '2026-12-11' },
    { id: 's3', project_id: 'p2', project: projects[1], sample_id: 'S-003', field_id: 'ST-03', status: 'completed', matrix: 'sediment', sample_type: 'grab', collection_date: '2026-12-09' },
  ];
  return { projects, samples, samplesError: false, isAdmin: true, actor: 'admin1', mutateAsync: vi.fn() };
});
vi.mock('@/hooks/useProjects', () => ({
  useProjects: () => ({data:fixture.projects,isLoading:false,isError:false}),
  useDeleteProject: () => ({mutateAsync:fixture.mutateAsync,isPending:false}),
}));
vi.mock('@/hooks/useSamples', () => ({useSamples: () => ({data:fixture.samples,isLoading:false,isError:fixture.samplesError,error:fixture.samplesError ? Error('Failed') : null})}));
vi.mock('@/hooks/useResults', () => ({useResultsBySample: (id:string) => ({data:id==='s1' ? [{entered_value:'7.2',status:'draft'},{entered_value:null,status:'draft'}] : [{entered_value:'8',status:'approved'}],isError:false,isLoading:false})}));
vi.mock('@/components/samples/RegisterSamplesDialog', () => ({RegisterSamplesDialog: ({children}:{children:React.ReactNode})=>children}));
vi.mock('@/components/samples/QcPairDialog', () => ({QcPairDialog:()=> <span>QC pairing</span>}));
vi.mock('@/components/samples/BlankQcDialog', () => ({BlankQcDialog:()=>null}));
vi.mock('@/hooks/useAuth', () => ({useAuth:()=>({isAdmin:fixture.isAdmin,isLabSupervisor:false,isQaOfficer:false,user:{id:fixture.actor},profile:{organization_id:'lab1'},roles:[],loading:false})}));
vi.mock('@/hooks/useReportData', () => ({useReleasableProjects:()=>({data:fixture.projects.map((p,i)=>({...p,completedSamples:i?1:0,totalSamples:1,isReadyForRelease:!!i,isFullyReleased:false})),isLoading:false,isError:false})}));
vi.mock('@/components/reports/COAExportDialog',()=>({COAExportDialog:()=> <button>Export certificate</button>}));
vi.mock('@/components/reports/ReleaseProjectDialog',()=>({ReleaseProjectDialog:()=> <button>Release project</button>}));
vi.mock('@/hooks/useDepartments',()=>({
  useAllDepartments:()=>({data:[
    {id:'d1',name:'Wet Chemistry',slug:'wet-chemistry',is_active:true,icon:'beaker',analyte_groups:[{key:'physicochemical',label:'Physicochemical'}]},
    {id:'d2',name:'Instrumentation',slug:'instrumentation',is_active:false,icon:'activity',analyte_groups:[{key:'metals',label:'Metals'}]},
  ],isLoading:false,isError:false}),
  useCreateDepartment:()=>({mutateAsync:fixture.mutateAsync,isPending:false}),
  useUpdateDepartment:()=>({mutateAsync:fixture.mutateAsync,isPending:false}),
}));
vi.mock('@/components/config/LabTemplateSelector',()=>({LabTemplateSelector:()=>null}));
// Test package management has its own component-level coverage; isolate the department register.
vi.mock('@/components/config/TestPackages',()=>({TestPackageCard:()=>null}));
const renderPage = (page: React.ReactNode, initialEntry='/')=> {
  const client = new QueryClient({defaultOptions:{queries:{retry:false}}});
  return render(<QueryClientProvider client={client}><MemoryRouter initialEntries={[initialEntry]}>{page}</MemoryRouter></QueryClientProvider>);
};
afterEach(()=>{cleanup();vi.restoreAllMocks();});
beforeEach(()=>{fixture.samplesError=false;fixture.isAdmin=true;fixture.actor='admin1';fixture.projects.splice(2);fixture.projects[0].tat=null;fixture.projects[1].tat=null;fixture.projects[0].sample_receipt_date='2026-12-11';fixture.mutateAsync.mockReset();});
describe('Unified workspace registers',()=>{
  it('renders saved project and station markup and formula-like text literally (#44 SEC-10)',()=>{
    const project=fixture.projects[0],sample=fixture.samples[0];
    const title='<script data-ll-probe="title">synthetic</script> =1+1';
    const station='<img data-ll-probe="station" src="invalid"> =2+2';
    fixture.projects[0]={...project,title,location:station};
    fixture.samples[0]={...sample,project:fixture.projects[0],location:station} as typeof sample;
    try {
      const first=renderPage(<Projects/>);
      expect(within(screen.getByRole('table')).getByText(title)).toBeInTheDocument();
      expect(within(screen.getByRole('table')).getByText(station)).toBeInTheDocument();
      fireEvent.click(screen.getByRole('button',{name:'Quick view LL-001'}));
      expect(within(screen.getByRole('dialog')).getByText(title)).toBeInTheDocument();
      expect(document.querySelector('[data-ll-probe]')).toBeNull();
      first.unmount();
      renderPage(<Samples/>,'/samples?project=p1');
      expect(within(screen.getByRole('table')).getByText(station)).toBeInTheDocument();
      expect(document.querySelector('[data-ll-probe]')).toBeNull();
    }finally{fixture.projects[0]=project;fixture.samples[0]=sample;}
  });
  it('filters actual projects and distinguishes sample completion from project status',()=>{
    renderPage(<Projects/>);
    const table=screen.getByRole('table');
    expect(within(table).getByText('1 / 2')).toBeInTheDocument();
    fireEvent.click(screen.getByRole('button',{name:'Completed 1'}));
    expect(within(table).queryByText('Offshore seawater monitoring')).not.toBeInTheDocument();
    expect(within(table).getByText('Sediment baseline')).toBeInTheDocument();
    fireEvent.click(screen.getByRole('button',{name:'Clear filters'}));
    fireEvent.change(screen.getByRole('textbox',{name:'Search projects'}),{target:{value:'Lagos'}});
    expect(within(table).getByText('Offshore seawater monitoring')).toBeInTheDocument();
    expect(within(table).queryByText('Sediment baseline')).not.toBeInTheDocument();
  });
  it('shows overdue work and exposes working project action links without changing completion',()=>{
    fixture.projects[0].tat='24h';fixture.projects[0].sample_receipt_date='2020-01-01';
    fixture.projects[1].tat='24h';
    renderPage(<Projects/>);
    const table=screen.getByRole('table');
    const active=within(table).getByRole('row',{name:/LL-001/});
    expect(within(active).getByText('Overdue (calendar estimate)')).toBeInTheDocument();
    expect(within(active).getByText('02 Jan 2020 · 24h')).toBeInTheDocument();
    expect(within(active).getByRole('link',{name:'Open project LL-001'})).toHaveAttribute('href','/projects/p1');
    expect(within(table).getByRole('row',{name:/LL-002/})).toHaveTextContent('Closed');
    fireEvent.click(within(active).getByRole('button',{name:'Quick view LL-001'}));
    const dialog=screen.getByRole('dialog');
    expect(within(dialog).getByText('Overdue (calendar estimate)')).toBeInTheDocument();
    expect(within(dialog).getByRole('link',{name:'View samples'})).toHaveAttribute('href','/samples?project=p1');
    expect(within(dialog).getByRole('link',{name:'Results Entry'})).toHaveAttribute('href','/results?project=p1');
    expect(within(dialog).getByRole('link',{name:'Open project'})).toHaveAttribute('href','/projects/p1');
    expect(fixture.mutateAsync).not.toHaveBeenCalled();
  });
  it('does not display a zero or inferred completion for unavailable samples',()=>{
    fixture.samplesError=true;
    renderPage(<Projects/>);
    expect(within(screen.getByRole('table')).getAllByText('Unavailable')).toHaveLength(2);
  });
  it('refuses deletion of projects with samples and completed projects',()=>{
    renderPage(<Projects/>);
    fireEvent.click(screen.getByRole('button',{name:'Delete project LL-001'}));
    expect(screen.getByText('This project has associated samples and cannot be deleted.')).toBeInTheDocument();
    expect(screen.getByRole('button',{name:'Delete'})).toBeDisabled();
    fireEvent.click(screen.getByRole('button',{name:'Cancel'}));
    fireEvent.click(screen.getByRole('button',{name:'Delete project LL-002'}));
    expect(screen.getByText('Completed or issued projects cannot be deleted.')).toBeInTheDocument();
    expect(fixture.mutateAsync).not.toHaveBeenCalled();
  });
  it('does not offer deletion to non-administrators',()=>{
    fixture.isAdmin=false;
    renderPage(<Projects/>);
    expect(screen.queryByRole('button',{name:'Delete project LL-001'})).not.toBeInTheDocument();
  });
  it('blocks deletion when the sample register is unavailable',()=>{
    fixture.samplesError=true;
    renderPage(<Projects/>);
    fireEvent.click(screen.getByRole('button',{name:'Delete project LL-001'}));
    expect(screen.getByText(/Sample records are unavailable/)).toBeInTheDocument();
    expect(screen.getByRole('button',{name:'Delete'})).toBeDisabled();
  });
  it('requires confirmation and retains the dialog if the database refuses deletion',async()=>{
    fixture.projects.push({...fixture.projects[0],id:'p3',code:'LL-003',title:'Empty project'});
    fixture.mutateAsync.mockRejectedValueOnce(new Error('This project has associated records and cannot be deleted.'));
    renderPage(<Projects/>);
    fireEvent.click(screen.getByRole('button',{name:'Delete project LL-003'}));
    expect(fixture.mutateAsync).not.toHaveBeenCalled();
    fireEvent.click(screen.getByRole('button',{name:'Delete'}));
    await waitFor(()=>expect(screen.getByRole('alert')).toHaveTextContent('This project has associated records and cannot be deleted.'));
    expect(screen.getByRole('alertdialog')).toBeInTheDocument();
    expect(fixture.mutateAsync).toHaveBeenCalledWith('p3');
  });
  it('does not expose an unknown project deletion transport failure (#44)',async()=>{
    fixture.projects.push({...fixture.projects[0],id:'p3',code:'LL-003',title:'Empty project'});
    fixture.mutateAsync.mockRejectedValueOnce(new Error('synthetic private backend deletion payload'));
    renderPage(<Projects/>);
    fireEvent.click(screen.getByRole('button',{name:'Delete project LL-003'}));
    fireEvent.click(screen.getByRole('button',{name:'Delete'}));
    await waitFor(()=>expect(screen.getByRole('alert')).toHaveTextContent('Project deletion could not be confirmed. Refresh the project register before retrying.'));
    expect(screen.getByRole('alert')).not.toHaveTextContent('synthetic private backend deletion payload');
    expect(screen.getByRole('alertdialog')).toBeInTheDocument();
    expect(fixture.mutateAsync).toHaveBeenCalledTimes(1);
  });
  it('cancels deletion of an eligible empty project without writing',async()=>{
    fixture.projects.push({...fixture.projects[0],id:'p3',code:'LL-003',title:'Empty project'});
    renderPage(<Projects/>);
    fireEvent.click(screen.getByRole('button',{name:'Delete project LL-003'}));
    expect(screen.getByRole('button',{name:'Delete'})).toBeEnabled();
    fireEvent.click(screen.getByRole('button',{name:'Cancel'}));
    await waitFor(()=>expect(screen.queryByRole('alertdialog')).not.toBeInTheDocument());
    expect(fixture.mutateAsync).not.toHaveBeenCalled();
    expect(screen.getByRole('row',{name:/LL-003/})).toBeInTheDocument();
  });
  it('closes confirmation after a successful empty project deletion',async()=>{
    fixture.projects.push({...fixture.projects[0],id:'p3',code:'LL-003',title:'Empty project'});
    fixture.mutateAsync.mockResolvedValueOnce(undefined);
    renderPage(<Projects/>);
    fireEvent.click(screen.getByRole('button',{name:'Delete project LL-003'}));
    fireEvent.click(screen.getByRole('button',{name:'Delete'}));
    await waitFor(()=>expect(screen.queryByRole('alertdialog')).not.toBeInTheDocument());
    expect(fixture.mutateAsync).toHaveBeenCalledTimes(1);
    expect(fixture.mutateAsync).toHaveBeenCalledWith('p3');
  });
  it('supports project shortcuts and distinguishes entered results from approved results',()=>{
    renderPage(<Samples/>,'/samples?project=p1');
    const table=screen.getByRole('table');
    expect(within(table).queryByText('S-003')).not.toBeInTheDocument();
    const row=within(table).getByRole('row',{name:/S-001/});
    expect(within(row).getByText('1 / 2')).toBeInTheDocument();
    expect(within(row).getByText('0 / 2')).toBeInTheDocument();
    fireEvent.click(screen.getByRole('button',{name:'Released 1'}));
    expect(within(table).queryByText('S-001')).not.toBeInTheDocument();
    expect(within(table).getByText('QC pairing')).toBeInTheDocument();
  });
  it('quick view tracks the current register and closes on identity change',async()=>{
    const view=renderPage(<Projects/>);
    fireEvent.click(screen.getByRole('button',{name:'Quick view LL-001'}));
    expect(within(screen.getByRole('dialog')).getByText('Lagos')).toBeInTheDocument();
    const original=fixture.projects[0];
    fixture.projects[0]={...original,location:'Updated location'};
    try {
      // Trigger the same register re-render that follows a query refresh.
      view.rerender(<QueryClientProvider client={new QueryClient()}><MemoryRouter><Projects/></MemoryRouter></QueryClientProvider>);
      expect(within(screen.getByRole('dialog')).getByText('Updated location')).toBeInTheDocument();
      fixture.actor='admin2';
      view.rerender(<QueryClientProvider client={new QueryClient()}><MemoryRouter><Projects/></MemoryRouter></QueryClientProvider>);
      await waitFor(()=>expect(screen.queryByRole('dialog')).not.toBeInTheDocument());
    } finally { fixture.projects[0]=original; }
  });
  it('keeps selected-project counts and rows aligned across clear and browser back',async()=>{
    function LocationControls(){
      const location=useLocation(),navigate=useNavigate();
      return <><output aria-label="Current filter URL">{location.search}</output><button onClick={()=>navigate(-1)}>Go back</button></>;
    }
    renderPage(<><LocationControls/><Samples/></>,'/samples?project=p1&q=S-');
    const table=screen.getByRole('table');
    expect(screen.getByRole('button',{name:'All samples 2'})).toBeInTheDocument();
    expect(within(table).queryByText('S-003')).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole('button',{name:'Clear filters'}));
    await waitFor(()=>expect(screen.getByLabelText('Current filter URL')).toBeEmptyDOMElement());
    expect(screen.getByRole('button',{name:'All samples 3'})).toBeInTheDocument();
    expect(within(table).getByText('S-003')).toBeInTheDocument();
    fireEvent.click(screen.getByRole('button',{name:'Go back'}));
    await waitFor(()=>expect(screen.getByRole('button',{name:'All samples 2'})).toBeInTheDocument());
    expect(screen.getByLabelText('Current filter URL')).toHaveTextContent('project=p1');
    expect(within(table).queryByText('S-003')).not.toBeInTheDocument();
  });
  it('filters release readiness without changing release eligibility or actions',()=>{
    renderPage(<Reports/>);
    fireEvent.click(screen.getByRole('button',{name:'Ready for release 1'}));
    const table=screen.getByRole('table');
    expect(within(table).queryByText('Offshore seawater monitoring')).not.toBeInTheDocument();
    expect(within(table).getByText('Sediment baseline')).toBeInTheDocument();
    expect(within(table).getByRole('button',{name:'Release project'})).toBeInTheDocument();
  });
  it('requires confirmation before deactivating an existing department',()=>{
    const confirm=vi.spyOn(window,'confirm').mockReturnValue(false);
    renderPage(<DepartmentManagement/>);
    const deactivate=within(screen.getByRole('row',{name:/Wet Chemistry/})).getByRole('button',{name:'Deactivate'});
    fireEvent.click(deactivate);
    expect(confirm).toHaveBeenCalledWith(expect.stringContaining('Deactivate "Wet Chemistry"'));
    expect(fixture.mutateAsync).not.toHaveBeenCalled();
    confirm.mockReturnValue(true);
    fireEvent.click(deactivate);
    expect(fixture.mutateAsync).toHaveBeenCalledTimes(1);
    expect(fixture.mutateAsync).toHaveBeenCalledWith({id:'d1',is_active:false});
  });
  it('filters department state without invoking a mutation',()=>{
    renderPage(<DepartmentManagement/>);
    fireEvent.click(screen.getByRole('button',{name:'Inactive 1'}));
    const table=screen.getByRole('table');
    expect(within(table).queryByText('Wet Chemistry')).not.toBeInTheDocument();
    expect(within(table).getByText('Instrumentation')).toBeInTheDocument();
    expect(within(table).getByRole('button',{name:'Reactivate'})).toBeInTheDocument();
    expect(fixture.mutateAsync).not.toHaveBeenCalled();
  });
});
