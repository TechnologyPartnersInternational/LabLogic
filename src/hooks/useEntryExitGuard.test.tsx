import {afterEach,describe,expect,it} from 'vitest';
import {act,cleanup,fireEvent,render,screen,waitFor,within} from '@testing-library/react';
import {createMemoryRouter,Link,RouterProvider} from 'react-router-dom';
import {useState} from 'react';
import {useEntryExitGuard} from './useEntryExitGuard';
import {entryExitAction,type EntryActivity} from '@/lib/entryExitGuard';

let finishSave:()=>void=()=>{};
function Editor({initial}:{initial:EntryActivity}){
  const [activity,setActivity]=useState(initial);
  finishSave=()=>setActivity({dirty:false,saving:false});
  const [project,setProject]=useState('Project A');
  const [group,setGroup]=useState('Anions');
  const {requestChange,dialog}=useEntryExitGuard(activity);
  return <>
    <h1>Result entry</h1><p>{project}</p><p>{group}</p>
    <Link to="/dashboard">Dashboard</Link>
    <button onClick={()=>requestChange(()=>setProject('Project B'))}>Change project</button>
    <button onClick={()=>requestChange(()=>setGroup('Cations'))}>Change group</button>
    {dialog}
  </>;
}
function setup(initial:EntryActivity={dirty:true,saving:false}){
  const router=createMemoryRouter([
    {path:'/entry',element:<Editor initial={initial}/>},
    {path:'/dashboard',element:<h1>Dashboard page</h1>},
  ],{initialEntries:['/dashboard','/entry'],initialIndex:1});
  render(<RouterProvider router={router}/>);
  return router;
}
afterEach(()=>{cleanup();finishSave=()=>{};});
describe('unsaved analytical entry navigation',()=>{
  it('distinguishes clean, dirty and saving states',()=>{
    expect(entryExitAction({dirty:false,saving:false})).toBe('allow');
    expect(entryExitAction({dirty:true,saving:false})).toBe('confirm');
    expect(entryExitAction({dirty:false,saving:true})).toBe('wait');
    expect(entryExitAction({dirty:true,saving:true})).toBe('wait');
  });
  it('blocks an in-app link, supports cancel and deliberate discard',async()=>{
    setup();fireEvent.click(screen.getByRole('link',{name:'Dashboard'}));
    let dialog=await screen.findByRole('alertdialog');
    fireEvent.click(within(dialog).getByRole('button',{name:'Stay here'}));
    await waitFor(()=>expect(screen.queryByRole('alertdialog')).not.toBeInTheDocument());
    expect(screen.getByRole('heading',{name:'Result entry'})).toBeInTheDocument();
    fireEvent.click(screen.getByRole('link',{name:'Dashboard'}));
    dialog=await screen.findByRole('alertdialog');
    fireEvent.click(within(dialog).getByRole('button',{name:'Discard and continue'}));
    expect(await screen.findByRole('heading',{name:'Dashboard page'})).toBeInTheDocument();
  });
  it('blocks browser history navigation',async()=>{
    const router=setup();
    await act(async()=>{await router.navigate(-1);});
    const dialog=await screen.findByRole('alertdialog');
    fireEvent.click(within(dialog).getByRole('button',{name:'Stay here'}));
    expect(router.state.location.pathname).toBe('/entry');
    await act(async()=>{await router.navigate(-1);});
    fireEvent.click(within(await screen.findByRole('alertdialog')).getByRole('button',{name:'Discard and continue'}));
    await waitFor(()=>expect(router.state.location.pathname).toBe('/dashboard'));
  });
  it.each([['Change project','Project A','Project B'],['Change group','Anions','Cations']])('guards %s without changing the original selection',async(button,oldValue,newValue)=>{
    setup();fireEvent.click(screen.getByRole('button',{name:button}));
    let dialog=await screen.findByRole('alertdialog');
    fireEvent.click(within(dialog).getByRole('button',{name:'Stay here'}));
    expect(screen.getByText(oldValue)).toBeInTheDocument();
    expect(screen.queryByText(newValue)).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole('button',{name:button}));
    dialog=await screen.findByRole('alertdialog');
    fireEvent.click(within(dialog).getByRole('button',{name:'Discard and continue'}));
    expect(await screen.findByText(newValue)).toBeInTheDocument();
  });
  it('does not permit navigation during an unresolved save',async()=>{
    setup({dirty:true,saving:true});fireEvent.click(screen.getByRole('link',{name:'Dashboard'}));
    const dialog=await screen.findByRole('alertdialog');
    expect(within(dialog).getByRole('button',{name:'Discard and continue'})).toBeDisabled();
    act(()=>finishSave());
    fireEvent.click(within(dialog).getByRole('button',{name:'Continue'}));
    expect(await screen.findByRole('heading',{name:'Dashboard page'})).toBeInTheDocument();
  });
  it('warns before full-page unload only while dirty or saving',()=>{
    setup();const event=new Event('beforeunload',{cancelable:true});
    window.dispatchEvent(event);expect(event.defaultPrevented).toBe(true);
    act(()=>finishSave());const clean=new Event('beforeunload',{cancelable:true});
    window.dispatchEvent(clean);expect(clean.defaultPrevented).toBe(false);
  });
  it('lets a clean entry session leave normally',async()=>{
    setup({dirty:false,saving:false});fireEvent.click(screen.getByRole('link',{name:'Dashboard'}));
    expect(await screen.findByRole('heading',{name:'Dashboard page'})).toBeInTheDocument();
    expect(screen.queryByRole('alertdialog')).not.toBeInTheDocument();
  });
});
