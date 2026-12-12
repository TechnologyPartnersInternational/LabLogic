import { useState } from 'react';
import { Button } from '@/components/ui/button';
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle, DialogTrigger } from '@/components/ui/dialog';
import { useAuth } from '@/hooks/useAuth';
import { supabase } from '@/integrations/supabase/client';
import { toast } from 'sonner';

export function IssuedCertificateDialog({projectId}: {projectId:string}) {
  const {user,profile,isQaOfficer}=useAuth();
  const org=profile?.id===user?.id ? profile?.organization_id : null;
  const [open,setOpen]=useState(false);
  const [busy,setBusy]=useState(false);
  const [choice,setChoice]=useState<boolean|null>(null);
  const [confirmed,setConfirmed]=useState(false);
  const [status,setStatus]=useState('');
  async function execute(issue:boolean) {
    if(!user?.id || !org || busy || (issue && (!isQaOfficer || choice===null || !confirmed))) return;
    const actor=user.id;
    setBusy(true); setStatus('');
    async function verifySession() {
      const {data,error}=await supabase.auth.getUser();
      if(error || data.user?.id!==actor) throw new Error('Session changed');
      const p=await supabase.from('profiles').select('organization_id').eq('id',actor).single();
      if(p.error || p.data?.organization_id!==org) throw new Error('Laboratory changed');
    }
    try {
      await verifySession();
      let stored=await supabase.rpc('get_issued_certificate',{_project_id:projectId});
      if(stored.error) throw new Error('Certificate access unavailable');
      if(!stored.data && issue) {
        const result=await supabase.functions.invoke('issue-certificate',{body:{projectId,includeCalculated:choice,confirmAuthorization:true}});
        if(result.error) throw new Error('Issuance not confirmed. Check for an existing original before retrying.');
        await verifySession();
        stored=await supabase.rpc('get_issued_certificate',{_project_id:projectId});
      }
      if(stored.error) throw new Error('Certificate access unavailable');
      if(!stored.data) {setStatus('No original certificate is stored for this project.');return;}
      const value:unknown=JSON.parse(stored.data);
      if(!value || typeof value!=='object' || Array.isArray(value)) throw new Error('Invalid stored certificate');
      const {number,pdf_base64:base64}=value as Record<string,unknown>;
      if(typeof number!=='string' || !/^COA-[A-F0-9]{32}$/.test(number) || typeof base64!=='string') throw new Error('Invalid stored certificate');
      const bytes=Uint8Array.from(atob(base64),ch=>ch.charCodeAt(0));
      if(new TextDecoder().decode(bytes.slice(0,5))!=='%PDF-') throw new Error('Invalid PDF');
      await verifySession();
      const url=URL.createObjectURL(new Blob([bytes],{type:'application/pdf'}));
      try {const a=document.createElement('a');a.href=url;a.download=number+'_v1.pdf';a.click();}
      finally {URL.revokeObjectURL(url);}
      setStatus('Stored original retrieved: '+number);
    } catch(err) {toast.error(err instanceof Error?err.message:'Certificate unavailable');}
    finally {setBusy(false);}
  }
  return <Dialog open={open} onOpenChange={v=>{setOpen(v);if(!v){setChoice(null);setConfirmed(false);setStatus('');}}}>
    <DialogTrigger asChild><Button variant="outline" size="sm" disabled={!org}>Issued certificate</Button></DialogTrigger>
    <DialogContent>
      <DialogHeader><DialogTitle>Permanent certificate record</DialogTitle>
        <DialogDescription>Retrieve the exact stored PDF. First issuance is restricted to a named QA officer after verified project release.</DialogDescription></DialogHeader>
      <Button variant="outline" disabled={busy} onClick={()=>void execute(false)}>Retrieve stored original</Button>
      {isQaOfficer && <div className="space-y-3">
        <fieldset disabled={busy} className="space-y-2">
          <legend className="text-sm font-medium">Approved calculated results</legend>
          <label className="flex gap-2 text-sm"><input type="radio" name="certificate-calculated" checked={choice===true} onChange={()=>setChoice(true)}/> Include and label calculated results</label>
          <label className="flex gap-2 text-sm"><input type="radio" name="certificate-calculated" checked={choice===false} onChange={()=>setChoice(false)}/> Exclude calculated results under the applicable laboratory policy</label>
          <label className="flex gap-2 text-sm"><input type="checkbox" checked={confirmed} onChange={e=>setConfirmed(e.target.checked)}/> I authorize this first issuance and confirm the approved scope and reporting policy. My identity will be retained.</label>
        </fieldset>
        <p className="text-xs text-muted-foreground">An authenticated issuance record is not a cryptographic signature. First issuance cannot be overwritten. Amendments are not enabled.</p>
        <Button disabled={busy || choice===null || !confirmed} onClick={()=>void execute(true)}>Authorize and store original</Button>
      </div>}
      {status && <p role="status" className="text-sm">{status}</p>}
    </DialogContent>
  </Dialog>;
}
