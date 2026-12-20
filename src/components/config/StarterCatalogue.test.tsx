import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import { AddParameterDialog } from './AddParameterDialog';
import { ParameterLibrary } from './ParameterLibrary';
import { RegisterSamplesDialog } from '@/components/samples/RegisterSamplesDialog';

const fixture = vi.hoisted(() => ({ configs: [] as unknown[], customCollision: false, error: false, fetching: false, create: vi.fn(), restore: vi.fn(), refresh: vi.fn(), batch: vi.fn(), matrices: vi.fn(), errorToast: vi.fn() }));
vi.mock('sonner',()=>({toast:{error:fixture.errorToast,success:vi.fn(),warning:vi.fn(),info:vi.fn()}}));
const customDepartment = {id:'f9700000-0000-4000-8000-000000000041',name:'Custom spectroscopy',slug:'custom-spectroscopy',is_active:true};
const inactiveDepartment = {id:'f9700000-0000-4000-8000-000000000042',name:'Inactive department',slug:'inactive',is_active:false};
vi.mock('@/hooks/useDepartments',()=>({useDepartments:()=>({data:[customDepartment],isSuccess:true,isFetching:false,isError:false}),useAllDepartments:()=>({data:[customDepartment,inactiveDepartment],isLoading:false,isError:false})}));
const parameter = {id:'p1',name:'Total Nitrogen',abbreviation:'N',lab_section:'wet_chemistry',analyte_group:'Nutrients',result_type:'numeric'};
const method = {id:'f9700000-0000-4000-8000-000000000031',code:'SYN',name:'Synthetic lab method'};
const config = {id:'cfg1',parameter_id:parameter.id,matrix:'surface_water',parameter,method,canonical_unit:'mg/L',mdl:0.1,loq:0.2};
vi.mock('@/hooks/useStarterCatalogue',()=>({useCreateParameterWithMatrices:()=>({mutateAsync:fixture.create,isPending:false}),useRestoreStarterCatalogue:()=>({mutateAsync:fixture.restore,isPending:false}),useConfigureStarterMatrixTests:()=>({mutateAsync:fixture.batch,isPending:false}),useConfigureParameterMatrices:()=>({mutateAsync:fixture.matrices,isPending:false})}));
vi.mock('@/hooks/useMethods',()=>({ useMethods:()=>({data:[method],isSuccess:true,isFetching:false,isError:false}) }));
vi.mock('@/hooks/useParameters',()=>({useParameters:()=>({data:fixture.customCollision?[parameter,{...parameter,id:'custom-p1',abbreviation:'CUSTOM-N',department_id:customDepartment.id}]:[parameter],isLoading:false,isError:false})}));
vi.mock('@/hooks/useParameterConfigs',()=>({useParameterConfigs:()=>({data:fixture.error ? undefined : fixture.configs,isSuccess:!fixture.error&&!fixture.fetching,isError:fixture.error,isLoading:fixture.fetching,isFetching:fixture.fetching,refetch:fixture.refresh})}));
vi.mock('@/hooks/useAuth',()=>({useAuth:()=>({isAdmin:true,isLabSupervisor:false,user:{id:'synthetic-admin'},profile:{id:'synthetic-admin',organization_id:'synthetic-lab'},roles:[{role:'admin',department_id:null,lab_section:null}],loading:false})}));
vi.mock('@/hooks/useProjects',()=>({useProjects:()=>({data:[]})}));
// Package queries are independent of the starter catalogue refresh scenario.
vi.mock('@/hooks/useTestPackages',()=>({useTestPackages:()=>({data:[],isSuccess:true,isFetching:false,isError:false}),useResolvedTestPackage:()=>({data:undefined,isSuccess:false,isFetching:false,isError:false})}));
vi.mock('@/hooks/useSamples',()=>({useRegisterSamples:()=>({isPending:false,mutateAsync:vi.fn()}),useSampleCountByProject:()=>({data:0,isSuccess:true,isFetching:false})}));
vi.mock('@/hooks/useMatrixDepths',()=>({useMatrixDepths:()=>({data:[]})}));
vi.mock('@/components/samples/SampleIdGenerator',()=>({SampleIdGenerator:({onGenerate}:{onGenerate:(ids:string[])=>void})=><button type="button" onClick={()=>onGenerate(['SW-001'])}>Generate Series</button>}));
vi.mock('@/components/samples/ControlSampleButton',()=>({ControlSampleButton:()=>null}));
vi.mock('./AddParameterConfigDialog',()=>({AddParameterConfigDialog:({open,preselectedParameterId,preselectedMatrix}:{open:boolean;preselectedParameterId:string;preselectedMatrix:string})=>open?<div>Configure {preselectedParameterId} for {preselectedMatrix}</div>:null}));
vi.mock('./EditParameterDialog',()=>({EditParameterDialog:()=>null}));
const wrap = (node:React.ReactNode)=><MemoryRouter>{node}</MemoryRouter>;
const mountRegistration = () => {
  const node = wrap(<RegisterSamplesDialog><button>Open registration</button></RegisterSamplesDialog>);
  const view = render(node);
  fireEvent.click(screen.getByRole('button',{name:'Open registration'}));
  fireEvent.click(screen.getByRole('button',{name:'Generate Series'}));
  return {view};
};
beforeEach(()=>{fixture.customCollision=false;fixture.configs=[];fixture.error=false;fixture.fetching=false;fixture.create.mockReset().mockResolvedValue('created');fixture.restore.mockReset().mockResolvedValue({methods:7,parameters:50,configurations:159});fixture.refresh.mockReset();fixture.batch.mockReset().mockResolvedValue(1);fixture.matrices.mockReset().mockResolvedValue(2);fixture.errorToast.mockReset();});
beforeEach(()=>vi.stubGlobal("ResizeObserver",class { observe(){} unobserve(){} disconnect(){} }));
afterEach(()=>{cleanup();vi.unstubAllGlobals();});

