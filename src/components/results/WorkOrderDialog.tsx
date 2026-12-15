import { formatLabTimestamp } from '@/lib/labDates';
import {useState,useRef} from 'react';
import {Button} from '@/components/ui/button';
import {Dialog,DialogContent,DialogDescription,DialogHeader,DialogTitle,DialogTrigger} from '@/components/ui/dialog';
import {FileText,Printer} from 'lucide-react';
import {useLabWorkOrder} from '@/hooks/useSampleProgress';
import {workOrderCounts} from '@/lib/departmentWorkOrder';
import {useAuth} from '@/hooks/useAuth';
import {analyticalReadScope} from '@/lib/analyticalReadScope';
import {toast} from 'sonner';

interface WorkOrderDialogProps {projectId:string;labSection:string;departmentId:string;labLabel:string;}

export function WorkOrderDialog(props:WorkOrderDialogProps){
  const {user,profile,roles,loading}=useAuth();
  const scope=analyticalReadScope(user?.id,profile,roles,loading);
  if(!scope.enabled)return null;
  return <WorkOrderSession key={JSON.stringify([scope.key,props.projectId,props.departmentId])} {...props}/>;
}
function WorkOrderSession({projectId,departmentId,labLabel}:WorkOrderDialogProps){
  const [open,setOpen]=useState(false);
  const printRef=useRef<HTMLDivElement>(null);
  const query=useLabWorkOrder(projectId,departmentId,open);
  const order=query.data;
  const printable=query.isSuccess&&!query.isFetching&&!query.isError&&!!order&&order.assignments.length>0;
  const counts=order?workOrderCounts(order):null;
  const handlePrint=()=>{
    if(!printable||!printRef.current)return;
    const win=window.open('','_blank');
    if(!win){toast.error('Allow pop-ups to print the work order.');return;}
    win.opener=null;
    // Static document only. All server fields are React text nodes cloned below.
    win.document.open();
    win.document.write('<!doctype html><html><head><title>Laboratory work order</title><meta http-equiv="Content-Security-Policy" content="default-src \'none\'; style-src \'unsafe-inline\'"><style>body{font:12px system-ui;margin:18px;color:#111}h1{font-size:18px}table{border-collapse:collapse;width:100%;table-layout:fixed}td,th{border:1px solid #aaa;padding:6px;overflow-wrap:anywhere;vertical-align:top;text-align:left}thead{display:table-header-group}tr{break-inside:avoid}p{margin:6px 0}@media print{body{margin:0}}</style></head><body></body></html>');
    win.document.body.appendChild(win.document.importNode(printRef.current,true));
    win.document.close();
    win.focus();
    setTimeout(()=>{if(!win.closed){win.print();win.close();}},250);
  };
  return <Dialog open={open} onOpenChange={setOpen}>
    <DialogTrigger asChild><Button variant="outline" disabled={!projectId||!departmentId}><FileText className="w-4 h-4 mr-2"/>Work Order</Button></DialogTrigger>
    <DialogContent className="max-w-5xl max-h-[90vh] overflow-hidden flex flex-col">
      <DialogHeader>
        <DialogTitle>Work Order – {labLabel}</DialogTitle>
        <DialogDescription>Registered test assignments for this department. This is a planning checklist, not evidence of completion or approval.</DialogDescription>
      </DialogHeader>
      <div className="flex gap-2"><Button variant="outline" onClick={()=>void query.refetch()} disabled={query.isFetching}>Refresh</Button><Button onClick={handlePrint} disabled={!printable}><Printer className="w-4 h-4 mr-2"/>Print</Button></div>
      <div className="overflow-auto">
        {query.isFetching?<p role="status">Loading department assignments…</p>:query.isError?<p role="alert">Work order unavailable. Check your assignment and refresh; no incomplete order can be printed.</p>:order&&counts?(
          <div ref={printRef} className="space-y-3">
            <h1 className="font-semibold text-lg">Laboratory work order</h1>
            <p>{order.project_code} – {order.project_title}</p>
            <p>Department: {order.department_name}</p>
            <p>{counts.samples} samples · {counts.tests} assigned tests</p>
            <p>Generated: {formatLabTimestamp(order.generated_at)}</p>
            {counts.tests===0?<p>No registered tests for this department.</p>:<table aria-label="Department work order assignments" className="w-full border-collapse text-xs">
              <thead><tr>{['Lab / field ID','Matrix / collection date','Parameter','Method / unit','Check'].map(h=><th key={h} className="border p-2 text-left">{h}</th>)}</tr></thead>
              <tbody>{order.assignments.map(a=><tr key={JSON.stringify([a.sample_id,a.config_id])}>
                <td className="border p-2">{a.lab_id}<br/>{a.field_id||'—'}</td>
                <td className="border p-2">{a.matrix}<br/>{a.collection_date}</td>
                <td className="border p-2">{a.parameter_name} ({a.abbreviation})</td>
                <td className="border p-2">{a.method_code}<br/>{a.unit}</td>
                <td className="border p-2">□</td>
              </tr>)}</tbody>
            </table>}
            <p>Checklist only — independently approved results remain in the review and certificate workflows.</p>
          </div>
        ):null}
      </div>
    </DialogContent>
  </Dialog>;
}
