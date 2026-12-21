import {afterEach,beforeEach,describe,expect,it,vi} from 'vitest';
import {cleanup,fireEvent,render,screen,waitFor,within} from '@testing-library/react';
import {MemoryRouter} from 'react-router-dom';
import {AddParametersDialog} from './AddParametersDialog';

const f=vi.hoisted(()=>({
  scope:{enabled:true,key:['actor','lab','roles']},
  configs:[{id:'p1',matrix:'water',parameter:{name:'Calcium',abbreviation:'Ca',analyte_group:'Metals'},method:{code:'M1'},canonical_unit:'mg/L'}],
  existing:[] as Array<{sample_id:string;parameter_config_id:string}>,
  refreshConfigs:vi.fn(),refreshResults:vi.fn(),mutate:vi.fn(),success:vi.fn(),error:vi.fn(),info:vi.fn(),
}));
vi.mock('@/hooks/useCommercialScope',()=>({useCommercialScope:()=>f.scope}));
vi.mock('@/hooks/useMatrixRegistry',()=>({useMatrixRegistry:()=>({labels:{water:'Water'}})}));
vi.mock('@/hooks/useParameterConfigs',()=>({useParameterConfigs:()=>({data:f.configs,isSuccess:true,isFetching:false,refetch:f.refreshConfigs})}));
vi.mock('@/hooks/useResults',()=>({
  useResultsByProject:()=>({data:f.existing,isSuccess:true,isFetching:false,refetch:f.refreshResults}),
  useCreateResultsBatch:()=>({mutateAsync:f.mutate,isPending:false}),
}));
vi.mock('sonner',()=>({toast:{success:f.success,error:f.error,info:f.info}}));
const samples=[{id:'s1',sample_id:'S1',field_id:null,matrix:'water',status:'registered'}];
const view=()=> <MemoryRouter><AddParametersDialog projectId="project" samples={samples}><button>Open assignments</button></AddParametersDialog></MemoryRouter>;
function select(){
  const rendered=render(view());
  fireEvent.click(screen.getByRole('button',{name:'Open assignments'}));
  const dialog=screen.getByRole('dialog');
  fireEvent.click(within(dialog).getByRole('checkbox',{name:/S1/}));
  fireEvent.click(within(dialog).getByRole('button',{name:'Next: Select Parameters'}));
  fireEvent.click(within(dialog).getByRole('checkbox',{name:/Calcium/}));
  return {rendered,dialog};
}
beforeEach(()=>{
  vi.clearAllMocks();
  vi.stubGlobal('ResizeObserver',class {observe(){} unobserve(){} disconnect(){}});
  f.scope={enabled:true,key:['actor','lab','roles']};f.existing=[];
  f.mutate.mockReset().mockResolvedValue([{sample_id:'s1',parameter_config_id:'p1'}]);
  f.refreshConfigs.mockReset().mockResolvedValue({isSuccess:true,data:f.configs});
  f.refreshResults.mockReset().mockImplementation(async()=>({isSuccess:true,data:f.existing}));
});
afterEach(()=>{cleanup();vi.unstubAllGlobals();});
describe('sample assignment recovery (#9/#24/#44)',()=>{
  it('preserves selection after uncertainty, refuses retry until both reads succeed, and excludes committed pairs',async()=>{
    f.mutate.mockRejectedValueOnce(new Error('private provider diagnostic'));
    const {dialog}=select();
    const add=()=>within(dialog).getByRole('button',{name:/Add [01] Parameter/});
    fireEvent.click(add());
    await waitFor(()=>expect(within(dialog).getByText(/request may have completed/)).toBeInTheDocument());
    expect(within(dialog).getByRole('checkbox',{name:/Calcium/})).toBeChecked();
    expect(add()).toBeDisabled();
    expect(f.error.mock.calls.flat().join(' ')).not.toContain('private provider diagnostic');
    expect(f.success).not.toHaveBeenCalled();
    f.refreshResults.mockResolvedValueOnce({isSuccess:false,data:undefined});
    fireEvent.click(within(dialog).getByRole('button',{name:'Refresh assignments'}));
    await waitFor(()=>expect(f.error).toHaveBeenCalledWith('Assignments could not be refreshed. Try again.'));
    expect(add()).toBeDisabled();
    f.existing=[{sample_id:'s1',parameter_config_id:'p1'}];
    fireEvent.click(within(dialog).getByRole('button',{name:'Refresh assignments'}));
    await waitFor(()=>expect(within(dialog).queryByText(/request may have completed/)).not.toBeInTheDocument());
    expect(within(dialog).getByRole('button',{name:'Add 0 Parameter(s)'})).toBeDisabled();
    expect(f.mutate).toHaveBeenCalledTimes(1);
    expect(f.refreshConfigs).toHaveBeenCalledTimes(2);
    expect(f.refreshResults).toHaveBeenCalledTimes(2);
  });
  it('blocks a stale open selection after laboratory identity changes',()=>{
    const {rendered,dialog}=select();
    f.scope={enabled:true,key:['other','other-lab','roles']};
    rendered.rerender(view());
    expect(within(dialog).getByText(/session or project changed/)).toBeInTheDocument();
    expect(within(dialog).getByRole('button',{name:'Add 1 Parameter(s)'})).toBeDisabled();
    expect(f.mutate).not.toHaveBeenCalled();
  });
  it('reports only confirmed saved assignments and closes the dialog',async()=>{
    const {dialog}=select();
    fireEvent.click(within(dialog).getByRole('button',{name:'Add 1 Parameter(s)'}));
    await waitFor(()=>expect(f.success).toHaveBeenCalledWith('Added 1 new parameter assignment(s) across 1 sample(s)'));
    expect(f.mutate).toHaveBeenCalledWith([{sample_id:'s1',parameter_config_id:'p1',status:'draft'}]);
    await waitFor(()=>expect(screen.queryByRole('dialog')).not.toBeInTheDocument());
  });
});
