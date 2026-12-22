import {afterEach,beforeEach,describe,expect,it,vi} from 'vitest';
import {act,cleanup,fireEvent,render,screen,waitFor} from '@testing-library/react';
import {IssuedCertificateDialog} from './IssuedCertificateDialog';
import {webcrypto} from 'node:crypto';
import {toast} from 'sonner';
const state=vi.hoisted(()=>({rpc:vi.fn(),invoke:vi.fn(),getUser:vi.fn(),from:vi.fn(),auth:{user:{id:'qa'},profile:{id:'qa',organization_id:'lab'},isQaOfficer:true,isLabSupervisor:false,isAdmin:false}}));
vi.mock('@/hooks/useAuth',()=>({useAuth:()=>state.auth}));
vi.mock('@/integrations/supabase/client',()=>({supabase:{rpc:state.rpc,functions:{invoke:state.invoke},auth:{getUser:state.getUser},from:state.from}}));
vi.mock('sonner',()=>({toast:{error:vi.fn()}}));
const project='f3300000-0000-4000-8000-000000000008';
const original=JSON.stringify({number:'COA-F3300000000040008000000000000008',version:1,include_calculated:true,
  retrieved_by:'qa',organization_id:'lab',project_id:project,issuer_name:'Synthetic QA',
  issued_at:'2026-12-12T13:00:00Z',release_date:'2026-12-12',pdf_base64:btoa('%PDF-1.4\nsynthetic'),pdf_sha256:'56eff5be559c9c48e89e6f7763f8b9f6f08183a7b80c8b87e72b98b0f9dd3629'});
