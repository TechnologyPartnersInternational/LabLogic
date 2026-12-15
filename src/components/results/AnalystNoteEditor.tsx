import {Button} from '@/components/ui/button';
import {Textarea} from '@/components/ui/textarea';

export function AnalystNoteEditor({savedNote,draftNote,onChange,onSave,editable,saving,returned=false}:{
  savedNote:string|null|undefined;draftNote:string;onChange:(value:string)=>void;onSave:()=>void;
  editable:boolean;saving:boolean;returned?:boolean;
}){
  return <div className="space-y-2">
    {savedNote&&<div className="p-2 rounded bg-muted/50 border">
      <p className="text-xs font-medium">Saved analyst note</p>
      <p className="text-sm whitespace-pre-wrap break-words">{savedNote}</p>
    </div>}
    {editable&&<>
      <Textarea aria-label={returned?'Analyst response':'Analyst comment'} placeholder={returned?'Explain the correction or provide clarification…':'Add a comment or clarification…'}
        rows={3} value={draftNote} onChange={e=>onChange(e.target.value)} disabled={saving}/>
      <p className="text-xs text-muted-foreground">Save All commits your staged values and comments together. A new note replaces the current note; audit history retains previous changes.</p>
      <Button size="sm" disabled={saving||!draftNote.trim()} onClick={onSave}>Save All changes</Button>
    </>}
  </div>;
}
