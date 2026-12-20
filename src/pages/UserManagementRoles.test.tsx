import { cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import type { ReactNode } from 'react';
import UserManagement from './UserManagement';

const fixture = vi.hoisted(() => ({
  staff: [] as Array<{id:string; email:string; full_name:string; created_at:string; deactivated_at?:string|null; roles:Array<{id:string; role:string; department_id:string|null; lab_section:string|null}>}>,
  invitations: [] as Array<{id:string; email:string; created_at:string; expires_at:string; roles:Array<{role:string}>}>,
  fetching: false,
  identity: { userId: 'admin', orgId: 'lab' },
  mutate: vi.fn(),
}));
vi.mock('@/hooks/useAuth',()=>({useAuth:()=>({isAdmin:true,refreshProfile:vi.fn()})}));
vi.mock('@/hooks/useCommercialScope',()=>({useCommercialScope:()=>({enabled:true,...fixture.identity,key:[fixture.identity.userId,fixture.identity.orgId]}),requireCommercialIdentity:vi.fn()}));
vi.mock('@/hooks/useDepartments',()=>({useDepartments:()=>({data:[
  {id:'wet',slug:'wet-chemistry',name:'Wet chemistry',is_active:true},
  {id:'custom',slug:'custom-mining-lab',name:'Mining',is_active:true},
  {id:'inactive',slug:'inactive',name:'Inactive',is_active:false},
]})}));
vi.mock('@/integrations/supabase/client',()=>({supabase:{}}));
vi.mock('@/components/admin/LabSettingsCard',()=>({LabSettingsCard:()=>null}));
vi.mock('@/components/admin/ComplianceDocumentsCard',()=>({ComplianceDocumentsCard:()=>null}));
vi.mock('@tanstack/react-query',()=>({
  useQuery:({queryKey}:{queryKey:string[]})=>({data:queryKey[0]==='users-with-roles'?fixture.staff:queryKey[0]==='pending-invitations'?fixture.invitations:[],isLoading:false,isFetching:fixture.fetching,isError:false}),
  useMutation:()=>({mutate:fixture.mutate,isPending:false}),
  useQueryClient:()=>({invalidateQueries:vi.fn()}),
}));
// Native selects make this test focus on the actual page's filtering, current
// staff selection and mutation dispatch, independent of Radix popover geometry.
vi.mock('@/components/ui/select',()=>({
  Select:({children,value,onValueChange,disabled}:{children:ReactNode;value:string;onValueChange:(value:string)=>void;disabled?:boolean})=>
    <select value={value} onChange={e=>onValueChange(e.target.value)} disabled={disabled}><option value="">Choose</option>{children}</select>,
  SelectTrigger:()=>null,SelectValue:()=>null,
  SelectContent:({children}:{children:ReactNode})=><>{children}</>,
  SelectItem:({children,value}:{children:ReactNode;value:string})=><option value={value}>{children}</option>,
}));

describe('Staff assignment controls (#16)',()=>{
  beforeEach(()=>{
    fixture.fetching=false;fixture.mutate.mockReset();fixture.identity={userId:'admin',orgId:'lab'};
    fixture.invitations=[];
    fixture.staff=[{id:'admin',email:'admin@synthetic.test',full_name:'Synthetic administrator',created_at:'2026-12-16T00:00:00Z',
      roles:[{id:'a',role:'admin',department_id:null,lab_section:null},{id:'w',role:'wet_chemistry_analyst',department_id:'wet',lab_section:'wet_chemistry'}]}];
  });
  afterEach(()=>{cleanup();vi.restoreAllMocks();});
  it('protects the last administrator and offers only unassigned active department roles',()=>{
    render(<UserManagement/>);
    expect(screen.getByRole('button',{name:'Remove Administrator from Synthetic administrator'})).toBeDisabled();
    fireEvent.click(screen.getByRole('button',{name:'Add Role'}));
    const dialog=within(screen.getByRole('dialog',{name:'Assign Role'}));
    expect(dialog.queryByRole('option',{name:'Administrator'})).not.toBeInTheDocument();
    expect(dialog.getByRole('option',{name:'QA Officer'})).toBeInTheDocument();
    fireEvent.change(dialog.getByRole('combobox'),{target:{value:'analyst'}});
    expect(dialog.queryByRole('option',{name:'Wet chemistry'})).not.toBeInTheDocument();
    expect(dialog.queryByRole('option',{name:'Inactive'})).not.toBeInTheDocument();
    fireEvent.change(dialog.getAllByRole('combobox')[1],{target:{value:'custom'}});
    fireEvent.click(dialog.getByRole('button',{name:'Assign Role'}));
    expect(fixture.mutate).toHaveBeenCalledWith({userId:'admin',role:'wet_chemistry_analyst',departmentId:'custom'});
  });
  it('confirms an allowed staff role removal and does not dispatch when cancelled',()=>{
    const confirm=vi.spyOn(window,'confirm').mockReturnValue(false);
    render(<UserManagement/>);
    const remove=screen.getByRole('button',{name:'Remove Analyst (Wet chemistry) from Synthetic administrator'});
    expect(remove).toBeEnabled();
    fireEvent.click(remove);
    expect(confirm).toHaveBeenCalledWith('Remove Analyst (Wet chemistry) from Synthetic administrator?');
    expect(fixture.mutate).not.toHaveBeenCalled();
    confirm.mockReturnValue(true);
    fireEvent.click(remove);
    expect(fixture.mutate).toHaveBeenCalledWith({roleId:'w',targetUserId:'admin'});
  });
  it('does not dispatch a role that became assigned after opening the dialog',()=>{
    const view=render(<UserManagement/>);
    fireEvent.click(screen.getByRole('button',{name:'Add Role'}));
    const dialog=within(screen.getByRole('dialog',{name:'Assign Role'}));
    fireEvent.change(dialog.getByRole('combobox'),{target:{value:'qa_officer'}});
    expect(dialog.getByRole('button',{name:'Assign Role'})).toBeEnabled();
    fixture.staff=[{...fixture.staff[0],roles:[...fixture.staff[0].roles,{id:'q',role:'qa_officer',department_id:null,lab_section:null}]}];
    view.rerender(<UserManagement/>);
    expect(dialog.getByRole('button',{name:'Assign Role'})).toBeDisabled();
    fireEvent.click(dialog.getByRole('button',{name:'Assign Role'}));
    expect(fixture.mutate).not.toHaveBeenCalled();
  });
  it('cancels a staff deactivation even after a reason has been entered',()=>{
    fixture.staff.push({id:'qa',email:'qa@synthetic.test',full_name:'Synthetic QA',created_at:'2026-12-16T00:00:00Z',roles:[{id:'q',role:'qa_officer',department_id:null,lab_section:null}]});
    render(<UserManagement/>);
    fireEvent.click(screen.getByRole('button',{name:'Deactivate Synthetic QA'}));
    const dialog=within(screen.getByRole('dialog',{name:'Deactivate staff access'}));
    fireEvent.change(dialog.getByRole('textbox'),{target:{value:'Synthetic reason'}});
    expect(dialog.getByRole('button',{name:'Confirm deactivation'})).toBeEnabled();
    fireEvent.click(dialog.getByRole('button',{name:'Cancel'}));
    expect(fixture.mutate).not.toHaveBeenCalled();
    expect(screen.getByRole('button',{name:'Deactivate Synthetic QA'})).toBeEnabled();
  });
  it('requires a reason and blocks self-deactivation and inactive staff assignments',()=>{
    fixture.staff.push({id:'qa',email:'qa@synthetic.test',full_name:'Synthetic QA',created_at:'2026-12-16T00:00:00Z',roles:[{id:'q',role:'qa_officer',department_id:null,lab_section:null}]});
    const view=render(<UserManagement/>);
    expect(screen.getByRole('button',{name:'Deactivate Synthetic administrator'})).toBeDisabled();
    fireEvent.click(screen.getByRole('button',{name:'Deactivate Synthetic QA'}));
    const dialog=within(screen.getByRole('dialog',{name:'Deactivate staff access'}));
    expect(dialog.getByRole('button',{name:'Confirm deactivation'})).toBeDisabled();
    fireEvent.change(dialog.getByRole('textbox'),{target:{value:'Left the laboratory'}});
    fireEvent.click(dialog.getByRole('button',{name:'Confirm deactivation'}));
    expect(fixture.mutate).toHaveBeenCalledWith({staffId:'qa',reason:'Left the laboratory'});
    fixture.staff=[fixture.staff[0],{...fixture.staff[1],deactivated_at:'2026-12-17T00:00:00Z',roles:[]}];
    view.rerender(<UserManagement/>);
    expect(dialog.getByRole('button',{name:'Confirm deactivation'})).toBeDisabled();
  });
});

describe('Invitation draft identity (#12)',()=>{
  beforeEach(()=>{
    fixture.fetching=false;fixture.mutate.mockReset();fixture.identity={userId:'admin',orgId:'lab'};
    fixture.staff=[];fixture.invitations=[];
  });
  afterEach(()=>{cleanup();vi.restoreAllMocks();});
  it('confirms cancellation of the named pending invitation',()=>{
    fixture.invitations=[{id:'invite1',email:'pending@synthetic.test',created_at:'2026-12-16T00:00:00Z',expires_at:'2026-12-23T00:00:00Z',roles:[{role:'qa_officer'}]}];
    const confirm=vi.spyOn(window,'confirm').mockReturnValue(false);
    render(<UserManagement/>);
    const cancel=screen.getByRole('button',{name:'Cancel invitation for pending@synthetic.test'});
    fireEvent.click(cancel);
    expect(confirm).toHaveBeenCalledWith('Cancel this invitation?');
    expect(fixture.mutate).not.toHaveBeenCalled();
    confirm.mockReturnValue(true);
    fireEvent.click(cancel);
    expect(fixture.mutate).toHaveBeenCalledWith('invite1');
  });
  it('dispatches an immutable caller/laboratory binding and refuses a stale dialog',()=>{
    const view=render(<UserManagement/>);
    fireEvent.click(screen.getByRole('button',{name:'Invite User'}));
    const dialog=within(screen.getByRole('dialog',{name:'Invite New User'}));
    fireEvent.change(dialog.getByPlaceholderText('user@example.com'),{target:{value:'staff@synthetic.test'}});
    fireEvent.change(dialog.getByRole('combobox'),{target:{value:'qa_officer'}});
    fireEvent.click(dialog.getByRole('button',{name:'Add Role to Invitation'}));
    const send=dialog.getByRole('button',{name:'Send Invitation'});
    expect(send).toBeEnabled();
    fireEvent.click(send);
    expect(fixture.mutate).toHaveBeenCalledWith({
      email:'staff@synthetic.test',roles:[{role:'qa_officer',lab_section:undefined,department_id:undefined}],
      expectedIdentity:{userId:'admin',orgId:'lab'},
    });
    fixture.mutate.mockClear();
    fixture.identity={userId:'another-admin',orgId:'another-lab'};
    view.rerender(<UserManagement/>);
    expect(send).toBeDisabled();
    fireEvent.click(send);
    expect(fixture.mutate).not.toHaveBeenCalled();
    fireEvent.click(dialog.getByRole('button',{name:'Cancel'}));
    fireEvent.click(screen.getByRole('button',{name:'Invite User'}));
    const reopened=within(screen.getByRole('dialog',{name:'Invite New User'}));
    expect(reopened.getByPlaceholderText('user@example.com')).toHaveValue('');
    expect(reopened.getByRole('button',{name:'Send Invitation'})).toBeDisabled();
  });
});