describe('certificate issuance entry point',()=>{
 beforeEach(()=>{
   state.auth={user:{id:'qa'},profile:{id:'qa',organization_id:'lab'},isQaOfficer:true,isLabSupervisor:false,isAdmin:false};
   state.rpc.mockReset();state.invoke.mockReset();state.getUser.mockReset();state.from.mockReset();
   state.getUser.mockResolvedValue({data:{user:{id:'qa'}},error:null});
   state.from.mockReturnValue({select:()=>({eq:()=>({single:async()=>({data:{organization_id:'lab'},error:null})})})});
   state.invoke.mockResolvedValue({data:{number:'COA-F3300000000040008000000000000008'},error:null});
   vi.stubGlobal('crypto',webcrypto);
   vi.stubGlobal('URL',Object.assign(class extends URL {},{createObjectURL:vi.fn(()=> 'blob:synthetic'),revokeObjectURL:vi.fn()}));
   vi.spyOn(HTMLAnchorElement.prototype,'click').mockImplementation(()=>{});
 });
 afterEach(()=>{cleanup();vi.restoreAllMocks();vi.unstubAllGlobals();});
 function open(){render(<IssuedCertificateDialog projectId={project}/>);fireEvent.click(screen.getByRole('button',{name:'Issued certificate'}));}
 it('requires explicit reporting choice and authorization, then retrieves the original from the database',async()=>{
   state.rpc.mockResolvedValueOnce({data:null,error:null}).mockResolvedValueOnce({data:original,error:null}).mockResolvedValueOnce({data:original,error:null});
   open();
   const issue=screen.getByRole('button',{name:'Authorize and store original'});
   expect(issue).toBeDisabled();
   fireEvent.click(screen.getByRole('radio',{name:'Include and label calculated results'}));
   expect(issue).toBeDisabled();
   fireEvent.click(screen.getByRole('checkbox'));
   fireEvent.click(issue);
   await waitFor(()=>expect(screen.getByRole('status')).toHaveTextContent('Stored original retrieved'));
   expect(state.invoke).toHaveBeenCalledWith('issue-certificate',{body:{projectId:project,includeCalculated:true,confirmAuthorization:true,expectedActor:'qa',expectedLab:'lab'}});
   expect(state.rpc).toHaveBeenCalledTimes(3);
   expect(state.rpc).toHaveBeenLastCalledWith('get_issued_certificate_for_actor',{_expected_actor:'qa',_expected_lab:'lab',_project_id:project,_version:1});
   expect(screen.getByRole('status')).toHaveTextContent('Authorized by: Synthetic QA');
   expect(HTMLAnchorElement.prototype.click).toHaveBeenCalledTimes(1);
   // The delayed cleanup must not consult a replacement global URL after download.
   const revoke=URL.revokeObjectURL;
   vi.unstubAllGlobals();
   await waitFor(()=>expect(revoke).toHaveBeenCalledTimes(1),{timeout:2000});
   expect(revoke).toHaveBeenCalledWith('blob:synthetic');
 });
 it('retrieves an existing original without rendering or issuing again',async()=>{
   state.rpc.mockResolvedValue({data:original,error:null});
   open();
   fireEvent.click(screen.getByRole('button',{name:'Retrieve stored original'}));
   await waitFor(()=>expect(screen.getByRole('status')).toHaveTextContent('Stored original retrieved'));
   expect(state.invoke).not.toHaveBeenCalled();
 });
 it('does not treat a pre-existing original as a new issuance or download the opposite scope',async()=>{
   state.rpc.mockResolvedValue({data:original,error:null});
   open();
   fireEvent.click(screen.getByRole('radio',{name:'Exclude calculated results under the applicable laboratory policy'}));
   fireEvent.click(screen.getByRole('checkbox'));
   fireEvent.click(screen.getByRole('button',{name:'Authorize and store original'}));
   await waitFor(()=>expect(screen.getByRole('status')).toHaveTextContent('No certificate was issued or changed'));
   expect(state.invoke).not.toHaveBeenCalled();
   expect(HTMLAnchorElement.prototype.click).not.toHaveBeenCalled();
   expect(screen.getByRole('button',{name:'Authorize and store original'})).toBeDisabled();
   fireEvent.click(screen.getByRole('button',{name:'Retrieve stored original'}));
   await waitFor(()=>expect(screen.getByRole('status')).toHaveTextContent('Stored original retrieved'));
   expect(HTMLAnchorElement.prototype.click).toHaveBeenCalledTimes(1);
 });
 it('retrieves latest evidence before a reasoned scope-only amendment and retrieves the new immutable version',async()=>{
   const latest=JSON.stringify({...JSON.parse(original),include_calculated:true});
   const amended=JSON.stringify({...JSON.parse(original),version:2,include_calculated:false});
   state.rpc.mockResolvedValueOnce({data:latest,error:null}).mockResolvedValueOnce({data:latest,error:null}).mockResolvedValueOnce({data:amended,error:null}).mockResolvedValueOnce({data:amended,error:null});
   open();
   fireEvent.click(screen.getByRole('button',{name:'Retrieve latest issued version'}));
   await screen.findByText('Reporting-scope amendment to version 1');
   const issue=screen.getByRole('button',{name:'Authorize amended certificate'});
   expect(issue).toBeDisabled();
   fireEvent.click(screen.getByRole('radio',{name:'Exclude calculated results under the applicable laboratory policy'}));
   fireEvent.change(screen.getByLabelText('Amendment reason'),{target:{value:'Correct reporting scope'}});
   expect(issue).toBeDisabled();
   fireEvent.click(screen.getByRole('checkbox',{name:/I authorize this reporting-scope amendment/}));
   expect(issue).not.toBeDisabled();
   fireEvent.change(screen.getByLabelText('Amendment reason'),{target:{value:'Correct reporting scope again'}});
   expect(issue).toBeDisabled();
   fireEvent.change(screen.getByLabelText('Amendment reason'),{target:{value:'Correct reporting scope'}});
   fireEvent.click(screen.getByRole('checkbox',{name:/I authorize this reporting-scope amendment/}));
   fireEvent.click(issue);
   await waitFor(()=>expect(screen.getByRole('status')).toHaveTextContent('version 2'));
   expect(state.invoke).toHaveBeenCalledWith('issue-certificate',{body:{projectId:project,includeCalculated:false,confirmAuthorization:true,expectedActor:'qa',expectedLab:'lab',expectedVersion:1,amendmentReason:'Correct reporting scope'}});
   expect(state.rpc).toHaveBeenLastCalledWith('get_issued_certificate_for_actor',{_expected_actor:'qa',_expected_lab:'lab',_project_id:project,_version:2});
   expect(HTMLAnchorElement.prototype.click).toHaveBeenCalledTimes(2);
 });
 it('allows an assigned non-QA supervisor to retrieve the original without becoming an issuer',async()=>{
   // Use a genuinely distinct reader identity, not the QA actor with a flipped flag.
   state.auth={user:{id:'reader'},profile:{id:'reader',organization_id:'lab'},isQaOfficer:false,isLabSupervisor:true,isAdmin:false};
   state.getUser.mockResolvedValue({data:{user:{id:'reader'}},error:null});
   const readerArtifact=JSON.stringify({...JSON.parse(original),retrieved_by:'reader'});
   state.rpc.mockResolvedValue({data:readerArtifact,error:null});
   open();
   expect(screen.queryByRole('button',{name:'Authorize and store original'})).not.toBeInTheDocument();
   fireEvent.click(screen.getByRole('button',{name:'Retrieve stored original'}));
   await waitFor(()=>expect(screen.getByRole('status')).toHaveTextContent('Stored original retrieved'));
   expect(state.invoke).not.toHaveBeenCalled();
   expect(state.rpc).toHaveBeenCalledTimes(2);
   expect(state.rpc).toHaveBeenLastCalledWith('get_issued_certificate_for_actor',{_expected_actor:'reader',_expected_lab:'lab',_project_id:project,_version:1});
   expect(screen.getByRole('status')).toHaveTextContent('Authorized by: Synthetic QA');
   expect(HTMLAnchorElement.prototype.click).toHaveBeenCalledTimes(1);
   state.rpc.mockResolvedValue({data:original,error:null});
   fireEvent.click(screen.getByRole('button',{name:'Retrieve stored original'}));
   await waitFor(()=>expect(state.rpc).toHaveBeenCalledTimes(3));
   await waitFor(()=>expect(screen.getByRole('button',{name:'Retrieve stored original'})).toBeEnabled());
   expect(HTMLAnchorElement.prototype.click).toHaveBeenCalledTimes(1);
 });
 it('refuses artifacts from a different identity, project or requested version',async()=>{
   for(const patch of [{retrieved_by:'other'},{organization_id:'other'},{project_id:'other'},
      {number:'COA-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'},{version:2},{issuer_name:''},
      {pdf_sha256:null},{pdf_sha256:'0'.repeat(64)},{pdf_base64:btoa('%PDF-1.4\naltered')}]){
     state.rpc.mockResolvedValue({data:JSON.stringify({...JSON.parse(original),...patch}),error:null});
     open();
     fireEvent.click(screen.getByRole('button',{name:'Retrieve stored original'}));
     await waitFor(()=>expect(screen.getByRole('button',{name:'Retrieve stored original'})).not.toBeDisabled());
     expect(HTMLAnchorElement.prototype.click).not.toHaveBeenCalled();
     cleanup();
   }
 });

 it('does not deliver an abandoned retrieval after switching project and returning',async()=>{
   let resolve!: (value:{data:string;error:null})=>void;
   state.rpc.mockReturnValueOnce(new Promise(r=>{resolve=r;}));
   const view=render(<IssuedCertificateDialog projectId={project}/>);
   fireEvent.click(screen.getByRole('button',{name:'Issued certificate'}));
   fireEvent.click(screen.getByRole('button',{name:'Retrieve stored original'}));
   await waitFor(()=>expect(state.rpc).toHaveBeenCalledTimes(1));
   view.rerender(<IssuedCertificateDialog projectId="f3300000-0000-4000-8000-000000000009"/>);
   view.rerender(<IssuedCertificateDialog projectId={project}/>);
   await act(async()=>{resolve({data:original,error:null});});
   expect(HTMLAnchorElement.prototype.click).not.toHaveBeenCalled();
 });
 it('does not issue after the initial lookup returns to a superseded QA authorization',async()=>{
   let resolve!: (value:{data:null;error:null})=>void;
   state.rpc.mockReturnValueOnce(new Promise(r=>{resolve=r;}));
   const view=render(<IssuedCertificateDialog projectId={project}/>);
   fireEvent.click(screen.getByRole('button',{name:'Issued certificate'}));
   fireEvent.click(screen.getByRole('radio',{name:'Include and label calculated results'}));
   fireEvent.click(screen.getByRole('checkbox'));
   fireEvent.click(screen.getByRole('button',{name:'Authorize and store original'}));
   await waitFor(()=>expect(state.rpc).toHaveBeenCalledTimes(1));
   state.auth.isQaOfficer=false;
   state.auth.isLabSupervisor=true;
   view.rerender(<IssuedCertificateDialog projectId={project}/>);
   await act(async()=>{resolve({data:null,error:null});});
   expect(state.invoke).not.toHaveBeenCalled();
   expect(HTMLAnchorElement.prototype.click).not.toHaveBeenCalled();
 });
 it('withholds verified bytes if current department or role access is revoked before delivery',async()=>{
   state.rpc.mockResolvedValueOnce({data:original,error:null}).mockResolvedValueOnce({data:null,error:{message:'denied'}});
   open();
   fireEvent.click(screen.getByRole('button',{name:'Retrieve stored original'}));
   await waitFor(()=>expect(state.rpc).toHaveBeenCalledTimes(2));
   await waitFor(()=>expect(screen.getByRole('button',{name:'Retrieve stored original'})).toBeEnabled());
   expect(HTMLAnchorElement.prototype.click).not.toHaveBeenCalled();
   expect(state.invoke).not.toHaveBeenCalled();
 });
 it('rechecks the exact selected version rather than substituting a newer latest version',async()=>{
   const amended=JSON.stringify({...JSON.parse(original),version:2,include_calculated:false});
   state.rpc.mockResolvedValueOnce({data:original,error:null}).mockResolvedValueOnce({data:amended,error:null});
   open();
   fireEvent.click(screen.getByRole('button',{name:'Retrieve latest issued version'}));
   await waitFor(()=>expect(state.rpc).toHaveBeenCalledTimes(2));
   await waitFor(()=>expect(screen.getByRole('button',{name:'Retrieve latest issued version'})).toBeEnabled());
   expect(state.rpc).toHaveBeenLastCalledWith('get_issued_certificate_for_actor',{_expected_actor:'qa',_expected_lab:'lab',_project_id:project,_version:1});
   expect(HTMLAnchorElement.prototype.click).not.toHaveBeenCalled();
   expect(screen.queryByText('Reporting-scope amendment to version 1')).not.toBeInTheDocument();
 });
 it('does not expose untrusted thrown transport or JSON error text',async()=>{
   for(const reply of [new Error('private provider token <script>'), {data:'invalid private JSON <script>',error:null}]){
     if(reply instanceof Error) state.rpc.mockRejectedValueOnce(reply);
     else state.rpc.mockResolvedValueOnce(reply);
     open();
     fireEvent.click(screen.getByRole('button',{name:'Retrieve stored original'}));
     await waitFor(()=>expect(toast.error).toHaveBeenLastCalledWith('Certificate could not be verified or retrieved. Refresh and check the stored certificate and your access before retrying.'));
     await waitFor(()=>expect(screen.getByRole('button',{name:'Retrieve stored original'})).toBeEnabled());
     expect(HTMLAnchorElement.prototype.click).not.toHaveBeenCalled();
     cleanup();
     vi.mocked(toast.error).mockClear();
   }
 });
 it('does not expose administrator archive workbook to a QA-only certificate reader',async()=>{
   state.rpc.mockResolvedValue({data:original,error:null});
   open();
   fireEvent.click(screen.getByRole('button',{name:'Retrieve stored original'}));
   await screen.findByText(/Stored original retrieved/);
   expect(screen.queryByRole('button',{name:/Export companion workbook/})).not.toBeInTheDocument();
   expect(state.rpc).toHaveBeenCalledTimes(2);
 });
 it('refuses the workbook before fetching the archive if administrator authorization is revoked',async()=>{
   state.auth.isAdmin=true;
   state.rpc.mockResolvedValue({data:original,error:null});
   state.from.mockImplementation((table:string)=>table==='user_roles'
     ? {select:()=>({eq:()=>({eq:()=>({eq:()=>({limit:()=>({maybeSingle:async()=>({data:null,error:null})})})})})})}
     : {select:()=>({eq:()=>({single:async()=>({data:{organization_id:'lab'},error:null})})})});
   open();
   fireEvent.click(screen.getByRole('button',{name:'Retrieve stored original'}));
   const workbook=await screen.findByRole('button',{name:'Export companion workbook for version 1'});
   expect(workbook).not.toBeDisabled();
   fireEvent.click(workbook);
   await waitFor(()=>expect(toast.error).toHaveBeenLastCalledWith('Workbook archive authorization changed'));
   expect(state.rpc).toHaveBeenCalledTimes(2);
   expect(HTMLAnchorElement.prototype.click).toHaveBeenCalledTimes(1);
 });
 it('does not expose first issuance to a non-QA actor',()=>{
   state.auth.isQaOfficer=false;
   open();
   expect(screen.queryByRole('button',{name:'Authorize and store original'})).not.toBeInTheDocument();
 });
});
