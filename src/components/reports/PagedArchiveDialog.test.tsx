import {afterEach,beforeEach,describe,expect,it,vi} from 'vitest';
import {act,cleanup,fireEvent,render,screen,waitFor} from '@testing-library/react';
import {PagedArchiveDialog} from './PagedArchiveDialog';
import {webcrypto} from 'node:crypto';
const state=vi.hoisted(()=>({
 rpc:vi.fn(),getUser:vi.fn(),from:vi.fn(),download:vi.fn(),adminGrant:vi.fn(),
 auth:{user:{id:'admin'},profile:{id:'admin',organization_id:'lab'},isAdmin:true},
}));
vi.mock('@/hooks/useAuth',()=>({useAuth:()=>state.auth}));
vi.mock('@/integrations/supabase/client',()=>({supabase:{rpc:state.rpc,auth:{getUser:state.getUser},from:state.from,storage:{from:(bucket:string)=>({download:state.download,getPublicUrl:(path:string)=>({data:{publicUrl:'https://synthetic.test/storage/v1/object/public/'+bucket+'/'+path}})})}}}));
vi.mock('sonner',()=>({toast:{success:vi.fn()}}));
const first={schema_version:1,archive_type:'laboratory_operational_page',exported_by:'admin',organization_id:'lab',
 collection:'projects',after:null,page_size:1,total_count:2,has_more:true,next_cursor:'a',
 records:[{key:'a',record:{id:'a',organization_id:'lab'}}],coverage:{full_database_backup:false,cross_page_snapshot:false}};