describe('Starter catalogue and matrix association',()=>{
  it('shows coverage for every matrix and preserves a custom unconfigured parameter',()=>{
    render(wrap(<ParameterLibrary/>));
    expect(screen.getByRole('button',{name:/Surface Water 0 configured/})).toBeInTheDocument();
    expect(screen.getByRole('button',{name:/Fish 0 configured/})).toBeInTheDocument();
    fireEvent.click(screen.getByRole('button',{name:/Groundwater 0 configured/}));
    expect(screen.getByText('Groundwater reference profiles')).toBeInTheDocument();
    fireEvent.click(screen.getByRole('button',{name:'Configure matrices for Total Nitrogen'}));
    expect(screen.getByText('Configure p1 for groundwater')).toBeInTheDocument();
  });
  it('does not treat a same-name custom department analyte as a standard starter test',()=>{
    fixture.customCollision=true;
    render(wrap(<ParameterLibrary/>));
    fireEvent.click(screen.getByRole('button',{name:/Groundwater 0 configured/}));
    expect(screen.queryByRole('button',{name:'Configure starter tests (2)'})).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole('button',{name:'Configure starter tests (1)'}));
    expect(screen.getAllByRole('checkbox',{name:'Total Nitrogen'})).toHaveLength(1);
  });
  it('configures selected starter tests in one batch with explicit laboratory limits',async()=>{
    render(wrap(<ParameterLibrary/>));
    fireEvent.click(screen.getByRole('button',{name:/Groundwater 0 configured/}));
    fireEvent.click(screen.getByRole('button',{name:'Configure starter tests (1)'}));
    fireEvent.click(screen.getByRole('checkbox',{name:'Total Nitrogen'}));
    expect(screen.getByLabelText('Total Nitrogen unit')).toHaveValue('mg/L as N');
    expect(screen.getByLabelText('Total Nitrogen MDL')).toHaveValue('');
    expect(screen.getByLabelText('Total Nitrogen LOQ')).toHaveValue('');
    fireEvent.change(screen.getByLabelText('Total Nitrogen method'),{target:{value:method.id}});
    fireEvent.change(screen.getByLabelText('Total Nitrogen MDL'),{target:{value:'0.1'}});
    fireEvent.change(screen.getByLabelText('Total Nitrogen LOQ'),{target:{value:'0.2'}});
    expect(screen.getByRole('button',{name:'Configure 1 selected tests'})).toBeDisabled();
    fireEvent.click(screen.getByRole('checkbox',{name:/I have verified each selected method/}));
    fireEvent.click(screen.getByRole('button',{name:'Configure 1 selected tests'}));
    await waitFor(()=>expect(fixture.batch).toHaveBeenCalledWith({matrix:'groundwater',configs:[expect.objectContaining({parameter_id:'p1',method_id:method.id,canonical_unit:'mg/L as N',mdl:0.1,loq:0.2})]}));
    expect(fixture.batch).toHaveBeenCalledTimes(1);
  });
  it('requires confirmation before restoring the catalogue',async()=>{
    render(wrap(<ParameterLibrary/>));
    fireEvent.click(screen.getByRole('button',{name:'Load Starter Catalogue'}));
    expect(fixture.restore).not.toHaveBeenCalled();
    fireEvent.click(screen.getByRole('button',{name:'Load missing starter tests'}));
    await waitFor(()=>expect(fixture.restore).toHaveBeenCalledTimes(1));
  });
  it('creates two matrix-specific tests in one request, without assuming MDL or LOQ',async()=>{
    render(wrap(<AddParameterDialog open onOpenChange={vi.fn()} preselectedMatrix="groundwater"/>));
    expect(screen.getByRole('button',{name:'Create Parameter & Matrices'})).toBeDisabled();
    expect(screen.queryByRole('option',{name:'Inactive department'})).not.toBeInTheDocument();
    fireEvent.change(screen.getByLabelText('Department'),{target:{value:customDepartment.id}});
    fireEvent.change(screen.getByLabelText('Parameter Name'),{target:{value:'Synthetic nutrient'}});
    fireEvent.change(screen.getByLabelText('Abbreviation'),{target:{value:'SN'}});
    fireEvent.change(screen.getByLabelText('Analyte Group'),{target:{value:'Nutrients'}});
    const first = screen.getByRole('group',{name:'Matrix 1'});
    expect(within(first).getByLabelText('Matrix')).toHaveValue('groundwater');
    expect(within(first).getByLabelText('MDL',{exact:true})).toHaveValue('');
    fireEvent.click(screen.getByRole('button',{name:'Add another matrix'}));
    const second = screen.getByRole('group',{name:'Matrix 2'});
    expect(within(second).getByLabelText('Matrix')).toHaveValue('surface_water');
    for (const [group,mdl,loq] of [[first,'0.1','0.2'],[second,'0.3','0.5']] as const) {
      fireEvent.change(within(group).getByLabelText('Analytical method'),{target:{value:method.id}});
      fireEvent.change(within(group).getByLabelText('Reporting unit'),{target:{value:'mg/L'}});
      fireEvent.change(within(group).getByLabelText('MDL',{exact:true}),{target:{value:mdl}});
      fireEvent.change(within(group).getByLabelText('LOQ',{exact:true}),{target:{value:loq}});
    }
    fireEvent.click(screen.getByRole('button',{name:'Create Parameter & Matrices'}));
    await waitFor(()=>expect(fixture.create).toHaveBeenCalledWith(expect.objectContaining({parameter:expect.objectContaining({name:'Synthetic nutrient',department_id:customDepartment.id,lab_section:'wet_chemistry'}),configs:[expect.objectContaining({matrix:'groundwater',mdl:0.1,loq:0.2}),expect.objectContaining({matrix:'surface_water',mdl:0.3,loq:0.5})]})));
    expect(fixture.create).toHaveBeenCalledTimes(1);
  });
  it('adds multiple matrices to an existing parameter atomically with independent limits',async()=>{
    fixture.configs=[config];
    render(wrap(<ParameterLibrary/>));
    fireEvent.click(screen.getByRole('button',{name:'Configure multiple matrices for Total Nitrogen'}));
    const dialog=screen.getByRole('dialog');
    expect(within(dialog).queryByRole('checkbox',{name:'Configure Surface Water'})).not.toBeInTheDocument();
    fireEvent.click(within(dialog).getByRole('checkbox',{name:'Configure Groundwater'}));
    fireEvent.click(within(dialog).getByRole('checkbox',{name:'Configure Soil'}));
    const first=within(dialog).getByRole('group',{name:'Groundwater'});
    const second=within(dialog).getByRole('group',{name:'Soil'});
    expect(within(first).getByLabelText('MDL',{exact:true})).toHaveValue('');
    for(const [group,unit,mdl,loq] of [[first,'mg/L','0.1','0.2'],[second,'mg/kg','0.3','0.2']] as const){
      fireEvent.change(within(group).getByLabelText('Analytical method'),{target:{value:method.id}});
      fireEvent.change(within(group).getByLabelText('Reporting unit'),{target:{value:unit}});
      fireEvent.change(within(group).getByLabelText('MDL',{exact:true}),{target:{value:mdl}});
      fireEvent.change(within(group).getByLabelText('LOQ',{exact:true}),{target:{value:loq}});
    }
    fireEvent.click(within(dialog).getByRole('button',{name:'Save 2 configurations'}));
    expect(within(dialog).getByRole('alert')).toHaveTextContent('LOQ must be at least MDL');
    expect(fixture.matrices).not.toHaveBeenCalled();
    fireEvent.change(within(second).getByLabelText('LOQ',{exact:true}),{target:{value:'0.5'}});
    fireEvent.click(within(dialog).getByRole('button',{name:'Save 2 configurations'}));
    await waitFor(()=>expect(fixture.matrices).toHaveBeenCalledWith({parameterId:'p1',configs:[
      expect.objectContaining({matrix:'groundwater',canonical_unit:'mg/L',mdl:0.1,loq:0.2}),
      expect.objectContaining({matrix:'soil',canonical_unit:'mg/kg',mdl:0.3,loq:0.5})
    ]}));
    expect(fixture.matrices).toHaveBeenCalledTimes(1);
  });
  it('does not expose uncoded backend errors or assert a failed restoration committed nothing',async()=>{
    fixture.restore.mockRejectedValueOnce(new Error('synthetic internal provider detail'));
    render(wrap(<ParameterLibrary/>));
    fireEvent.click(screen.getByRole('button',{name:'Load Starter Catalogue'}));
    fireEvent.click(screen.getByRole('button',{name:'Load missing starter tests'}));
    await waitFor(()=>expect(fixture.errorToast).toHaveBeenCalledWith('Unable to confirm catalogue restoration. Refresh the register before retrying.'));
    expect(fixture.restore).toHaveBeenCalledTimes(1);
    expect(screen.getByRole('button',{name:'Load missing starter tests'})).toBeInTheDocument();
  });
  it('retains matrix input and sanitises an uncoded provider failure',async()=>{
    fixture.configs=[config];
    fixture.matrices.mockRejectedValueOnce(new Error('synthetic internal provider detail'));
    render(wrap(<ParameterLibrary/>));
    fireEvent.click(screen.getByRole('button',{name:'Configure multiple matrices for Total Nitrogen'}));
    const dialog=screen.getByRole('dialog');
    fireEvent.click(within(dialog).getByRole('checkbox',{name:'Configure Groundwater'}));
    const group=within(dialog).getByRole('group',{name:'Groundwater'});
    fireEvent.change(within(group).getByLabelText('Analytical method'),{target:{value:method.id}});
    fireEvent.change(within(group).getByLabelText('Reporting unit'),{target:{value:'mg/L'}});
    fireEvent.change(within(group).getByLabelText('MDL',{exact:true}),{target:{value:'0.1'}});
    fireEvent.change(within(group).getByLabelText('LOQ',{exact:true}),{target:{value:'0.2'}});
    fireEvent.click(within(dialog).getByRole('button',{name:'Save 1 configurations'}));
    await waitFor(()=>expect(within(dialog).getByRole('alert')).toHaveTextContent('Unable to configure matrices. Refresh the register before retrying.'));
    expect(within(dialog).getByRole('alert')).not.toHaveTextContent('synthetic internal provider detail');
    expect(within(group).getByLabelText('LOQ',{exact:true})).toHaveValue('0.2');
    expect(fixture.matrices).toHaveBeenCalledTimes(1);
  });
  it('distinguishes an unsuccessful catalogue query from no configured tests',()=>{
    fixture.error=true;
    mountRegistration();
    expect(screen.getByText(/Unable to load laboratory test configurations/)).toBeInTheDocument();
    expect(screen.queryByText(/No complete test configurations for/)).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole('button',{name:'Retry loading tests'}));
    expect(fixture.refresh).toHaveBeenCalledTimes(1);
  });
  it('keeps entered samples while refreshing and exposes newly restored tests',()=>{
    const {view}=mountRegistration();
    expect(screen.getByText(/No complete test configurations for Surface Water/)).toBeInTheDocument();
    expect(screen.getByRole('link',{name:'Open Parameter Library'})).toHaveAttribute('target','_blank');
    expect(screen.getByRole('button',{name:'Register 1 Sample(s)'})).toBeDisabled();
    fixture.configs=[config];
    view.rerender(wrap(<RegisterSamplesDialog><button>Open registration</button></RegisterSamplesDialog>));
    expect(screen.getByDisplayValue('SW-001')).toBeInTheDocument();
    expect(screen.getByText(/Total Nitrogen \(N\) · SYN · mg\/L/)).toBeInTheDocument();
    expect(screen.queryByText(/No complete test configurations for/)).not.toBeInTheDocument();
  });
});
