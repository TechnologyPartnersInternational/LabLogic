import { formatLabDate, formatLabTimestamp } from '@/lib/labDates';
import { useLayoutEffect, useRef, useState } from 'react';
import { Button } from '@/components/ui/button';
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle, DialogTrigger } from '@/components/ui/dialog';
import { useAuth } from '@/hooks/useAuth';
import { supabase } from '@/integrations/supabase/client';
import { toast } from 'sonner';
import { verifiedCertificateBytes } from '@/lib/certificateArtifact';
import { verifyArchiveContents } from '@/lib/archiveScope';
import { selectArchivedWorkbook, buildIssuedWorkbook } from '@/lib/issuedWorkbookExport';
import { AnalyticalAmendmentIntake } from './AnalyticalAmendmentIntake';

// Only locally authored workflow refusals may be displayed verbatim.
class CertificateDisplayError extends Error {}

export function IssuedCertificateDialog({projectId}: {projectId:string}) {
  const {user,profile,isQaOfficer,isAdmin,isLabSupervisor}=useAuth();
  return <IssuedCertificateDialogContent key={JSON.stringify([user?.id,profile?.id,profile?.organization_id,projectId,isQaOfficer,isAdmin,isLabSupervisor])} projectId={projectId}/>;
}

function IssuedCertificateDialogContent({projectId}: {projectId:string}) {
  const {user,profile,isQaOfficer,isAdmin,isLabSupervisor}=useAuth();
  const org=profile?.id===user?.id ? profile?.organization_id : null;
  const [open,setOpen]=useState(false);
  const [busy,setBusy]=useState(false);
  const [choice,setChoice]=useState<boolean|null>(null);
  const [confirmed,setConfirmed]=useState(false);
  const [status,setStatus]=useState('');
  const [lastRetrieved,setLastRetrieved]=useState<{version:number;sha256:string}|null>(null);
  const [baseVersion,setBaseVersion]=useState<number|null>(null);
  const [baseScope,setBaseScope]=useState<boolean|null>(null);
  const [baseHash,setBaseHash]=useState<string|null>(null);
  const [versionText,setVersionText]=useState('');
  const [amendReason,setAmendReason]=useState('');
  const [amendConfirmed,setAmendConfirmed]=useState(false);
  const canRetrieveVersions=isQaOfficer || isAdmin || isLabSupervisor;
  const active=useRef(false);
  const running=useRef(false);
  useLayoutEffect(()=>{active.current=true;return()=>{active.current=false;};},[]);
  function ensureActive(){if(!active.current)throw new CertificateDisplayError('Certificate session ended');}
  function selectScope(value:boolean) {setChoice(value);setConfirmed(false);setAmendConfirmed(false);}
  async function execute(mode:'original'|'issue'|'latest'|'version'|'amend') {
    const issue=mode==='issue', amend=mode==='amend', useVersion=mode==='latest'||mode==='version'||amend;
    const version=Number(versionText);
    const requestedVersion=mode==='latest'?null:mode==='version'?version:amend&&baseVersion!==null?baseVersion+1:1;
    if(!user?.id || !org || !active.current || running.current || busy || (issue && (!isQaOfficer || choice===null || !confirmed)) ||
       (useVersion && !canRetrieveVersions) || (mode==='version' && (!Number.isInteger(version)||version<1||version>1000)) ||
       (amend && (!isQaOfficer || baseVersion===null || baseVersion>=1000 || baseScope===null || choice===null ||
         choice===baseScope || !amendConfirmed || !amendReason.trim() || amendReason.trim().length>500))) return;
    const actor=user.id;
    running.current=true;
    setBusy(true); setStatus('');setLastRetrieved(null);
    if(mode==='latest'){setBaseVersion(null);setBaseScope(null);setBaseHash(null);setAmendConfirmed(false);}
    async function verifySession() {
      ensureActive();
      const {data,error}=await supabase.auth.getUser();
      ensureActive();
      if(error || data.user?.id!==actor) throw new CertificateDisplayError('Session changed');
      const p=await supabase.from('profiles').select('organization_id').eq('id',actor).single();
      if(p.error || p.data?.organization_id!==org) throw new CertificateDisplayError('Laboratory changed');
      ensureActive();
    }
    try {
      await verifySession();
      if(amend) {
        const result=await supabase.functions.invoke('issue-certificate',{body:{projectId,includeCalculated:choice,confirmAuthorization:true,expectedActor:actor,expectedLab:org,
          expectedVersion:baseVersion,amendmentReason:amendReason.trim()}});
        if(result.error) {setBaseVersion(null);setBaseScope(null);setBaseHash(null);setAmendConfirmed(false);throw new CertificateDisplayError('Amendment not confirmed. Retrieve the latest version before retrying.');}
        await verifySession();
      }
      const retrieve=()=>supabase.rpc('get_issued_certificate_for_actor',{
        _expected_actor:actor,_expected_lab:org,_project_id:projectId,_version:requestedVersion,
      });
      let created=false;
      let stored=await retrieve();
      ensureActive();
      if(stored.error) throw new CertificateDisplayError('Certificate access unavailable');
      if(stored.data && issue) {
        setStatus('An original already exists. No certificate was issued or changed. Use Retrieve stored original, or retrieve the latest version for an authorized scope amendment.');
        setConfirmed(false);
        return;
      }
      if(!stored.data && issue) {
        await verifySession();
        const result=await supabase.functions.invoke('issue-certificate',{body:{projectId,includeCalculated:choice,confirmAuthorization:true,expectedActor:actor,expectedLab:org}});
        if(result.error) throw new CertificateDisplayError('Issuance not confirmed. Check for an existing original before retrying.');
        await verifySession();
        created=true;
        stored=await retrieve();
      }
      ensureActive();
      if(stored.error) throw new CertificateDisplayError('Certificate access unavailable');
      if(!stored.data) {setStatus('No requested certificate version is stored for this project.');if(mode==='latest'){setBaseVersion(null);setBaseScope(null);setBaseHash(null);}return;}
      const value:unknown=JSON.parse(stored.data);
      if(!value || typeof value!=='object' || Array.isArray(value)) throw new CertificateDisplayError('Invalid stored certificate');
      const {number,pdf_base64:base64,pdf_sha256:sha256,version:storedVersion,include_calculated:storedScope,
        retrieved_by,organization_id,project_id,issuer_name,issued_at,release_date}=value as Record<string,unknown>;
      const expectedNumber='COA-'+projectId.replace(/-/g,'').toUpperCase();
      if(typeof number!=='string' || !/^COA-[A-F0-9]{32}$/.test(number) || number!==expectedNumber ||
         retrieved_by!==actor || organization_id!==org || project_id!==projectId ||
         typeof base64!=='string' || typeof storedVersion!=='number' || !Number.isInteger(storedVersion) ||
         storedVersion<1 || storedVersion>1000 || (requestedVersion!==null&&storedVersion!==requestedVersion) ||
         typeof storedScope!=='boolean' || ((created||amend)&&storedScope!==choice) ||
         typeof issuer_name!=='string' || !issuer_name.trim() ||
         typeof issued_at!=='string' || !Number.isFinite(Date.parse(issued_at)) ||
         typeof release_date!=='string' || !/^\d{4}-\d{2}-\d{2}$/.test(release_date))
        throw new CertificateDisplayError('Invalid stored certificate identity or authorization evidence');
      const bytes=await verifiedCertificateBytes(base64,sha256);
      await verifySession();
      // Re-run the exact version's existing server authorization (including
      // department grants) after asynchronous verification. Never substitute
      // a newly issued latest version for the artifact that was verified.
      const current=await supabase.rpc('get_issued_certificate_for_actor',{
        _expected_actor:actor,_expected_lab:org,_project_id:projectId,_version:storedVersion,
      });
      ensureActive();
      if(current.error || !current.data || current.data!==stored.data)
        throw new CertificateDisplayError('Certificate access or stored evidence changed; retrieve again.');
      await verifySession();
      const revoke=URL.revokeObjectURL.bind(URL);
      const url=URL.createObjectURL(new Blob([bytes],{type:'application/pdf'}));
      try {const a=document.createElement('a');a.href=url;a.download=number+'_v'+storedVersion+'.pdf';a.click();}
      finally {setTimeout(()=>revoke(url),1000);}
      setStatus((storedVersion===1?'Stored original retrieved: ':'Stored amended certificate retrieved: ')+number+' / version '+storedVersion+
        ' | Release date: '+formatLabDate(release_date)+' | Issued at: '+formatLabTimestamp(issued_at)+' | Authorized by: '+issuer_name+
        ' | Calculated results: '+(storedScope?'included':'excluded'));
      if(typeof sha256==='string')setLastRetrieved({version:storedVersion,sha256});
      if(created)setConfirmed(false);
      if((mode==='latest'||amend) && typeof storedScope==='boolean') {
        setBaseVersion(storedVersion);setBaseScope(storedScope);setBaseHash(typeof sha256==='string'?sha256:null);setChoice(null);setConfirmed(false);setAmendConfirmed(false);setAmendReason('');
      }
    } catch(err) {if(active.current){if(amend){setBaseVersion(null);setBaseScope(null);setBaseHash(null);setAmendConfirmed(false);}toast.error(err instanceof CertificateDisplayError?err.message:'Certificate could not be verified or retrieved. Refresh and check the stored certificate and your access before retrying.');}}
    finally {running.current=false;if(active.current)setBusy(false);}
  }
  async function exportWorkbook() {
    if(!user?.id||!org||!lastRetrieved||!isAdmin||!active.current||running.current||busy)return;
    const expected={actor:user.id,lab:org,project:projectId,...lastRetrieved};
    running.current=true;setBusy(true);
    async function verifyAdministrator(){
      ensureActive();
      const {data,error}=await supabase.auth.getUser();
      if(error||data.user?.id!==expected.actor)throw new CertificateDisplayError('Workbook session changed');
      const p=await supabase.from('profiles').select('organization_id').eq('id',expected.actor).single();
      if(p.error||p.data?.organization_id!==expected.lab)throw new CertificateDisplayError('Workbook laboratory changed');
      const grant=await supabase.from('user_roles').select('role').eq('user_id',expected.actor)
        .eq('organization_id',expected.lab).eq('role','admin').limit(1).maybeSingle();
      if(grant.error||grant.data?.role!=='admin')throw new CertificateDisplayError('Workbook archive authorization changed');
      ensureActive();
    }
    try{
      await verifyAdministrator();
      const {data:archive,error}=await supabase.rpc('export_released_project_records',{_project_id:projectId});
      ensureActive();
      if(error||typeof archive!=='string')throw new CertificateDisplayError('Project archive unavailable; check administrator access and archive size.');
      await verifyArchiveContents(archive,expected.actor,expected.lab,projectId);
      const rows=selectArchivedWorkbook(archive,expected);
      const buffer=await buildIssuedWorkbook(rows);
      await verifyAdministrator();
      const current=await supabase.rpc('get_issued_certificate_for_actor',{_expected_actor:expected.actor,_expected_lab:expected.lab,_project_id:projectId,_version:expected.version});
      ensureActive();
      if(current.error||typeof current.data!=='string')throw new CertificateDisplayError('Stored certificate access changed');
      const artifact=JSON.parse(current.data) as Record<string,unknown>;
      if(artifact.retrieved_by!==expected.actor||artifact.organization_id!==expected.lab||
        artifact.project_id!==projectId||artifact.version!==expected.version||artifact.pdf_sha256!==expected.sha256)
        throw new CertificateDisplayError('Stored certificate identity changed');
      await verifiedCertificateBytes(artifact.pdf_base64,artifact.pdf_sha256);
      await verifyAdministrator();
      const revoke=URL.revokeObjectURL.bind(URL);
      const url=URL.createObjectURL(new Blob([new Uint8Array(buffer)],{type:'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'}));
      try{const a=document.createElement('a');a.href=url;a.download=rows.filename;a.click();}finally{setTimeout(()=>revoke(url),1000);}
      setStatus('Companion workbook exported for stored certificate version '+expected.version+'. The stored PDF remains the issued artifact.');
    }catch(err){if(active.current)toast.error(err instanceof CertificateDisplayError?err.message:'Workbook could not be verified or exported. Retrieve the certificate again.');}
    finally{running.current=false;if(active.current)setBusy(false);}
  }
  return <Dialog open={open} onOpenChange={v=>{if(running.current)return;setOpen(v);if(!v){setChoice(null);setConfirmed(false);setStatus('');setLastRetrieved(null);setBaseVersion(null);setBaseScope(null);setBaseHash(null);setVersionText('');setAmendReason('');setAmendConfirmed(false);}}}>
    <DialogTrigger asChild><Button variant="outline" size="sm" disabled={!org}>Issued certificate</Button></DialogTrigger>
    <DialogContent className="max-h-[85vh] overflow-y-auto">
      <DialogHeader><DialogTitle>Permanent certificate record</DialogTitle>
        <DialogDescription>Retrieve the exact stored PDF. First issuance is restricted to a named QA officer after verified project release.</DialogDescription></DialogHeader>
      <Button variant="outline" disabled={busy} onClick={()=>void execute('original')}>Retrieve stored original</Button>
      {canRetrieveVersions && <div className="space-y-2">
        <Button variant="outline" disabled={busy} onClick={()=>void execute('latest')}>Retrieve latest issued version</Button>
        <div className="flex gap-2 items-center"><label className="text-sm">Version <input type="number" min={1} max={1000} step={1} value={versionText} onChange={e=>setVersionText(e.target.value)} className="border rounded px-2 w-20" /></label>
          <Button variant="outline" disabled={busy || !Number.isInteger(Number(versionText)) || Number(versionText)<1 || Number(versionText)>1000} onClick={()=>void execute('version')}>Retrieve selected version</Button></div>
      </div>}
      {lastRetrieved&&isAdmin&&<div className="space-y-1"><Button variant="outline" disabled={busy} onClick={()=>void exportWorkbook()}>Export companion workbook for version {lastRetrieved.version}</Button><p className="text-xs text-muted-foreground">Administrator archive export from the immutable manifest using the current renderer. Historical PDF formatting may differ; the stored PDF remains authoritative.</p></div>}
      {isQaOfficer && <div className="space-y-3">
        <fieldset disabled={busy} className="space-y-2">
          <legend className="text-sm font-medium">Approved calculated results</legend>
          <label className="flex gap-2 text-sm"><input type="radio" name="certificate-calculated" checked={choice===true} onChange={()=>selectScope(true)}/> Include and label calculated results</label>
          <label className="flex gap-2 text-sm"><input type="radio" name="certificate-calculated" checked={choice===false} onChange={()=>selectScope(false)}/> Exclude calculated results under the applicable laboratory policy</label>
          <label className="flex gap-2 text-sm"><input type="checkbox" checked={confirmed} onChange={e=>setConfirmed(e.target.checked)}/> I authorize this first issuance and confirm the approved scope and reporting policy. My identity will be retained.</label>
        </fieldset>
        <p className="text-xs text-muted-foreground">An authenticated issuance record is not a cryptographic signature. An issued version cannot be overwritten.</p>
        <Button disabled={busy || choice===null || !confirmed} onClick={()=>void execute('issue')}>Authorize and store original</Button>
      </div>}
      {isQaOfficer && baseVersion!==null && baseScope!==null && <fieldset disabled={busy} className="space-y-2 border-t pt-3">
        <legend className="text-sm font-medium">Reporting-scope amendment to version {baseVersion}</legend>
        <p className="text-xs text-muted-foreground">The retrieved version {baseScope?'includes':'excludes'} calculated results. Select the opposite reporting scope above only when permitted by your SOP. No analytical values or released records can be edited here.</p>
        <label className="block text-sm">Amendment reason <textarea className="block w-full border rounded p-2" maxLength={500} value={amendReason} onChange={e=>{setAmendReason(e.target.value);setAmendConfirmed(false);}}/></label>
        <label className="flex gap-2 text-sm"><input type="checkbox" checked={amendConfirmed} onChange={e=>setAmendConfirmed(e.target.checked)}/> I authorize this reporting-scope amendment under the laboratory policy. Previous versions will remain retrievable.</label>
        <Button disabled={busy||baseVersion>=1000||choice===null||choice===baseScope||!amendReason.trim()||!amendConfirmed} onClick={()=>void execute('amend')}>Authorize amended certificate</Button>
      </fieldset>}
      {isQaOfficer && user?.id && org && baseVersion!==null && baseHash!==null && <AnalyticalAmendmentIntake key={JSON.stringify([user.id,org,projectId,baseVersion,baseHash])} actor={user.id} lab={org} projectId={projectId} verifiedVersion={baseVersion} verifiedHash={baseHash}/>}
      {status && <p role="status" className="text-sm">{status}</p>}
    </DialogContent>
  </Dialog>;
}