describe('large collection export entry point',()=>{
 beforeEach(()=>{
  state.auth={user:{id:'admin'},profile:{id:'admin',organization_id:'lab'},isAdmin:true};
  state.rpc.mockReset();state.getUser.mockReset();state.from.mockReset();state.download.mockReset();
  state.getUser.mockResolvedValue({data:{user:{id:'admin'}},error:null});
  state.adminGrant.mockReset();
  state.adminGrant.mockResolvedValue({data:{role:'admin'},error:null});
  state.from.mockImplementation((table:string)=> {
    if(table==='user_roles'){
      const query={eq:()=>query,limit:()=>query,maybeSingle:state.adminGrant};
      return {select:()=>query};
    }
    return {select:()=>({eq:()=>({single:async()=>({data:{organization_id:'lab'},error:null})})})};
  });
  vi.stubGlobal('crypto',webcrypto);
  vi.stubGlobal('URL',Object.assign(class extends URL {},{createObjectURL:vi.fn(()=> 'blob:synthetic'),revokeObjectURL:vi.fn()}));
  vi.spyOn(HTMLAnchorElement.prototype,'click').mockImplementation(()=>{});
 });
 afterEach(()=>{cleanup();vi.restoreAllMocks();vi.unstubAllGlobals();});
 function open(){render(<PagedArchiveDialog/>);fireEvent.click(screen.getByRole('button',{name:'Export large collections (JSON pages)'}));}
 it('downloads numbered pages and accounts for the complete collection',async()=>{
  state.rpc.mockResolvedValueOnce({data:JSON.stringify(first),error:null})
   .mockResolvedValueOnce({data:JSON.stringify({...first,after:'a',has_more:false,next_cursor:null,records:[{key:'b',record:{id:'b',organization_id:'lab'}}]}),error:null});
  open();fireEvent.click(screen.getByRole('button',{name:'Download page 1'}));
  await screen.findByText('1 of 2 records downloaded');
  fireEvent.click(screen.getByRole('button',{name:'Download page 2'}));
  await screen.findByText('2 of 2 records downloaded — collection complete');
  expect(state.rpc).toHaveBeenLastCalledWith('export_laboratory_archive_page',{_expected_actor:'admin',_expected_lab:'lab',_collection:'projects',_after:'a',_limit:100});
  expect(HTMLAnchorElement.prototype.click).toHaveBeenCalledTimes(2);
   // The delayed cleanup must not consult a replacement global URL after download.
   const revoke=URL.revokeObjectURL;
   vi.unstubAllGlobals();
   await waitFor(()=>expect(revoke).toHaveBeenCalledTimes(2),{timeout:2000});
   expect(revoke).toHaveBeenCalledWith('blob:synthetic');
 });
 it('accepts only one in-flight page request even during rapid repeated confirmation',async()=>{
  let resolvePage!: (v:{data:string;error:null})=>void;
  state.rpc.mockReturnValue(new Promise(resolve=>{resolvePage=resolve;}));
  open();
  const button=screen.getByRole('button',{name:'Download page 1'});
  act(()=>{button.click();button.click();});
  await waitFor(()=>expect(state.rpc).toHaveBeenCalledTimes(1));
  await act(async()=>{resolvePage({data:JSON.stringify(first),error:null});});
  await screen.findByText('1 of 2 records downloaded');
  expect(HTMLAnchorElement.prototype.click).toHaveBeenCalledTimes(1);
  expect(screen.getByRole('button',{name:'Download page 2'})).toBeEnabled();
 });
 it('never exposes a rejected provider exception or malformed JSON and permits a safe retry',async()=>{
  state.rpc.mockRejectedValueOnce(new Error('private archive row: synthetic credential detail'))
   .mockResolvedValueOnce({data:'{"private archive row":',error:null})
   .mockResolvedValueOnce({data:JSON.stringify(first),error:null});
  open();
  const download=()=>fireEvent.click(screen.getByRole('button',{name:'Download page 1'}));
  const safe='Archive page could not be verified or downloaded. No page was delivered; check your access and refresh before retrying.';
  download();
  expect(await screen.findByRole('alert')).toHaveTextContent(safe);
  expect(screen.getByRole('alert')).not.toHaveTextContent(/private archive row|credential detail/);
  expect(HTMLAnchorElement.prototype.click).not.toHaveBeenCalled();
  download();
  await waitFor(()=>expect(state.rpc).toHaveBeenCalledTimes(2));
  expect(await screen.findByRole('alert')).toHaveTextContent(safe);
  expect(HTMLAnchorElement.prototype.click).not.toHaveBeenCalled();
  expect(screen.getByRole('status')).toHaveTextContent('Ready to start');
  download();
  await screen.findByText('1 of 2 records downloaded');
  expect(HTMLAnchorElement.prototype.click).toHaveBeenCalledTimes(1);
 });
 it('does not download a mismatched laboratory response',async()=>{
  state.rpc.mockResolvedValue({data:JSON.stringify({...first,organization_id:'other'}),error:null});
  open();fireEvent.click(screen.getByRole('button',{name:'Download page 1'}));
  await screen.findByRole('alert');
  expect(HTMLAnchorElement.prototype.click).not.toHaveBeenCalled();
 });
 it('discards an in-flight page when the administrative session unmounts, even after re-entry',async()=>{
  let resolvePage!: (v:{data:string;error:null})=>void;
  state.rpc.mockReturnValue(new Promise(resolve=>{resolvePage=resolve;}));
  const view=render(<PagedArchiveDialog/>);
  fireEvent.click(screen.getByRole('button',{name:'Export large collections (JSON pages)'}));
  fireEvent.click(screen.getByRole('button',{name:'Download page 1'}));
  await waitFor(()=>expect(state.rpc).toHaveBeenCalledTimes(1));
  state.auth.isAdmin=false;view.rerender(<PagedArchiveDialog/>);
  state.auth.isAdmin=true;view.rerender(<PagedArchiveDialog/>);
  await act(async()=>{resolvePage({data:JSON.stringify(first),error:null});});
  expect(HTMLAnchorElement.prototype.click).not.toHaveBeenCalled();
  expect(screen.getByRole('button',{name:'Export large collections (JSON pages)'})).toBeInTheDocument();
 });
 it('withholds a page if the live admin grant is revoked while the UI still shows admin',async()=>{
  state.rpc.mockResolvedValue({data:JSON.stringify(first),error:null});
  state.adminGrant.mockResolvedValue({data:null,error:null});
  open();fireEvent.click(screen.getByRole('button',{name:'Download page 1'}));
  await screen.findByRole('alert');
  expect(screen.getByRole('alert')).toHaveTextContent('Archive authorization changed');
  expect(HTMLAnchorElement.prototype.click).not.toHaveBeenCalled();
  expect(screen.getByRole('status')).toHaveTextContent('Ready to start');
  state.adminGrant.mockResolvedValue({data:{role:'admin'},error:null});
  fireEvent.click(screen.getByRole('button',{name:'Download page 1'}));
  await screen.findByText('1 of 2 records downloaded');
 });
 it('does not expose bulk export to QA-only or other non-admin roles',()=>{
  state.auth.isAdmin=false;
  render(<PagedArchiveDialog/>);
  expect(screen.queryByRole('button',{name:'Export large collections (JSON pages)'})).not.toBeInTheDocument();
 });
 it('bounds certificate collections to one PDF per request',async()=>{
  state.rpc.mockResolvedValue({data:JSON.stringify({...first,collection:'issued_certificates',total_count:1,has_more:false,next_cursor:null,records:[{key:'p',record:{project_id:'p',organization_id:'lab',pdf_base64:btoa('%PDF-1.4\nsynthetic'),pdf_sha256:'56eff5be559c9c48e89e6f7763f8b9f6f08183a7b80c8b87e72b98b0f9dd3629'}}]}),error:null});
  open();fireEvent.change(screen.getByLabelText('Collection'),{target:{value:'issued_certificates'}});
  fireEvent.click(screen.getByRole('button',{name:'Download page 1'}));
  await waitFor(()=>expect(state.rpc).toHaveBeenCalledWith('export_laboratory_archive_page',{_expected_actor:'admin',_expected_lab:'lab',_collection:'issued_certificates',_after:null,_limit:1}));
  await screen.findByText('1 of 1 records downloaded — collection complete');
 });

 it('rejects a corrupt certificate before downloading or advancing the page',async()=>{
  state.rpc.mockResolvedValue({data:JSON.stringify({...first,collection:'issued_certificates',page_size:1,total_count:1,has_more:false,next_cursor:null,records:[{key:'p',record:{project_id:'p',organization_id:'lab',pdf_base64:btoa('%PDF-1.4\nsynthetic'),pdf_sha256:'0'.repeat(64)}}]}),error:null});
  open();fireEvent.change(screen.getByLabelText('Collection'),{target:{value:'issued_certificates'}});
  fireEvent.click(screen.getByRole('button',{name:'Download page 1'}));
  await screen.findByRole('alert');
  expect(HTMLAnchorElement.prototype.click).not.toHaveBeenCalled();
  expect(screen.getByRole('button',{name:'Download page 1'})).not.toBeDisabled();
 });
 it('archives compliance metadata and exact bytes only after a second authorized page read',async()=>{
  const record={key:'doc',record:{id:'doc',organization_id:'lab',file_url:'lab/record.pdf',updated_at:'v1'}};
  const payload=JSON.stringify({...first,collection:'compliance_documents',total_count:1,has_more:false,next_cursor:null,records:[record]});
  state.rpc.mockResolvedValue({data:payload,error:null});
  const bytes=new Uint8Array([37,80,68,70]);
  state.download.mockResolvedValue({data:{size:4,type:'application/pdf',arrayBuffer:async()=>bytes.buffer},error:null});
  vi.stubGlobal('crypto',{subtle:{digest:vi.fn(async()=>new Uint8Array(32).buffer)}});
  open();fireEvent.change(screen.getByLabelText('Collection'),{target:{value:'compliance_documents'}});
  fireEvent.click(screen.getByRole('button',{name:'Download page 1'}));
  await screen.findByText('1 of 1 records downloaded — collection complete');
  expect(state.download).toHaveBeenCalledTimes(1);
  expect(state.download).toHaveBeenCalledWith('lab/record.pdf');
  expect(state.rpc).toHaveBeenCalledTimes(2);
  expect(state.rpc).toHaveBeenLastCalledWith('export_laboratory_archive_page',{_expected_actor:'admin',_expected_lab:'lab',_collection:'compliance_documents',_after:null,_limit:1});
  expect(HTMLAnchorElement.prototype.click).toHaveBeenCalledTimes(1);
 });
 it('never follows a legacy external reference or fetches a foreign laboratory path',async()=>{
  const payload=(file_url:string)=>JSON.stringify({...first,collection:'compliance_documents',total_count:1,has_more:false,next_cursor:null,records:[{key:'doc',record:{id:'doc',organization_id:'lab',file_url}}]});
  state.rpc.mockResolvedValue({data:payload('other/record.pdf'),error:null});
  open();fireEvent.change(screen.getByLabelText('Collection'),{target:{value:'compliance_documents'}});
  fireEvent.click(screen.getByRole('button',{name:'Download page 1'}));
  await screen.findByRole('alert');
  expect(state.download).not.toHaveBeenCalled();
  expect(HTMLAnchorElement.prototype.click).not.toHaveBeenCalled();
  state.rpc.mockResolvedValue({data:payload('https://example.test/record.pdf'),error:null});
  fireEvent.click(screen.getByRole('button',{name:'Download page 1'}));
  await screen.findByText('1 of 1 records downloaded — collection complete');
  expect(state.download).not.toHaveBeenCalled();
  expect(HTMLAnchorElement.prototype.click).toHaveBeenCalledTimes(1);
 });
 it('downloads only the current own-lab logo and rechecks its page',async()=>{
  const record={key:'lab',record:{id:'lab',logo_url:'https://synthetic.test/storage/v1/object/public/org-logos/lab/logo.png'}};
  const payload=JSON.stringify({...first,collection:'organizations',total_count:1,has_more:false,next_cursor:null,records:[record]});
  state.rpc.mockResolvedValue({data:payload,error:null});
  const bytes=new Uint8Array([1,2,3,4]);
  state.download.mockResolvedValue({data:{size:4,type:'image/png',arrayBuffer:async()=>bytes.buffer},error:null});
  vi.stubGlobal('crypto',{subtle:{digest:vi.fn(async()=>new Uint8Array(32).buffer)}});
  open();fireEvent.change(screen.getByLabelText('Collection'),{target:{value:'organizations'}});
  fireEvent.click(screen.getByRole('button',{name:'Download page 1'}));
  await screen.findByText('1 of 1 records downloaded — collection complete');
  expect(state.download).toHaveBeenCalledWith('lab/logo.png');
  expect(state.rpc).toHaveBeenCalledTimes(2);
  expect(HTMLAnchorElement.prototype.click).toHaveBeenCalledTimes(1);
 });
 it('blocks foreign logo references and changed metadata before delivery',async()=>{
  const payload=(logo_url:string)=>JSON.stringify({...first,collection:'organizations',total_count:1,has_more:false,next_cursor:null,records:[{key:'lab',record:{id:'lab',logo_url}}]});
  state.rpc.mockResolvedValue({data:payload('https://synthetic.test/storage/v1/object/public/org-logos/other/logo.png'),error:null});
  open();fireEvent.change(screen.getByLabelText('Collection'),{target:{value:'organizations'}});
  fireEvent.click(screen.getByRole('button',{name:'Download page 1'}));
  await screen.findByRole('alert');
  expect(state.download).not.toHaveBeenCalled();
  expect(HTMLAnchorElement.prototype.click).not.toHaveBeenCalled();
  state.rpc.mockResolvedValueOnce({data:payload('https://other.test/logo.png'),error:null})
    .mockResolvedValueOnce({data:payload('https://other.test/new.png'),error:null});
  fireEvent.click(screen.getByRole('button',{name:'Download page 1'}));
  await screen.findByRole('alert');
  expect(HTMLAnchorElement.prototype.click).not.toHaveBeenCalled();
 });
 it('does not deliver a compliance page when the second server authorization fails',async()=>{
  const payload=JSON.stringify({...first,collection:'compliance_documents',total_count:1,has_more:false,next_cursor:null,records:[{key:'doc',record:{id:'doc',organization_id:'lab',file_url:null}}]});
  state.rpc.mockResolvedValueOnce({data:payload,error:null}).mockResolvedValueOnce({data:null,error:{message:'denied'}});
  open();fireEvent.change(screen.getByLabelText('Collection'),{target:{value:'compliance_documents'}});
  fireEvent.click(screen.getByRole('button',{name:'Download page 1'}));
  await screen.findByRole('alert');
  expect(HTMLAnchorElement.prototype.click).not.toHaveBeenCalled();
 });
});
