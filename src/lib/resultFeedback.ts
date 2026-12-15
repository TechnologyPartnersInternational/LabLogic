import type { Database } from '@/integrations/supabase/types';
import { auditInstant, strictlyBefore, isAuditEntityId, AUDIT_PAGE_SIZE, type AuditCursor } from './auditHistory';

export type FeedbackRow=Database['public']['Functions']['result_feedback_history_for_actor']['Returns'][number];
export function formatRejectionReason(general:string,specific?:string):string {
  const comment=specific?.trim();
  return general.trim()+(comment?'\n\nSpecific issue: '+comment:'');
}
export function prepareFeedbackPage(rows:FeedbackRow[]|null,identity:{orgId:string;resultId:string;revision:string},cursor:AuditCursor|null) {
  if(!Array.isArray(rows)||rows.length>AUDIT_PAGE_SIZE+1||
     rows.some((row,i)=>!row||typeof row.id!=='string'||!isAuditEntityId(row.id)||
       typeof row.created_at!=='string'||auditInstant(row.created_at)===null||
       row.organization_id!==identity.orgId||row.result_id!==identity.resultId||
       row.result_updated_at!==identity.revision||
       !['rejected','reopened','note_saved','resubmitted'].includes(row.event_kind)||
       (i===0?!!cursor&&!strictlyBefore(row,cursor):!strictlyBefore(row,rows[i-1])))||
     new Set(rows.map(r=>r.id)).size!==rows.length) throw new Error('Feedback history could not be verified');
  const visible=rows.slice(0,AUDIT_PAGE_SIZE),last=visible[visible.length-1];
  const next:AuditCursor|null=rows.length>AUDIT_PAGE_SIZE&&last?{id:last.id,created_at:last.created_at}:null;
  return {rows:visible,next};
}
