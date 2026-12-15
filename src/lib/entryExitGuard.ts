export interface EntryActivity { dirty:boolean; saving:boolean }
export function entryExitAction(activity:EntryActivity):'allow'|'confirm'|'wait' {
  return activity.saving ? 'wait' : activity.dirty ? 'confirm' : 'allow';
}
