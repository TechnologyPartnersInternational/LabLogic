import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { MemoryRouter, Route, Routes } from 'react-router-dom';
import JoinOrganization from './JoinOrganization';
import Auth from './Auth';
const mock=vi.hoisted(()=>({rpc:vi.fn(),signUp:vi.fn(),signIn:vi.fn(),signOut:vi.fn(),
  user:null as null|{id:string;email:string}}));
vi.mock('@/hooks/useAuth',()=>({useAuth:()=>({user:mock.user,loading:false})}));
vi.mock('@/integrations/supabase/client',()=>({supabase:{rpc:mock.rpc,auth:{signUp:mock.signUp,signInWithPassword:mock.signIn,signOut:mock.signOut}}}));
const invite={id:'i',email:'invitee@example.test',roles:[{role:'qa_officer'}],organization_id:'lab',name:'Lab <A> & Co',slug:'lab-a'};
const account={id:'person',email:invite.email};
function start(path='/join/lab-a?token=token') {
  return render(<MemoryRouter initialEntries={[path]}><Routes>
    <Route path="/join/:orgSlug" element={<JoinOrganization/>}/>
    <Route path="/join" element={<JoinOrganization/>}/>
    <Route path="/auth" element={<Auth/>}/>
  </Routes></MemoryRouter>);
}
describe('single authenticated invitation workflow (#12)',()=>{
  beforeEach(()=>{
    mock.user=null;mock.rpc.mockReset().mockImplementation(async(name:string)=>name==='get_invitation_context'?{data:[invite],error:null}:{data:true,error:null});
    mock.signUp.mockReset();mock.signIn.mockReset();mock.signOut.mockReset();
  });
  afterEach(cleanup);
  it('signs an existing account in and accepts only as that account',async()=>{
    mock.signIn.mockResolvedValue({data:{user:account,session:{}},error:null});
    start();await screen.findByText(invite.name);
    fireEvent.click(screen.getByRole('button',{name:'Already have an account? Sign in'}));
    fireEvent.change(screen.getByLabelText('Password'),{target:{value:'secret123'}});
    fireEvent.click(screen.getByRole('button',{name:'Sign in and join'}));
    await screen.findByRole('link',{name:'Open laboratory'});
    expect(mock.signIn).toHaveBeenCalledWith({email:invite.email,password:'secret123'});
    expect(mock.rpc).toHaveBeenCalledWith('accept_invitation',{_token:'token',_user_id:'person'});
    expect(mock.signUp).not.toHaveBeenCalled();
  });
  it.each(['password','12345678'])('refuses a common new invitation password: %s',async(password)=>{
    start();await screen.findByText(invite.name);
    fireEvent.change(screen.getByLabelText('Password'),{target:{value:password}});
    fireEvent.click(screen.getByRole('button',{name:'Create account and join'}));
    expect(await screen.findByRole('alert')).toHaveTextContent('common password');
    expect(mock.signUp).not.toHaveBeenCalled();
    expect(mock.rpc).not.toHaveBeenCalledWith('accept_invitation',expect.anything());
  });
  it('refuses a non-common new password shorter than 15 characters',async()=>{
    start();await screen.findByText(invite.name);
    fireEvent.change(screen.getByLabelText('Password'),{target:{value:'Abcd-23456789!'}});
    fireEvent.click(screen.getByRole('button',{name:'Create account and join'}));
    expect(await screen.findByRole('alert')).toHaveTextContent('at least 15 characters');
    expect(mock.signUp).not.toHaveBeenCalled();
  });
  it('does not consume the token before a new account has a session',async()=>{
    mock.signUp.mockResolvedValue({data:{user:account,session:null},error:null});
    start();await screen.findByText(invite.name);
    fireEvent.change(screen.getByLabelText('Password'),{target:{value:'synthetic-new-password'}});
    fireEvent.click(screen.getByRole('button',{name:'Create account and join'}));
    await screen.findByText(/Check your email to confirm/);
    expect(mock.rpc).not.toHaveBeenCalledWith('accept_invitation',expect.anything());
    expect(mock.signUp.mock.calls[0][0].options.emailRedirectTo).toContain('/join/lab-a?token=token');
  });
  it('accepts a confirmed signed-in invitee without creating another account',async()=>{
    mock.user=account;start();
    fireEvent.click(await screen.findByRole('button',{name:'Accept invitation'}));
    await screen.findByRole('link',{name:'Open laboratory'});
    expect(mock.signUp).not.toHaveBeenCalled();
    expect(mock.signIn).not.toHaveBeenCalled();
  });
  it('shows the authoritative custom department instead of the legacy analyst enum',async()=>{
    mock.rpc.mockResolvedValue({data:[{...invite,roles:[
      {role:'wet_chemistry_analyst',department_id:'custom',department_name:'Mining <Lab> & QA'},
      {role:'lab_supervisor',department_id:'custom',department_name:'Mining <Lab> & QA'},
      {role:'qa_officer'},
    ]}],error:null});
    start();
    await screen.findByText('Analyst (Mining <Lab> & QA)');
    expect(screen.getByText('Lab Supervisor (Mining <Lab> & QA)')).toBeInTheDocument();
    expect(screen.getByText('QA Officer')).toBeInTheDocument();
    expect(screen.queryByText('Wet Chemistry Analyst')).not.toBeInTheDocument();
  });
  it('does not invent a department label for an unresolved scoped invitation',async()=>{
    mock.rpc.mockResolvedValue({data:[{...invite,roles:[
      {role:'wet_chemistry_analyst',department_id:'unresolved'},
      {role:'microbiology_analyst'},
    ]}],error:null});
    start();
    await screen.findByText('Analyst (Department unavailable)');
    expect(screen.getByText('Microbiology Analyst')).toBeInTheDocument();
  });
  it('requires a different signed-in account to sign out',async()=>{
    mock.user={id:'wrong',email:'different@example.test'};start();
    await screen.findByRole('button',{name:'Sign out of this account'});
    expect(screen.queryByRole('button',{name:'Accept invitation'})).not.toBeInTheDocument();
    expect(mock.rpc).not.toHaveBeenCalledWith('accept_invitation',expect.anything());
  });
  it('refuses an invalid or wrong-laboratory link',async()=>{
    mock.rpc.mockResolvedValue({data:[],error:null});start('/join/wrong?token=token');
    await screen.findByText(/This invitation is invalid/);
    expect(mock.rpc).toHaveBeenCalledWith('get_invitation_context',{_token:'token',_slug:'wrong'});
    expect(screen.queryByLabelText('Password')).not.toBeInTheDocument();
  });
  it.each([
    { roles: null }, { roles: [] }, { roles: [{ role: 42 }] },
    { roles: [['qa_officer']] }, { roles: [{ role: 'qa_officer' }, null] },
  ])('refuses malformed role data %j', async ({ roles }) => {
    mock.rpc.mockResolvedValue({ data: [{ ...invite, roles }], error: null });
    start();
    await screen.findByText(/This invitation is invalid/);
    expect(screen.queryByLabelText('Password')).not.toBeInTheDocument();
    expect(mock.signIn).not.toHaveBeenCalled();
    expect(mock.signUp).not.toHaveBeenCalled();
  });
  it('routes old invitation links to the same flow, including for signed-in users',async()=>{
    mock.user=account;start('/auth?invitation=token');
    await screen.findByRole('button',{name:'Accept invitation'});
    expect(mock.rpc).toHaveBeenCalledWith('get_invitation_context',{_token:'token'});
  });
  it('explains a department that became inactive without reporting acceptance',async()=>{
    mock.user=account;
    mock.rpc.mockImplementation(async(name:string)=>name==='get_invitation_context'?{data:[invite],error:null}:{data:null,error:{code:'LL012',message:'internal department details'}});
    start();fireEvent.click(await screen.findByRole('button',{name:'Accept invitation'}));
    await screen.findByText('An invited department is no longer active. Contact your laboratory administrator to review the invitation.');
    expect(screen.queryByText('internal department details')).not.toBeInTheDocument();
    expect(screen.queryByRole('link',{name:'Open laboratory'})).not.toBeInTheDocument();
  });
  it('does not report a rejected server acceptance as success',async()=>{
    mock.user=account;mock.rpc.mockImplementation(async(name:string)=>name==='get_invitation_context'?{data:[invite],error:null}:{data:false,error:null});
    start();fireEvent.click(await screen.findByRole('button',{name:'Accept invitation'}));
    await waitFor(()=>expect(screen.getByRole('alert')).toBeInTheDocument());
    expect(screen.queryByRole('link',{name:'Open laboratory'})).not.toBeInTheDocument();
  });
});
