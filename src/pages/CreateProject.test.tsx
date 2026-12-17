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
  fixture.create.mockReset().mockResolvedValue(saved);
  fixture.refresh.mockReset().mockResolvedValue({isError:false,data:[...fixture.clients,saved]});
  fixture.warn.mockReset();fixture.success.mockReset();fixture.error.mockReset();
});
afterEach(cleanup);
describe('client creation and duplicate review (#21)',()=>{
  it('warns before and after saving a distinct same-name client with all contact fields',async()=>{
    const dialog=openClient('Existing client');
    expect(within(dialog).getByText(/A client with this company name already exists/)).toBeInTheDocument();
    fireEvent.click(within(dialog).getByRole('button',{name:'Add Client',exact:true}));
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
    fireEvent.click(within(dialog).getByRole('button',{name:'Add Client',exact:true}));
    await waitFor(()=>expect(fixture.warn).toHaveBeenCalledWith(expect.stringContaining('Another client with the same company name')));
  });
  it('does not report a failed insert when the advisory post-save read fails',async()=>{
    fixture.create.mockResolvedValueOnce({...saved,name:'New client'});
    fixture.refresh.mockRejectedValueOnce(new Error('offline'));
    const dialog=openClient('New client');
    fireEvent.click(within(dialog).getByRole('button',{name:'Add Client',exact:true}));
    await waitFor(()=>expect(fixture.warn).toHaveBeenCalledWith(expect.stringContaining('Duplicate names could not be checked')));
    expect(fixture.create).toHaveBeenCalledTimes(1);expect(fixture.error).not.toHaveBeenCalled();
    await waitFor(()=>expect(screen.queryByRole('dialog')).not.toBeInTheDocument());
  });
});
