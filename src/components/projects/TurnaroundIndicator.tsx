import {useEffect,useState} from 'react';
import {labToday,formatLabDate} from '@/lib/labDates';
import {projectTurnaround,type TurnaroundProject} from '@/lib/projectTurnaround';

/** One clock per register/detail page, including a refresh after a suspended tab wakes. */
export function useTurnaroundToday(){
  const [today,setToday]=useState(()=>labToday());
  useEffect(()=>{
    const refresh=()=>setToday(labToday());
    const id=window.setInterval(refresh,60000);
    window.addEventListener('focus',refresh);
    document.addEventListener('visibilitychange',refresh);
    return ()=>{
      window.clearInterval(id);
      window.removeEventListener('focus',refresh);
      document.removeEventListener('visibilitychange',refresh);
    };
  },[]);
  return today;
}

export function TurnaroundIndicator({project,today}:{project:TurnaroundProject;today:string}){
  const result=projectTurnaround(project,today);
  if(result.kind==='closed')return <span className="text-xs text-muted-foreground">Closed</span>;
  if(result.kind==='unset')return <span className="text-xs text-muted-foreground">Not set</span>;
  if(result.kind==='missing-receipt')return <span className="text-xs text-muted-foreground">Receipt date needed</span>;
  if(result.kind==='future-receipt')return <span className="text-xs text-muted-foreground">Future receipt date</span>;
  if(!('dueDate' in result))return <span className="text-xs text-muted-foreground">TAT cannot be assessed</span>;
  return <div className="text-xs space-y-0.5">
    <span className={result.kind==='overdue'?'font-semibold text-destructive':result.kind==='due-today'?'font-semibold text-warning':'text-foreground'}>
      {result.kind==='overdue'?'Overdue (calendar estimate)':result.kind==='due-today'?'Due today (calendar estimate)':'Due (calendar estimate)'}
    </span>
    <div className="text-muted-foreground">{formatLabDate(result.dueDate)} · {project.tat}</div>
    <span className="sr-only">Based on recorded receipt date and elapsed calendar days. Exact receipt time is not recorded.</span>
  </div>;
}
