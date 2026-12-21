import {afterEach,beforeEach,describe,expect,it,vi} from 'vitest';
import {cleanup,fireEvent,render,screen,waitFor,within} from '@testing-library/react';
import {MemoryRouter} from 'react-router-dom';
import CreateProject from './CreateProject';

const fixture=vi.hoisted(()=>({
  clients:[{id:'f2100000-0000-4000-8000-000000000004',name:'Existing client'}],
  refresh:vi.fn(),create:vi.fn(),createProject:vi.fn(),warn:vi.fn(),success:vi.fn(),error:vi.fn(),
}));
vi.mock('@/hooks/useClients',()=>({
  useClients:()=>({data:fixture.clients,isError:false,isLoading:false,refetch:fixture.refresh}),
  useCreateClient:()=>({mutateAsync:fixture.create,isPending:false}),
}));
vi.mock('@/hooks/useProjects',()=>({
  useCreateProject:()=>({mutateAsync:fixture.createProject,isPending:false}),
}));
vi.mock('sonner',()=>({toast:{warning:fixture.warn,success:fixture.success,error:fixture.error}}));
const saved={id:'f2100000-0000-4000-8000-000000000009',name:'Existing client'};
function openClient(name:string){
  render(<MemoryRouter><CreateProject/></MemoryRouter>);
  fireEvent.click(screen.getByRole('button',{name:'Add new client'}));
  const dialog=screen.getByRole('dialog');
  for(const [label,value] of [['Company Name',name],['Contact Name','Synthetic contact'],['Email','contact@synthetic.test'],['Phone','+234000000000'],['Address','Synthetic address']]){
    fireEvent.change(within(dialog).getByLabelText(label),{target:{value}});
  }
  return dialog;
}
beforeEach(()=>{
  vi.stubGlobal('ResizeObserver',class { observe(){} unobserve(){} disconnect(){} });
  fixture.create.mockReset().mockResolvedValue(saved);
  fixture.refresh.mockReset().mockResolvedValue({isError:false,data:[...fixture.clients,saved]});
  fixture.warn.mockReset();fixture.success.mockReset();fixture.error.mockReset();
});
afterEach(()=>{cleanup();vi.unstubAllGlobals();});
describe('client creation and duplicate review (#21)',()=>{
  it('warns before and after saving a distinct same-name client with all contact fields',async()=>{
    const dialog=openClient('Existing client');
    expect(within(dialog).getByText(/A client with this company name already exists/)).toBeInTheDocument();
    fireEvent.click(within(dialog).getByRole('button',{name:'Add Client'}));
    await waitFor(()=>expect(fixture.create).toHaveBeenCalledWith({name:'Existing client',contact_name:'Synthetic contact',email:'contact@synthetic.test',phone:'+234000000000',address:'Synthetic address'}));
    await waitFor(()=>expect(fixture.warn).toHaveBeenCalledWith(expect.stringContaining('Another client with the same company name')));
    expect(fixture.refresh).toHaveBeenCalledTimes(1);
    expect(fixture.error).not.toHaveBeenCalled();
  });
  it('finds a new duplicate after a concurrent creation even when the original list had no match',async()=>{
    const newClient={...saved,name:'New client'};
    fixture.create.mockResolvedValueOnce(newClient);
    fixture.refresh.mockResolvedValueOnce({isError:false,data:[...fixture.clients,newClient,{id:'concurrent',name:'NEW CLIENT'}]});
    const dialog=openClient('New client');
    expect(within(dialog).queryByText(/A client with this company name already exists/)).not.toBeInTheDocument();
    fireEvent.click(within(dialog).getByRole('button',{name:'Add Client'}));
    await waitFor(()=>expect(fixture.warn).toHaveBeenCalledWith(expect.stringContaining('Another client with the same company name')));
  });
  it('does not report a failed insert when the advisory post-save read fails',async()=>{
    fixture.create.mockResolvedValueOnce({...saved,name:'New client'});
    fixture.refresh.mockRejectedValueOnce(new Error('offline'));
    const dialog=openClient('New client');
    fireEvent.click(within(dialog).getByRole('button',{name:'Add Client'}));
    await waitFor(()=>expect(fixture.warn).toHaveBeenCalledWith(expect.stringContaining('Duplicate names could not be checked')));
    expect(fixture.create).toHaveBeenCalledTimes(1);expect(fixture.error).not.toHaveBeenCalled();
    await waitFor(()=>expect(screen.queryByRole('dialog')).not.toBeInTheDocument());
  });
});

