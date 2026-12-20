import {useLayoutEffect,useRef,useState} from 'react';
import {Button} from '@/components/ui/button';
import {supabase} from '@/integrations/supabase/client';
import {sampleReviewAdvisories,type ReviewValidationRow} from '@/lib/reviewEvidence';
import type {ValidationRuleConfig} from '@/lib/scientificValidation';
import type {RuleConfigs} from '@/lib/contextualLabCalculations';

type State={stage:'pending_review'|'reviewed'|'returned_to_analyst'|'approved';event_no:number;token:string;last_reason:string|null};
type Context={cohort:ReviewValidationRow[];matrix:string;sample_id:string;rules:ValidationRuleConfig[];calculation_rules:{rule_id:string;enabled:boolean;overrides:Record<string,number>}[]};
type Row={request_id:string;result_id:string;revision:number;sample:string;parameter:string;source_value:string;candidate_value:string;unit:string;reason:string;recorded_by:string;state:State;blockers:string[];flags:{message:string;severity:string;resolved:boolean|null}[];qa_context:Context|null;can_review:boolean;can_qa:boolean};
type Register={actor_id:string;organization_id:string;project_id:string;rows:Row[]};
const uuid=(v:unknown):v is string=>typeof v==='string'&&/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i.test(v);
function parse(raw:unknown,actor:string,lab:string,project:string):Register{
 const v=raw as Register;
 if(!v||v.actor_id!==actor||v.organization_id!==lab||v.project_id!==project||!Array.isArray(v.rows)||
 !v.rows.every(r=>r&&uuid(r.request_id)&&uuid(r.result_id)&&uuid(r.recorded_by)&&Number.isInteger(r.revision)&&r.revision>0&&
 [r.sample,r.parameter,r.source_value,r.candidate_value,r.unit,r.reason].every(x=>typeof x==='string')&&
 !!r.state&&['pending_review','reviewed','returned_to_analyst','approved'].includes(r.state.stage)&&Number.isInteger(r.state.event_no)&&r.state.event_no>0&&
 /^[a-f0-9]{64}$/.test(r.state.token)&&(r.state.last_reason===null||typeof r.state.last_reason==='string')&&
 Array.isArray(r.blockers)&&r.blockers.every(x=>typeof x==='string')&&Array.isArray(r.flags)&&r.flags.every(f=>f&&typeof f.message==='string'&&typeof f.severity==='string')&&
 (r.qa_context===null||(r.qa_context&&Array.isArray(r.qa_context.cohort)&&Array.isArray(r.qa_context.rules)&&Array.isArray(r.qa_context.calculation_rules)&&
 typeof r.qa_context.matrix==='string'&&uuid(r.qa_context.sample_id)))&&typeof r.can_review==='boolean'&&typeof r.can_qa==='boolean')||
 new Set(v.rows.map(r=>r.request_id+':'+r.result_id)).size!==v.rows.length)throw Error('Invalid correction review register');
 return v;
}
function advisories(context:Context|null){
 if(!context)return [];
 const rules=Object.fromEntries(context.rules.map(x=>[x.rule_id,{...x,thresholds:x.thresholds??{}}]));
 const calculation=Object.fromEntries(context.calculation_rules.map(x=>[x.rule_id,{...x,overrides:x.overrides??{}}])) as RuleConfigs;
 return sampleReviewAdvisories(context.cohort,[{id:context.sample_id,matrix:context.matrix}],rules,calculation).get(context.sample_id)??[];
}
export function AnalyticalAmendmentReview({actor,lab,projectId}:{actor:string;lab:string;projectId:string}){
 const [data,setData]=useState<Register|null>(null),[selection,setSelection]=useState(''),[reason,setReason]=useState(''),[confirmed,setConfirmed]=useState(false),[busy,setBusy]=useState(false),[message,setMessage]=useState('');
 const active=useRef(false),running=useRef(false);
 useLayoutEffect(()=>{active.current=true;return()=>{active.current=false;};},[]);
 const identity={_expected_actor:actor,_expected_lab:lab,_project_id:projectId};
 const row=data?.rows.find(x=>x.request_id+':'+x.result_id===selection);
 const [advisoryError,setAdvisoryError]=useState(false);
 const [warningMessages,setWarningMessages]=useState<string[]>([]);
 async function verify(){
  const a=await supabase.auth.getUser();
  if(a.error||a.data.user?.id!==actor||!active.current)throw Error('Session changed');
  const p=await supabase.from('profiles').select('organization_id,deactivated_at').eq('id',actor).single();
  if(p.error||p.data?.organization_id!==lab||p.data?.deactivated_at||!active.current)throw Error('Laboratory changed');
 }
 async function read(){
  const q=await supabase.rpc('get_analytical_amendment_review_for_actor',identity);
  if(q.error||!active.current)throw Error('Review unavailable');
  const next=parse(q.data,actor,lab,projectId);await verify();setData(next);setSelection('');setReason('');setConfirmed(false);setWarningMessages([]);setAdvisoryError(false);return next;
 }
 async function load(){
  if(running.current)return;running.current=true;setBusy(true);setMessage('');setData(null);
  try{await verify();await read();}catch{if(active.current)setMessage('Correction review unavailable. Check your assignment and refresh.');}
  finally{running.current=false;if(active.current)setBusy(false);}
 }
 function select(value:string){
  setSelection(value);setReason('');setConfirmed(false);setAdvisoryError(false);setWarningMessages([]);
  const chosen=data?.rows.find(r=>r.request_id+':'+r.result_id===value);
  if(chosen?.qa_context)try{setWarningMessages(advisories(chosen.qa_context).map(a=>a.ruleId+': '+a.message));}
  catch{setAdvisoryError(true);}
 }
 async function transition(action:'reviewed'|'returned_to_analyst'|'returned_to_supervisor'|'approved'){
  if(!row||!reason.trim()||!confirmed||running.current||(action==='approved'&&(row.blockers.length>0||advisoryError||!row.qa_context)))return;
  const current=row,why=reason.trim();
  running.current=true;setBusy(true);setMessage('');
  try{
   await verify();
   const q=await supabase.rpc('transition_analytical_amendment_for_actor',{...identity,_request_id:current.request_id,_result_id:current.result_id,
    _revision:current.revision,_event_no:current.state.event_no,_token:current.state.token,_action:action,_reason:why});
   if(q.error||q.data!==current.state.event_no+1)throw Error('Decision not confirmed');
   const next=await read();
   if(!next.rows.some(r=>r.result_id===current.result_id&&r.revision===current.revision&&r.state.event_no===q.data))throw Error('Decision not recovered');
   if(active.current)setMessage('Correction decision recorded. No original result or issued certificate was changed.');
  }catch{if(active.current){setData(null);setConfirmed(false);setMessage('Correction decision not confirmed. Reload before retrying.');}}
  finally{running.current=false;if(active.current)setBusy(false);}
 }
 const canReview=row?.state.stage==='pending_review'&&row.can_review;
 const canQa=row?.state.stage==='reviewed'&&row.can_qa;
 return <section className="lab-section-card p-4 space-y-3" aria-label="Post-issuance correction review">
  <h3 className="font-semibold">Post-issuance correction review</h3>
  <p className="text-sm text-muted-foreground">Review the exact submitted correction candidate. Independent authorization does not change released data or issue a certificate.</p>
  <Button variant="outline" disabled={busy} onClick={()=>void load()}>Load correction reviews</Button>
  {data&&<fieldset disabled={busy} className="space-y-3">
   {!data.rows.length?<p className="text-sm">No submitted correction work in your scope.</p>:<>
    <label className="block text-sm">Correction candidate<select className="block w-full rounded border p-2" value={selection} onChange={e=>select(e.target.value)}>
     <option value="">Select correction candidate</option>{data.rows.map(r=><option key={r.request_id+':'+r.result_id} value={r.request_id+':'+r.result_id}>{r.sample} — {r.parameter}, revision {r.revision}</option>)}
    </select></label>
    {row&&<>
     <p className="text-sm">Issued: {row.source_value} {row.unit} · Proposed: {row.candidate_value} {row.unit}</p>
     <p className="text-sm">Analyst reason: {row.reason}</p><p className="text-sm">Stage: {row.state.stage.replaceAll('_',' ')} — {row.state.last_reason}</p>
     {row.blockers.map(b=><p role="alert" className="text-sm text-destructive" key={b}>{b}</p>)}
     {row.flags.map((f,i)=><p className="text-sm" key={i}>Recorded {f.severity}{f.resolved?' (acknowledged)':''}: {f.message}</p>)}
     {advisoryError&&<p role="alert">Scientific advisory context unavailable; do not approve.</p>}
     {warningMessages.map((m,i)=><p className="text-sm text-warning" key={i}>Scientific advisory: {m}</p>)}
     {(canReview||canQa)&&<>
      <label className="block text-sm">Review decision and explanation<textarea className="block w-full rounded border p-2" maxLength={2000} value={reason} onChange={e=>{setReason(e.target.value);setConfirmed(false);}}/></label>
      <label className="flex gap-2 text-sm"><input type="checkbox" checked={confirmed} onChange={e=>setConfirmed(e.target.checked)}/> I confirm the exact candidate and recorded evidence for this decision.</label>
      <div className="flex flex-wrap gap-2">
       {canReview&&<Button disabled={!reason.trim()||!confirmed} onClick={()=>void transition('reviewed')}>Record supervisory review</Button>}
       {canQa&&<Button disabled={!reason.trim()||!confirmed||!!row.blockers.length||advisoryError||!row.qa_context} onClick={()=>void transition('approved')}>Record independent QA approval</Button>}
       <Button variant="outline" disabled={!reason.trim()||!confirmed} onClick={()=>void transition('returned_to_analyst')}>Return to analyst</Button>
       {canQa&&<Button variant="outline" disabled={!reason.trim()||!confirmed} onClick={()=>void transition('returned_to_supervisor')}>Return to supervisor</Button>}
      </div>
     </>}
    </>}
   </>}
  </fieldset>}
  {message&&<p role="status" className="text-sm">{message}</p>}
 </section>;
}
