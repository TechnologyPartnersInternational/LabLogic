import { formatLabTimestamp } from '@/lib/labDates';
import {useLayoutEffect,useRef,useState} from 'react';
import {useMutation,useQuery,useQueryClient} from '@tanstack/react-query';
import {Button} from '@/components/ui/button';
import {Dialog,DialogContent,DialogDescription,DialogFooter,DialogHeader,DialogTitle,DialogTrigger} from '@/components/ui/dialog';
import {PlayCircle,Loader2} from 'lucide-react';
import {useAuth} from '@/hooks/useAuth';
import {analyticalReadScope} from '@/lib/analyticalReadScope';
import {eligibleAnalysisIds,parseDepartmentAnalysis,verifiedStart,type AnalysisIdentity,type AnalysisState} from '@/lib/departmentAnalysis';
import {supabase} from '@/integrations/supabase/client';
import {toast} from 'sonner';
interface StartAnalysisButtonProps {projectId:string;departmentId:string;labSection:string;labLabel:string;}
const stateLabels:Record<AnalysisState,string>={ready:'Ready to start',recorded:'Start recorded',underway_unrecorded:'Work underway — start not recorded',complete:'Department approved',closed:'Closed'};
export function StartAnalysisButton(props:StartAnalysisButtonProps){
  const {user,profile,roles,loading}=useAuth();
  const scope=analyticalReadScope(user?.id,profile,roles,loading);
  const permitted=roles.some(r=>r.role==='admin'||(r.role==='lab_supervisor'&&r.department_id===props.departmentId));
  if(!scope.orgId||!user?.id||!permitted||!props.projectId||!props.departmentId)return null;
  const identity={actor_id:user.id,organization_id:scope.orgId,project_id:props.projectId,department_id:props.departmentId};
  const sessionKey=JSON.stringify([scope.key,props.projectId,props.departmentId]);
  return <AnalysisSession key={sessionKey} identity={identity} sessionKey={sessionKey} labLabel={props.labLabel}/>;
}
function AnalysisSession({identity,labLabel,sessionKey}:{identity:AnalysisIdentity;labLabel:string;sessionKey:string}){
  const [open,setOpen]=useState(false);
  const active=useRef(false),busy=useRef(false);
  useLayoutEffect(()=>{active.current=true;return()=>{active.current=false;};},[]);
  const client=useQueryClient();
  const key=['department-analysis',sessionKey];
  const args={_expected_actor:identity.actor_id,_expected_lab:identity.organization_id,_project_id:identity.project_id,_department_id:identity.department_id};
  const query=useQuery({queryKey:key,enabled:open,staleTime:0,queryFn:async()=>{
    const {data,error}=await supabase.rpc('department_analysis_for_actor',args);
    if(error)throw error;
    return parseDepartmentAnalysis(data,identity);
  }});
  const start=useMutation({mutationFn:async(ids:string[])=>{
    const {data,error}=await supabase.rpc('start_department_analysis_for_actor',{...args,_expected_sample_ids:ids});
    if(error)throw error;
    const snapshot=parseDepartmentAnalysis(data,identity);
    if(!verifiedStart(snapshot,ids))throw new Error('Commencement not confirmed');
    return snapshot;
  }});
  const snapshot=query.isSuccess&&!query.isFetching&&!query.isError?query.data:undefined;
  const ids=snapshot?eligibleAnalysisIds(snapshot):[];
  async function handleStart(){
    if(!active.current||busy.current||!ids.length||start.isPending)return;
    busy.current=true;
    try{
      const result=await start.mutateAsync(ids);
      if(active.current){client.setQueryData(key,result);toast.success('Department commencement recorded for '+ids.length+' sample(s)');}
    }catch{
      if(active.current)toast.error('Start not confirmed. Refresh and check recorded commencement before retrying.');
    }finally{
      busy.current=false;
      for(const prefix of ['department-analysis','samples','sample','project-samples','sample-progress','project-samples-progress','dashboard-exact-counts','projects','project'])
        void client.invalidateQueries({queryKey:[prefix]});
    }
  }
  return <Dialog open={open} onOpenChange={next=>{if(!busy.current)setOpen(next);}}>
    <DialogTrigger asChild><Button variant="outline" className="gap-2"><PlayCircle className="w-4 h-4"/>Start Analysis</Button></DialogTrigger>
    <DialogContent className="max-w-2xl">
      <DialogHeader><DialogTitle>Start Analysis — {labLabel}</DialogTitle>
        <DialogDescription>Record commencement for eligible samples assigned to this department only. Existing work without a recorded start is not backdated. Overall sample status and department commencement are distinct.</DialogDescription>
      </DialogHeader>
      {query.isFetching?<p role="status">Checking department assignments…</p>:query.isError?<p role="alert">Department analysis unavailable. Refresh before starting.</p>:snapshot?(
        <div className="space-y-3">
          <p>{ids.length} eligible sample(s) in this department.</p>
          <div className="max-h-72 overflow-auto">
            <table className="w-full text-sm" aria-label="Department analysis commencement"><thead><tr><th className="text-left">Sample</th><th className="text-left">Department state</th><th className="text-left">Recorded start (WAT)</th></tr></thead>
              <tbody>{snapshot.samples.map(s=><tr key={s.sample_id} className="border-t"><td className="p-2">{s.lab_id}</td><td>{stateLabels[s.state]}</td><td>{s.started_at?formatLabTimestamp(s.started_at):'—'}</td></tr>)}</tbody>
            </table>
            {!snapshot.samples.length&&<p>No registered assignments for this department.</p>}
          </div>
        </div>
      ):null}
      <DialogFooter><Button variant="outline" disabled={start.isPending||query.isFetching} onClick={()=>void query.refetch()}>Refresh</Button>
        <Button variant="outline" disabled={start.isPending} onClick={()=>setOpen(false)}>Close</Button>
        <Button onClick={()=>void handleStart()} disabled={!ids.length||start.isPending||query.isFetching}>
          {start.isPending?<Loader2 className="w-4 h-4 mr-2 animate-spin"/>:<PlayCircle className="w-4 h-4 mr-2"/>}Start {ids.length} Sample(s)
        </Button>
      </DialogFooter>
    </DialogContent>
  </Dialog>;
}