describe('project code collision recovery (#21 PRJ-04)',()=>{
  it.each(['quick','full'] as const)('keeps the %s form and permits a distinct code after a database conflict',async(mode)=>{
    fixture.createProject.mockReset()
      .mockRejectedValueOnce({code:'23505',message:'duplicate key value violates unique constraint',details:'Internal database detail'})
      .mockResolvedValueOnce({id:'f2100000-0000-4000-8000-000000000010'});
    render(<MemoryRouter><CreateProject/></MemoryRouter>);
    if(mode==='full'){
      fireEvent.mouseDown(screen.getByRole('tab',{name:'Full Details'}),{button:0,ctrlKey:false});
    }
    const panel=screen.getByRole('tabpanel');
    // Radix's native form control dispatches the real controlled selection.
    // Select a client present in the fixture, rather than a mocked newly saved
    // client absent from the Select options.
    const clientId=fixture.clients[0].id;
    const clientSelect=Array.from(panel.querySelectorAll('select')).find(select=>Array.from(select.options).some(option=>option.value===clientId));
    if(!clientSelect)throw new Error('Client form control not mounted');
    fireEvent.change(clientSelect,{target:{value:clientId}});
    const code=within(panel).getByLabelText('Project Code');
    const title=within(panel).getByLabelText('Project Title');
    fireEvent.change(code,{target:{value:'CI-RACE-001'}});
    fireEvent.change(title,{target:{value:'Synthetic collision recovery project'}});
    fireEvent.click(within(panel).getByRole('button',{name:'Create Project'}));
    await waitFor(()=>expect(fixture.error).toHaveBeenCalledWith('That project code is unavailable. Choose a different code and try again.'));
    expect(within(panel).getByText('That project code is unavailable. Choose a different code and try again.')).toBeInTheDocument();
    expect(code).toHaveAttribute('aria-invalid','true');
    expect(code).toHaveValue('CI-RACE-001');
    expect(title).toHaveValue('Synthetic collision recovery project');
    expect(within(panel).queryByText(/Internal database detail|unique constraint/)).not.toBeInTheDocument();
    expect(fixture.createProject).toHaveBeenCalledTimes(1);
    fireEvent.change(code,{target:{value:'CI-RACE-002'}});
    await waitFor(()=>expect(within(panel).getByRole('button',{name:'Create Project'})).toBeEnabled());
    fireEvent.click(within(panel).getByRole('button',{name:'Create Project'}));
    await waitFor(()=>expect(fixture.success).toHaveBeenCalledWith('Project created successfully'));
    expect(fixture.createProject).toHaveBeenCalledTimes(2);
    expect(fixture.createProject).toHaveBeenNthCalledWith(1,expect.objectContaining({code:'CI-RACE-001',title:'Synthetic collision recovery project',client_id:clientId}));
    expect(fixture.createProject).toHaveBeenNthCalledWith(2,expect.objectContaining({code:'CI-RACE-002',title:'Synthetic collision recovery project',client_id:clientId}));
  });
});


describe('project and client provider error boundaries (#44 UX-01)',()=>{
  it('retains client form and hides an uncoded provider Error',async()=>{
    fixture.create.mockRejectedValueOnce(new Error('private backend diagnostic: clients_internal_constraint'));
    const dialog=openClient('Synthetic pending client');
    fireEvent.click(within(dialog).getByRole('button',{name:'Add Client'}));
    await waitFor(()=>expect(fixture.error).toHaveBeenCalledWith('Client creation could not be confirmed. Refresh the client list and verify the contact details before retrying.'));
    expect(fixture.error.mock.calls.flat().join(' ')).not.toMatch(/private backend|clients_internal_constraint/);
    expect(within(dialog).getByLabelText('Company Name')).toHaveValue('Synthetic pending client');
    expect(fixture.success).not.toHaveBeenCalled();
    expect(fixture.refresh).not.toHaveBeenCalled();
  });
  it.each(['quick','full'] as const)('hides an uncoded provider Error in the %s form without clearing entry',async(mode)=>{
    fixture.createProject.mockReset().mockRejectedValueOnce(new Error('private backend diagnostic: project_internal_constraint'));
    render(<MemoryRouter><CreateProject/></MemoryRouter>);
    if(mode==='full')fireEvent.mouseDown(screen.getByRole('tab',{name:'Full Details'}),{button:0,ctrlKey:false});
    const panel=screen.getByRole('tabpanel');
    const clientId=fixture.clients[0].id;
    const clientSelect=Array.from(panel.querySelectorAll('select')).find(select=>Array.from(select.options).some(option=>option.value===clientId));
    if(!clientSelect)throw new Error('Client form control not mounted');
    fireEvent.change(clientSelect,{target:{value:clientId}});
    const code=within(panel).getByLabelText('Project Code'),title=within(panel).getByLabelText('Project Title');
    fireEvent.change(code,{target:{value:'CI-PRIVATE-001'}});
    fireEvent.change(title,{target:{value:'Synthetic provider error'}});
    fireEvent.click(within(panel).getByRole('button',{name:'Create Project'}));
    await waitFor(()=>expect(fixture.error).toHaveBeenCalledWith('Project creation could not be confirmed. Check the project code, client and dates. Refresh the project list before retrying.'));
    expect(fixture.error.mock.calls.flat().join(' ')).not.toMatch(/private backend|project_internal_constraint/);
    expect(code).toHaveValue('CI-PRIVATE-001');
    expect(title).toHaveValue('Synthetic provider error');
    expect(fixture.createProject).toHaveBeenCalledTimes(1);
    expect(fixture.success).not.toHaveBeenCalled();
  });
});

describe('automatic project numbering (#21 PRJ-04)',()=>{
 it.each(['quick','full'] as const)('submits the %s form without a manual code',async(mode)=>{
   fixture.createProject.mockReset().mockResolvedValueOnce({id:'f2100000-0000-4000-8000-000000000010',code:'PRJ-2026-0001'});
   render(<MemoryRouter><CreateProject/></MemoryRouter>);
   if(mode==='full')fireEvent.mouseDown(screen.getByRole('tab',{name:'Full Details'}),{button:0,ctrlKey:false});
   const panel=screen.getByRole('tabpanel');
   const clientId=fixture.clients[0].id;
   const select=Array.from(panel.querySelectorAll('select')).find(s=>Array.from(s.options).some(option=>option.value===clientId));
   if(!select)throw new Error('Client form control not mounted');
   fireEvent.change(select,{target:{value:clientId}});
   fireEvent.change(within(panel).getByLabelText('Project Title'),{target:{value:'Automatic project'}});
   expect(within(panel).getByLabelText('Project Code')).toHaveValue('');
   fireEvent.click(within(panel).getByRole('button',{name:'Create Project'}));
   await waitFor(()=>expect(fixture.createProject).toHaveBeenCalledWith(expect.objectContaining({code:'',title:'Automatic project',client_id:clientId})));
   await waitFor(()=>expect(fixture.success).toHaveBeenCalledWith('Project created successfully'));
 });
});
