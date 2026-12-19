import { useState } from 'react';
import { useQueryClient } from '@tanstack/react-query';
import { useAuth } from '@/hooks/useAuth';
import type { Sample } from '@/hooks/useSamples';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';

interface Draft { actor: string; lab: string; project: string; id: string; revision: string; field: string; station: string; depth: string }

export function CorrectSampleLabels({sample}: {sample: Sample}) {
  const {user,profile,roles,loading}=useAuth();
  const actor=user?.id;
  const lab=!loading && profile?.id===actor && !profile?.deactivated_at ? profile?.organization_id : null;
  const authorized=!!actor && !!lab && roles.some(r=>r.role==='admin'||r.role==='lab_supervisor');
  const [draft,setDraft]=useState<Draft|null>(null);
  const [pending,setPending]=useState(false);
  const [message,setMessage]=useState('');
  const client=useQueryClient();
  const editable=authorized && sample.status==='received' && !sample.qc_parent_sample_id;
  const current=editable && !!draft && draft.actor===actor && draft.lab===lab && draft.project===sample.project_id
    && draft.id===sample.id && draft.revision===sample.updated_at;
  const changed=!!draft && (draft.field.trim()!==sample.field_id || (draft.station.trim()||null)!==sample.location || (draft.depth.trim()||null)!==sample.depth);
  async function save() {
    if (!draft || !current || !changed || !draft.field.trim() || pending) return;
    setPending(true);setMessage('');
    try {
      const {data,error}=await supabase.rpc('correct_sample_registration_labels',{
        _expected_actor:draft.actor,_expected_lab:draft.lab,_project_id:draft.project,_sample_id:draft.id,
        _expected_updated_at:draft.revision,_field_id:draft.field.trim(),_location:draft.station.trim(),_depth:draft.depth.trim(),
      });
      if(error || data!==draft.id) throw new Error('Correction unconfirmed');
      setMessage('Sample registration corrected. Previous and new details, actor and time are recorded in the audit trail.');
    } catch {
      setMessage('Correction refused or unconfirmed. Refresh the sample. Analytical or QC history requires controlled correction.');
    } finally {
      setDraft(null);
      try {
        await Promise.all(['samples','sample','projects','project-samples','project-report','results','audit-logs']
          .map(key=>client.invalidateQueries({queryKey:[key]})));
      } finally {setPending(false);}
    }
  }
  if (!authorized) return null;
  return <section aria-label="Registration correction" className="space-y-2 border-t pt-3">
    {message && <p role="status" className="text-sm">{message}</p>}
    {!draft ? editable && <Button variant="outline" disabled={pending} onClick={()=>{
      if(actor && lab) {setMessage('');setDraft({actor,lab,project:sample.project_id,id:sample.id,revision:sample.updated_at,
        field:sample.field_id??'',station:sample.location??'',depth:sample.depth??''});}
    }}>Correct registration labels</Button> : <>
      <p className="text-sm text-muted-foreground">Correct field ID, station and depth before analysis. Sample number, matrix and analytical evidence are unchanged.</p>
      {!current && <p role="alert" className="text-sm">The sample or your access has changed. Cancel and reopen the correction.</p>}
      {(['field','station','depth'] as const).map(key=><label key={key} className="block text-sm">
        {key==='field'?'Corrected field ID':key==='station'?'Corrected station':'Corrected depth'}
        <Input id={"correction-"+key} value={draft[key]} disabled={!current||pending} onChange={e=>setDraft({...draft,[key]:e.target.value})}/>
      </label>)}
      <div className="flex gap-2">
        <Button variant="outline" disabled={pending} onClick={()=>setDraft(null)}>Cancel correction</Button>
        <Button disabled={!current||!changed||!draft.field.trim()||pending} onClick={()=>void save()}>Confirm correction</Button>
      </div>
    </>}
  </section>;
}
