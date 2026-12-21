import {useLayoutEffect,useRef,useState} from 'react';
import {useAuth} from '@/hooks/useAuth';
import {supabase} from '@/integrations/supabase/client';
import {archiveCollections,validateArchivePage,type ArchiveCollection} from '@/lib/pagedArchive';
import {complianceReference,packCompliancePage,assertCompliancePageUnchanged} from '@/lib/complianceArchive';
import {organizationLogoReference,packOrganizationLogoPage} from '@/lib/logoArchive';
import {Button} from '@/components/ui/button';
import {Dialog,DialogContent,DialogDescription,DialogHeader,DialogTitle,DialogTrigger} from '@/components/ui/dialog';
import {toast} from 'sonner';
import {verifiedCertificateBytes} from '@/lib/certificateArtifact';
import {providerErrorMessage} from '@/lib/errorMessage';

// Only deliberate archive UI messages may be surfaced. Native provider, JSON,
// URL and decoding exceptions can include record contents or backend details.
class ArchiveDisplayError extends Error {}

export function PagedArchiveDialog(){
 const {user,profile,isAdmin}=useAuth();
 if(!isAdmin||!user||profile?.id!==user.id||!profile.organization_id)return null;
 return <ArchiveDownload key={JSON.stringify([user.id,profile.organization_id])} actor={user.id} lab={profile.organization_id}/>;
}
function ArchiveDownload({actor,lab}:{actor:string;lab:string}){
 const [open,setOpen]=useState(false),[collection,setCollection]=useState<ArchiveCollection>('projects');
 const [limit,setLimit]=useState(100),[cursor,setCursor]=useState<string|null>(null);
 const [total,setTotal]=useState<number|null>(null),[downloaded,setDownloaded]=useState(0),[page,setPage]=useState(1);
 const [done,setDone]=useState(false),[busy,setBusy]=useState(false),[error,setError]=useState('');
 // A pending response from an unmounted session must never deliver bytes,
 // even if the same user signs in again before the request resolves.
 const active=useRef(false),running=useRef(false);
 useLayoutEffect(()=>{active.current=true;return()=>{active.current=false;};},[]);
 const compliance=collection==='compliance_documents';
 const logo=collection==='organizations';
 const binary=collection==='issued_certificates'||collection==='certificate_amendments'||compliance||logo;
 function reset(){setCursor(null);setTotal(null);setDownloaded(0);setPage(1);setDone(false);setError('');}
 async function verify(requireCurrentAdmin=false){
 if(!active.current)throw new ArchiveDisplayError('Archive session ended');
 const u=await supabase.auth.getUser();
 if(u.error||u.data.user?.id!==actor)throw new ArchiveDisplayError('Session changed');
 const p=await supabase.from('profiles').select('organization_id').eq('id',actor).single();
 if(p.error||p.data?.organization_id!==lab||!active.current)throw new ArchiveDisplayError('Laboratory or archive session changed');
 if(requireCurrentAdmin){
 const grant=await supabase.from('user_roles').select('role').eq('user_id',actor)
   .eq('organization_id',lab).eq('role','admin').limit(1).maybeSingle();
 if(grant.error||grant.data?.role!=='admin'||!active.current)throw new ArchiveDisplayError('Archive authorization changed');
 }
 }
 async function next(){
 if(running.current||busy||done||!active.current)return;
 running.current=true;
 setBusy(true);setError('');
 try{
 await verify();
 const size=binary?1:limit;
 const {data,error:rpcError}=await supabase.rpc('export_laboratory_archive_page',{_expected_actor:actor,_expected_lab:lab,_collection:collection,_after:cursor,_limit:size});
 if(rpcError||typeof data!=='string')throw new ArchiveDisplayError('Page unavailable. Verify access or reduce page size.');
 const checked=validateArchivePage(data,{actor,lab,collection,after:cursor,total,downloaded,limit:size});
 await verify();
 let content=data;
 if(collection==='issued_certificates'||collection==='certificate_amendments'){
  // Identity/row count was checked above. Verify each stored artifact before delivery.
  const page=JSON.parse(data) as {records:{record:{pdf_base64?:unknown;pdf_sha256?:unknown}}[]};
  for(const row of page.records)await verifiedCertificateBytes(row.record.pdf_base64,row.record.pdf_sha256);
  await verify();
 }
 let externalReference=false;
 if(compliance||logo){
 const bucket=compliance?'compliance-documents':'org-logos';
 const storage=supabase.storage.from(bucket);
 const ref=compliance?complianceReference(data,lab):organizationLogoReference(data,lab,path=>storage.getPublicUrl(path).data.publicUrl);
 externalReference=ref.status==='external_reference_not_archived';
 let blob:Blob|undefined;
 if(ref.status==='stored'){
 const object=await storage.download(ref.path);
 if(object.error||!object.data)throw new ArchiveDisplayError('Archive attachment unavailable. No page was downloaded.');
 blob=object.data;
 }
 content=compliance?await packCompliancePage(data,ref,blob):await packOrganizationLogoPage(data,ref,blob);
 // Recheck server authorization and the same metadata revision before delivery.
 await verify();
 const current=await supabase.rpc('export_laboratory_archive_page',{_expected_actor:actor,_expected_lab:lab,_collection:collection,_after:cursor,_limit:size});
 if(current.error||typeof current.data!=='string')throw new ArchiveDisplayError('Archive authorization or record changed.');
 validateArchivePage(current.data,{actor,lab,collection,after:cursor,total,downloaded,limit:size});
 assertCompliancePageUnchanged(data,current.data);
 await verify();
 }
 // The initial RPC checks the current admin grant. Recheck after any
 // asynchronous byte validation or attachment processing before disclosure.
 await verify(true);
 const revoke=URL.revokeObjectURL.bind(URL);
 const url=URL.createObjectURL(new Blob([content],{type:'application/json;charset=utf-8'}));
 try{const a=document.createElement('a');a.href=url;a.download='LAB_RECORDS_'+lab+'_'+collection+'_page_'+String(page).padStart(5,'0')+'.json';a.click();}
 finally{setTimeout(()=>revoke(url),1000);}
 setTotal(checked.total);setDownloaded(downloaded+checked.count);setCursor(checked.next);setPage(page+1);setDone(checked.next===null);
 toast.success(externalReference?'Metadata downloaded; external attachment not archived.':'Archive page downloaded. Store securely.');
 }catch(e){if(active.current)setError(e instanceof ArchiveDisplayError?e.message:providerErrorMessage(e,'Archive page could not be verified or downloaded. No page was delivered; check your access and refresh before retrying.'));}finally{running.current=false;if(active.current)setBusy(false);}
 }
 return <Dialog open={open} onOpenChange={v=>{if(!busy&&!running.current){setOpen(v);if(!v)reset();}}}>
 <DialogTrigger asChild><Button variant="outline">Export large collections (JSON pages)</Button></DialogTrigger>
 <DialogContent><DialogHeader><DialogTitle>Laboratory collection export</DialogTitle>
 <DialogDescription>Each numbered page is a consistent read, not a point-in-time backup across pages. Avoid concurrent edits and keep all files together. Compliance and organization pages include the referenced supported attachment or logo, its path and SHA-256 digest; external links are metadata only. Authentication, unknown settings, unreferenced files and other binary objects are excluded.</DialogDescription></DialogHeader>
 <label className="block text-sm">Collection<select className="block w-full border rounded p-2" value={collection} disabled={busy} onChange={e=>{const v=archiveCollections.find(c=>c===e.target.value);if(v){setCollection(v);reset();}}}>{archiveCollections.map(c=><option key={c} value={c}>{c.replace(/_/g,' ')}</option>)}</select></label>
 <label className="block text-sm">Rows per page<select className="block w-full border rounded p-2" disabled={busy||binary} value={binary?1:limit} onChange={e=>setLimit(Number(e.target.value))}>{[1,10,50,100,200].map(n=><option key={n} value={n}>{n}</option>)}</select></label>
 <p role="status" className="text-sm">{total===null?'Ready to start':downloaded+' of '+total+' records downloaded'+(done?' — collection complete':'')}</p>
 {error&&<p role="alert" className="text-sm text-destructive">{error}</p>}
 <div className="flex gap-2"><Button disabled={busy||done} onClick={()=>void next()}>{busy?'Exporting…':'Download page '+page}</Button><Button variant="outline" disabled={busy} onClick={reset}>Restart collection</Button></div>
 </DialogContent></Dialog>;
}
