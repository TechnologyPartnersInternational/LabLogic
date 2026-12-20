import { useLayoutEffect, useRef, useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { Button } from '@/components/ui/button';
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle, DialogTrigger } from '@/components/ui/dialog';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from '@/hooks/useAuth';
import { verifiedCertificateBytes } from '@/lib/certificateArtifact';

type Kind='interim'|'partial';
type SampleOption={id:string;sample_id:string;status:string;eligible:boolean};
type ReportRow={id:string;number:string;kind:Kind;issued_at:string;sample_count:number};
type Register={actor_id:string;organization_id:string;project_id:string;can_issue:boolean;scope_token:string|null;samples:SampleOption[];reports:ReportRow[]};
type Confirmation={id:string;kind:Kind;sampleIds:string[];token:string;includeCalculated:boolean};
const uuid=(v:unknown):v is string=>typeof v==='string'&&/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i.test(v);
function reportNumber(id:string,kind:Kind){return (kind==='interim'?'IR-':'PR-')+id.replace(/-/g,'').toUpperCase();}
function readRegister(value:unknown,actor:string,lab:string,project:string):Register{
 if(!value||typeof value!=='object'||Array.isArray(value))throw Error('Invalid report register');
 const v=value as Register;
 if(v.actor_id!==actor||v.organization_id!==lab||v.project_id!==project||typeof v.can_issue!=='boolean'||
    (v.can_issue&&(typeof v.scope_token!=='string'||!(/^[a-f0-9]{64}$/).test(v.scope_token)))||
    !Array.isArray(v.samples)||!v.samples.every(s=>s&&uuid(s.id)&&typeof s.sample_id==='string'&&typeof s.status==='string'&&typeof s.eligible==='boolean')||
    new Set(v.samples.map(s=>s.id)).size!==v.samples.length||
    !Array.isArray(v.reports)||!v.reports.every(x=>x&&uuid(x.id)&&(x.kind==='interim'||x.kind==='partial')&&
      x.number===reportNumber(x.id,x.kind)&&typeof x.issued_at==='string'&&Number.isFinite(Date.parse(x.issued_at))&&
      Number.isInteger(x.sample_count)&&x.sample_count>0))throw Error('Invalid report register');
 return v;
}
export function ScopedReportDialog({projectId}:{projectId:string}){
 const {user,profile,loading,isQaOfficer,isAdmin}=useAuth();
 const actor=user?.id,lab=profile?.id===actor&&!profile?.deactivated_at&&!loading?profile?.organization_id:null;
 if(!actor||!lab||(!isQaOfficer&&!isAdmin))return null;
 return <ScopedReportContent key={JSON.stringify([actor,lab,projectId,isQaOfficer,isAdmin])} actor={actor} lab={lab} projectId={projectId}/>;
}
function ScopedReportContent({actor,lab,projectId}:{actor:string;lab:string;projectId:string}){
 const [open,setOpen]=useState(false),[kind,setKind]=useState<Kind>('interim'),[selected,setSelected]=useState<string[]>([]);
 const [includeCalculated,setIncludeCalculated]=useState<boolean|null>(null),[confirm,setConfirm]=useState<Confirmation|null>(null);
 const [busy,setBusy]=useState(false),[message,setMessage]=useState('');
 const active=useRef(false),inFlight=useRef(false);
 useLayoutEffect(()=>{active.current=true;return()=>{active.current=false;};},[]);
 const identity={_expected_actor:actor,_expected_lab:lab,_project_id:projectId};
 const query=useQuery({queryKey:['scoped-report-register',actor,lab,projectId],enabled:open,
  queryFn:async()=>{const {data,error}=await supabase.rpc('get_scoped_report_register_for_actor',identity);
   if(error)throw Error('Scoped report register unavailable');return readRegister(data,actor,lab,projectId);}});
 const data=query.data;
 const eligible=data?.samples.filter(s=>s.eligible).map(s=>s.id)??[];
 const scope=kind==='interim'?eligible:selected.filter(id=>eligible.includes(id));
 const canConfirm=!!data?.can_issue&&!!data.scope_token&&!query.isFetching&&!query.isError&&scope.length>0&&scope.length<data.samples.length&&includeCalculated!==null;
 const validConfirm=!!confirm&&canConfirm&&confirm.token===data?.scope_token&&confirm.kind===kind&&
  confirm.includeCalculated===includeCalculated&&JSON.stringify(confirm.sampleIds)===JSON.stringify(scope);
 async function verifySession(){
  if(!active.current)throw Error('Session ended');
  const {data,error}=await supabase.auth.getUser();
  if(error||data.user?.id!==actor||!active.current)throw Error('Session changed');
  const p=await supabase.from('profiles').select('organization_id,deactivated_at').eq('id',actor).single();
  if(p.error||p.data?.organization_id!==lab||p.data?.deactivated_at||!active.current)throw Error('Laboratory changed');
 }
 async function retrieve(id:string,type:Kind){
  if(inFlight.current)return;
  inFlight.current=true;setBusy(true);setMessage('');
  try{
   await verifySession();
   const read=()=>supabase.rpc('get_scoped_report_for_actor',{...identity,_report_id:id});
   const {data,error}=await read();
   if(error||!data)throw Error('Report unavailable');
   const v=JSON.parse(data);
   if(v.retrieved_by!==actor||v.organization_id!==lab||v.project_id!==projectId||v.id!==id||v.kind!==type||
     v.number!==reportNumber(id,type))throw Error('Report identity changed');
   const bytes=await verifiedCertificateBytes(v.pdf_base64,v.pdf_sha256);
   await verifySession();
   const current=await read();
   if(current.error||current.data!==data)throw Error('Report access or evidence changed');
   await verifySession();
   const url=URL.createObjectURL(new Blob([bytes],{type:'application/pdf'}));
   try{const a=document.createElement('a');a.href=url;a.download=v.number+'.pdf';a.click();}
   finally{setTimeout(()=>URL.revokeObjectURL(url),1000);}
   if(active.current)setMessage('Verified stored report retrieved: '+v.number);
  }catch{if(active.current)setMessage('Report could not be verified or retrieved. Check your access and refresh.');}
  finally{inFlight.current=false;if(active.current)setBusy(false);}
 }
 async function issue(){
  if(!validConfirm||!confirm||inFlight.current)return;
  const requested=confirm;inFlight.current=true;setBusy(true);setMessage('');
  try{
   await verifySession();
   const result=await supabase.functions.invoke('issue-certificate',{body:{projectId,includeCalculated:requested.includeCalculated,
    confirmAuthorization:true,expectedActor:actor,expectedLab:lab,scopedReport:{id:requested.id,kind:requested.kind,sampleIds:requested.sampleIds,scopeToken:requested.token}}});
   if(result.error||result.data?.number!==reportNumber(requested.id,requested.kind)||result.data?.id!==requested.id)throw Error('Issuance unconfirmed');
   await verifySession();
   if(active.current)setMessage('Scoped report stored. Retrieve its exact PDF below. Project remains active.');
  }catch{if(active.current)setMessage('Issuance refused or unconfirmed. Check the refreshed register for '+reportNumber(requested.id,requested.kind)+' before authorizing another report.');}
  finally{
   if(active.current){setConfirm(null);setSelected([]);setIncludeCalculated(null);await query.refetch();setBusy(false);}
   inFlight.current=false;
  }
 }
 function reset(){setConfirm(null);setSelected([]);setIncludeCalculated(null);setMessage('');}
 return <Dialog open={open} onOpenChange={v=>{if(inFlight.current)return;setOpen(v);reset();}}>
  <DialogTrigger asChild><Button size="sm" variant="outline">Interim / partial reports</Button></DialogTrigger>
  <DialogContent className="max-h-[85vh] overflow-y-auto">
   <DialogHeader><DialogTitle>Scoped project reports</DialogTitle><DialogDescription>Only fully and independently approved samples are eligible. Reports do not release the project or represent unfinished work as complete.</DialogDescription></DialogHeader>
   {query.isLoading?<p>Loading report register…</p>:query.isError||!data?<div role="alert"><p>Report register unavailable.</p><Button onClick={()=>void query.refetch()} variant="outline">Retry</Button></div>:<>
    {data.can_issue&&<fieldset className="space-y-3" disabled={busy||!!confirm||query.isFetching}>
     <legend className="font-medium text-sm">Prepare an authorized report</legend>
     <label className="block text-sm">Report type <select className="border rounded p-1" value={kind} onChange={e=>{setKind(e.target.value==='partial'?'partial':'interim');setSelected([]);}}>
      <option value="interim">Interim — all currently eligible samples</option><option value="partial">Partial — selected eligible samples</option></select></label>
     <div className="max-h-48 overflow-auto border rounded p-2 space-y-1">
     {data.samples.map(s=><label key={s.id} className="flex gap-2 text-sm"><input type="checkbox" checked={scope.includes(s.id)} disabled={!s.eligible||kind==='interim'}
      onChange={e=>setSelected(old=>e.target.checked?[...old,s.id]:old.filter(id=>id!==s.id))}/>{s.sample_id} — {s.eligible?'approved evidence available':'not eligible'}</label>)}</div>
     <p className="text-sm">{scope.length} of {data.samples.length} active samples selected. All omitted samples will be identified in the report.</p>
     <label className="flex gap-2 text-sm"><input type="radio" name="scoped-calculated" checked={includeCalculated===true} onChange={()=>setIncludeCalculated(true)}/>Include and label approved calculated values</label>
     <label className="flex gap-2 text-sm"><input type="radio" name="scoped-calculated" checked={includeCalculated===false} onChange={()=>setIncludeCalculated(false)}/>Exclude calculated values under laboratory policy</label>
     <Button disabled={!canConfirm} onClick={()=>{if(canConfirm&&data.scope_token&&includeCalculated!==null)setConfirm({id:crypto.randomUUID(),kind,sampleIds:[...scope],token:data.scope_token,includeCalculated});}}>Review report authorization</Button>
    </fieldset>}
    {confirm&&<div className="border rounded p-3 space-y-2">
     <p className="text-sm">Authorize {confirm.kind} report for {confirm.sampleIds.length} independently approved samples. The report will be retained and clearly marked as not final.</p>
     {!validConfirm&&<p role="alert" className="text-sm">Project evidence changed. Cancel and reconfirm the current scope.</p>}
     <Button disabled={!validConfirm||busy} onClick={()=>void issue()}>Authorize and store report</Button>{' '}
     <Button variant="outline" disabled={busy} onClick={()=>setConfirm(null)}>Cancel</Button>
    </div>}
    <section className="space-y-2 border-t pt-3"><h3 className="font-medium text-sm">Stored reports</h3>
     {data.reports.length===0?<p className="text-sm text-muted-foreground">No scoped reports issued.</p>:data.reports.map(x=><div key={x.id} className="flex items-center justify-between gap-2 flex-wrap text-sm">
      <span>{x.kind==='interim'?'Interim':'Partial'} — {x.sample_count} samples <span className="block text-xs">{x.number}</span></span>
      <Button variant="outline" size="sm" disabled={busy} onClick={()=>void retrieve(x.id,x.kind)}>Retrieve exact PDF</Button>
     </div>)}
    </section>
   </>}
   {message&&<p role="status" className="text-sm">{message}</p>}
  </DialogContent>
 </Dialog>;
}
