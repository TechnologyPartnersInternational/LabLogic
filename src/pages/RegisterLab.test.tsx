import { afterEach,beforeEach,describe,expect,it,vi } from 'vitest';
import { cleanup,fireEvent,render,screen,waitFor } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import RegisterLab from './RegisterLab';
const mock=vi.hoisted(()=>({rpc:vi.fn(),signUp:vi.fn(),getUser:vi.fn()}));
vi.mock('@/hooks/useAuth',()=>({useAuth:()=>({user:null,profile:null,loading:false,signOut:vi.fn()})}));
vi.mock('@/integrations/supabase/client',()=>({supabase:{rpc:mock.rpc,auth:{signUp:mock.signUp,getUser:mock.getUser}}}));
vi.mock('sonner',()=>({toast:{success:vi.fn(),warning:vi.fn()}}));
function fill(withFood=false){
 render(<MemoryRouter><RegisterLab/></MemoryRouter>);
 fireEvent.change(screen.getByLabelText('Full Name'),{target:{value:'Synthetic Founder'}});
 fireEvent.change(screen.getByLabelText('Work Email'),{target:{value:'founder@synthetic.test'}});
 fireEvent.change(screen.getByLabelText('Password'),{target:{value:'synthetic-password'}});
 fireEvent.click(screen.getByRole('button',{name:'Next'}));
 fireEvent.change(screen.getByLabelText('Laboratory Name'),{target:{value:'Synthetic Lab'}});
 fireEvent.click(screen.getByRole('button',{name:'Next'}));
 fireEvent.click(screen.getByRole('button',{name:/Environmental Laboratory/}));
 if(withFood) fireEvent.click(screen.getByRole('button',{name:/Food & Beverage Laboratory/}));
 fireEvent.click(screen.getByRole('button',{name:'Register Laboratory'}));
}
describe('registration workspace entry point (#11)',()=>{
 beforeEach(()=>vi.resetAllMocks());
 afterEach(cleanup);
 it.each(['password','12345678'])('refuses a common new password before registration: %s',async(password)=>{
   render(<MemoryRouter><RegisterLab/></MemoryRouter>);
   fireEvent.change(screen.getByLabelText('Full Name'),{target:{value:'Synthetic Founder'}});
   fireEvent.change(screen.getByLabelText('Work Email'),{target:{value:'founder@synthetic.test'}});
   fireEvent.change(screen.getByLabelText('Password'),{target:{value:password}});
   fireEvent.click(screen.getByRole('button',{name:'Next'}));
   expect(await screen.findByRole('alert')).toHaveTextContent('common password');
   expect(mock.signUp).not.toHaveBeenCalled();
   expect(mock.rpc).not.toHaveBeenCalled();
 });
 it('refuses a non-common new password shorter than 15 characters',async()=>{
   render(<MemoryRouter><RegisterLab/></MemoryRouter>);
   fireEvent.change(screen.getByLabelText('Full Name'),{target:{value:'Synthetic Founder'}});
   fireEvent.change(screen.getByLabelText('Work Email'),{target:{value:'founder@synthetic.test'}});
   fireEvent.change(screen.getByLabelText('Password'),{target:{value:'Abcd-23456789!'}});
   fireEvent.click(screen.getByRole('button',{name:'Next'}));
   expect(await screen.findByRole('alert')).toHaveTextContent('at least 15 characters');
   expect(mock.signUp).not.toHaveBeenCalled();
   expect(mock.rpc).not.toHaveBeenCalled();
 });
 it('rejects a known duplicate before auth signup',async()=>{
   mock.rpc.mockResolvedValue({data:[{name:'Existing Lab'}],error:null});
   fill();
   expect(await screen.findByRole('alert')).toHaveTextContent('already in use');
   expect(mock.signUp).not.toHaveBeenCalled();
 });
 it('pauses for email confirmation rather than writing without a session',async()=>{
   mock.rpc.mockResolvedValue({data:[],error:null});
   mock.signUp.mockResolvedValue({data:{user:{id:'actor'},session:null},error:null});
   fill();
   expect(await screen.findByText(/No laboratory has been created yet/)).toBeInTheDocument();
   expect(mock.rpc).toHaveBeenCalledTimes(1);
   expect(screen.getByRole('button',{name:'Register Laboratory'})).toBeDisabled();
 });
 it('merges multiple packs into shared section identities without losing either pack’s analyte groups',async()=>{
   mock.rpc.mockResolvedValueOnce({data:[],error:null}).mockResolvedValueOnce({data:'lab',error:null});
   mock.signUp.mockResolvedValue({data:{user:{id:'actor'},session:{user:{id:'actor'}}},error:null});
   mock.getUser.mockResolvedValue({data:{user:{id:'actor'}},error:null});
   fill(true);
   expect(await screen.findByRole('link',{name:'Open laboratory'})).toBeInTheDocument();
   const [,args]=mock.rpc.mock.calls[1];
   expect(args._packs).toEqual(['environmental','food_beverage']);
   expect(args._departments.map((d:{slug:string})=>d.slug).sort()).toEqual(['instrumentation','microbiology','wet-chemistry']);
   const wet=args._departments.find((d:{slug:string})=>d.slug==='wet-chemistry');
   expect(wet.analyte_groups).toEqual(expect.arrayContaining([expect.objectContaining({key:'anions'}),expect.objectContaining({key:'proximate_composition'})]));
 });
 it('sends all selected departments and packs in one actor-bound RPC',async()=>{
   mock.rpc.mockResolvedValueOnce({data:[],error:null}).mockResolvedValueOnce({data:'lab',error:null});
   mock.signUp.mockResolvedValue({data:{user:{id:'actor'},session:{user:{id:'actor'}}},error:null});
   mock.getUser.mockResolvedValue({data:{user:{id:'actor'}},error:null});
   fill();
   expect(await screen.findByRole('link',{name:'Open laboratory'})).toHaveAttribute('href','/');
   expect(mock.rpc).toHaveBeenCalledTimes(2);
   expect(mock.rpc).toHaveBeenLastCalledWith('register_laboratory_workspace',expect.objectContaining({
     _user_id:'actor',_org_name:'Synthetic Lab',_org_slug:'synthetic-lab',_packs:['environmental'],
     _departments:expect.arrayContaining([expect.objectContaining({slug:'wet-chemistry'}),expect.objectContaining({slug:'instrumentation'}),expect.objectContaining({slug:'microbiology'})])
   }));
   await waitFor(()=>expect(mock.getUser).toHaveBeenCalledTimes(1));
 });
});
