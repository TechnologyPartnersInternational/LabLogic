import {useCallback,useLayoutEffect,useRef,useState} from 'react';
import {useBlocker} from 'react-router-dom';
import {AlertDialog,AlertDialogAction,AlertDialogCancel,AlertDialogContent,AlertDialogDescription,AlertDialogFooter,AlertDialogHeader,AlertDialogTitle} from '@/components/ui/alert-dialog';
import {entryExitAction,type EntryActivity} from '@/lib/entryExitGuard';

/** Only the current in-memory entry session can hold a navigation. Security
 * redirects after identity/role loss unmount the session; drafts are not stored
 * in localStorage, shared between users, or retained after authentication loss. */
export function useEntryExitGuard(activity:EntryActivity){
  const latest=useRef(activity);
  useLayoutEffect(()=>{latest.current=activity;},[activity]);
  const blocker=useBlocker(useCallback(()=>entryExitAction(latest.current)!=='allow',[]));
  const [pending,setPending]=useState<(()=>void)|null>(null);
  const guarded=activity.dirty||activity.saving;
  useLayoutEffect(()=>{
    if(!guarded)return;
    const warn=(event:BeforeUnloadEvent)=>{event.preventDefault();event.returnValue='';};
    window.addEventListener('beforeunload',warn);
    return ()=>window.removeEventListener('beforeunload',warn);
  },[guarded]);

  function requestChange(change:()=>void){
    if(entryExitAction(latest.current)==='allow')change();
    else setPending(()=>change);
  }
  const open=blocker.state==='blocked'||pending!==null;
  function cancel(){
    setPending(null);
    if(blocker.state==='blocked')blocker.reset();
  }
  function proceed(){
    if(latest.current.saving)return;
    const change=pending;
    setPending(null);
    if(blocker.state==='blocked')blocker.proceed();
    else change?.();
  }
  const dialog=<AlertDialog open={open} onOpenChange={next=>{if(!next)cancel();}}>
    <AlertDialogContent>
      <AlertDialogHeader>
        <AlertDialogTitle>{activity.saving?'Save in progress':activity.dirty?'Discard unsaved changes?':'Continue?'}</AlertDialogTitle>
        <AlertDialogDescription>
          {activity.saving
            ?'The current save must finish before you can leave this entry session. Do not assume that an interrupted request failed.'
            :activity.dirty
            ?'Leaving this page, project or analyte group will discard the values and comments that have not been saved. Stay here to save or review them.'
            :'The save is no longer running. Continue to the selected page, project or analyte group?'}
        </AlertDialogDescription>
      </AlertDialogHeader>
      <AlertDialogFooter>
        <AlertDialogCancel>Stay here</AlertDialogCancel>
        <AlertDialogAction disabled={activity.saving} onClick={event=>{event.preventDefault();proceed();}}>
          {activity.dirty?'Discard and continue':'Continue'}
        </AlertDialogAction>
      </AlertDialogFooter>
    </AlertDialogContent>
  </AlertDialog>;
  return {requestChange,dialog};
}
