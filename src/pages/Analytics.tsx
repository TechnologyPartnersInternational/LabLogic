import {useLayoutEffect,useMemo,useRef,useState} from 'react';
import {Link} from 'react-router-dom';
import {Bar,BarChart,CartesianGrid,Legend,Line,LineChart,ResponsiveContainer,Tooltip,XAxis,YAxis} from 'recharts';
import {Button} from '@/components/ui/button';
import {WorkspaceHeading,MetricStrip} from '@/components/workspace/Workspace';
import {useAuth} from '@/hooks/useAuth';
import {useDashboardScope} from '@/hooks/useDashboardScope';
import {useCommercialScope} from '@/hooks/useCommercialScope';
import {completeAnalyticsExport} from '@/lib/analyticsIdentity';
import {useLaboratoryAnalytics} from '@/hooks/useLaboratoryAnalytics';
import {analyticalSeries,dashboardRows,departmentOptions,counts,type Filters} from '@/lib/analyticsMetrics';
import {toast} from 'sonner';

const dateString=(date:Date)=>date.toISOString().slice(0,10);
const today=()=>dateString(new Date());
const firstDay=()=>{const d=new Date();d.setUTCDate(d.getUTCDate()-89);return dateString(d);};
const nextDay=(date:string)=>{const d=new Date(date+'T00:00:00Z');d.setUTCDate(d.getUTCDate()+1);return Number.isFinite(d.valueOf())?d.toISOString():'';};
const sections=['Operations','Quality assurance','Analytical results','Resources','Commercial'] as const;
type Section=typeof sections[number];
const allFilters:Filters={project:'all',matrix:'all',department:'all'};
const colors=['hsl(160 65% 38%)','hsl(215 78% 53%)'];
function Bars({title,rows}:{title:string;rows:{label:string;count:number}[]}){
  return <section className="lab-section-card p-4"><h3 className="font-semibold mb-3">{title}</h3>
    {!rows.length?<p className="text-sm text-muted-foreground">No visible data in this selection.</p>:<><div className="h-64"><ResponsiveContainer><BarChart data={rows.slice(0,15)}><CartesianGrid strokeDasharray="3 3"/><XAxis dataKey="label" tick={false}/><YAxis allowDecimals={false}/><Tooltip/><Bar dataKey="count" fill={colors[0]}/></BarChart></ResponsiveContainer></div>
    <ul className="text-sm space-y-1">{rows.map((r,i)=><li className="flex justify-between gap-4" key={i}><span>{r.label}</span><strong>{r.count}</strong></li>)}</ul></>}</section>;
}
export default function Analytics(){const scope=useDashboardScope();return <AnalyticsWorkspace key={JSON.stringify(scope.key)}/>;}
function AnalyticsWorkspace(){
  const scope=useDashboardScope(),identity=useCommercialScope(),{isAdmin,isQaOfficer,isLabSupervisor}=useAuth();
  const active=useRef(false);useLayoutEffect(()=>{active.current=true;return ()=>{active.current=false;};},[]);
  const [start,setStart]=useState(firstDay),[end,setEnd]=useState(today),[filters,setFilters]=useState<Filters>(allFilters);
  const [section,setSection]=useState<Section>('Operations'),[seriesKey,setSeriesKey]=useState(''),[exporting,setExporting]=useState(false);
  const valid=!!start&&!!end&&start<=end&&!!nextDay(end)&&((Date.parse(end)-Date.parse(start))/86400000<=365);
  const query=useLaboratoryAnalytics(start?start+'T00:00:00Z':'',nextDay(end),valid);
  const dataset=scope.enabled&&!query.isError&&!query.isFetching?query.data:undefined;
  const commercial=isAdmin;
  const allowedSections=sections.filter(s=>s!=='Commercial'||commercial);
  const data=useMemo(()=>dataset?dashboardRows(dataset.samples,dataset.results,dataset.projects,dataset.departments,filters):null,[dataset,filters]);
  const series=useMemo(()=>data?analyticalSeries(data.samples,data.results):[],[data]);
  const selectedSeries=series.find(s=>s.key===seriesKey)??series[0];
  const currentSection=allowedSections.includes(section)?section:'Operations';
  const rows=useMemo(()=>{
    if(!data)return [];
    switch(currentSection){
      case 'Operations':return [['Department','Approved','Not approved'],...data.departmentWork.map(r=>[r.label,String(r.approved),String(r.pending)])];
      case 'Quality assurance':return [['QC classification','Sample count'],...data.qualityCounts.map(r=>[r.label,String(r.count)]),['Current rejected/revision required results',String(data.rejected)]];
      case 'Analytical results':return [['Parameter / matrix / method','Sample','Registered date (UTC)','Canonical unit','Quantified value'],...(selectedSeries?.points??[]).map(p=>[selectedSeries!.label,p.sample,p.date,selectedSeries!.unit,String(p.value)])];
      case 'Resources':return [['Recorded instrument','Entered tests'],...data.instruments.map(r=>[r.label,String(r.count)])];
      case 'Commercial':return [['Client','Projects in sample cohort'],...data.clientActivity.map(r=>[r.label,String(r.count)])];
    }
  },[data,currentSection,selectedSeries]);
  async function exportFile(kind:'excel'|'pdf'){
    if(!scope.enabled||!data||query.isError||query.isFetching||exporting)return;
    setExporting(true);
    try{
      const metadata=['LabLogic analytics — '+currentSection,'UTC sample registration cohort: '+start+' to '+end,'Filtered, role-visible live records; not an issued certificate.'];
      if(kind==='excel'){
        const {Workbook}=await import('exceljs');
        const book=new Workbook();const sheet=book.addWorksheet('Analytics');
        metadata.forEach(m=>sheet.addRow([m]));sheet.addRow([]);rows.forEach(row=>sheet.addRow(row));
        const buffer=await book.xlsx.writeBuffer();await completeAnalyticsExport(identity,()=>active.current,()=>{
          const blob=new Blob([new Uint8Array(buffer)],{type:'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'});const url=URL.createObjectURL(blob);
          const a=document.createElement('a');a.href=url;a.download='lablogic-analytics.xlsx';a.click();setTimeout(()=>URL.revokeObjectURL(url),1000);
        });
      }else{
        const {jsPDF}=await import('jspdf');const {default:autoTable}=await import('jspdf-autotable');const doc=new jsPDF({orientation:'landscape'});
        doc.setFontSize(11);doc.text(metadata,10,12);autoTable(doc,{startY:32,head:[rows[0]??[]],body:rows.slice(1),styles:{fontSize:8,overflow:'linebreak'}});await completeAnalyticsExport(identity,()=>active.current,()=>doc.save('lablogic-analytics.pdf'));
      }
    }catch{if(active.current)toast.error('Analytics export could not be created.');}finally{if(active.current)setExporting(false);}
  }
  const changeDate=(setter:(v:string)=>void,value:string)=>{setter(value);setFilters(allFilters);setSeriesKey('');};
  return <div className="lab-workspace space-y-4">
    <WorkspaceHeading title="Analytics & Intelligence" description="Explore laboratory activity and quality using your current access permissions." actions={<><Button variant="outline" disabled={!scope.enabled||!data||query.isFetching||query.isError||exporting||!valid} onClick={()=>void exportFile('excel')}>Excel</Button><Button variant="outline" disabled={!scope.enabled||!data||query.isFetching||query.isError||exporting||!valid} onClick={()=>void exportFile('pdf')}>PDF</Button></>}/>
    <div className="lab-section-card p-4 grid grid-cols-1 md:grid-cols-5 gap-3">
      <label className="text-sm">Registered from (UTC)<input className="block w-full rounded border bg-background p-2" type="date" value={start} onChange={e=>changeDate(setStart,e.target.value)}/></label>
      <label className="text-sm">Registered through (UTC)<input className="block w-full rounded border bg-background p-2" type="date" value={end} onChange={e=>changeDate(setEnd,e.target.value)}/></label>
      <label className="text-sm">Project<select className="block w-full rounded border bg-background p-2" value={filters.project} onChange={e=>setFilters(f=>({...f,project:e.target.value}))}><option value="all">All visible</option>{dataset?.projects.map(p=><option key={p.id} value={p.id}>{p.code} — {p.title}</option>)}</select></label>
      <label className="text-sm">Matrix<select className="block w-full rounded border bg-background p-2" value={filters.matrix} onChange={e=>setFilters(f=>({...f,matrix:e.target.value}))}><option value="all">All</option>{Array.from(new Set(dataset?.samples.map(s=>s.matrix)??[])).sort().map(m=><option key={m} value={m}>{m}</option>)}</select></label>
      <label className="text-sm">Department<select className="block w-full rounded border bg-background p-2" value={filters.department} onChange={e=>setFilters(f=>({...f,department:e.target.value}))}><option value="all">All visible</option>{departmentOptions(dataset?.results??[],dataset?.departments??[]).map(d=><option key={d.key} value={d.key}>{d.label}</option>)}</select></label>
    </div>
    <div className="flex flex-wrap gap-2" aria-label="Analytics views">{allowedSections.map(s=><Button key={s} variant={s===currentSection?'default':'outline'} aria-pressed={s===currentSection} onClick={()=>setSection(s)}>{s}</Button>)}</div>
    {!valid?<p role="alert">Select a valid date range of no more than 366 days.</p>:!scope.enabled||query.isPending||query.isFetching?<p role="status">Loading analytics…</p>:query.isError?<div role="alert">Analytics data unavailable. <Button variant="outline" onClick={()=>void query.refetch()}>Retry</Button></div>:!data?null:<>
      {query.isFetching&&<p role="status" className="text-sm">Refreshing visible data…</p>}
      <p className="text-xs text-muted-foreground">Sample registration cohort. Cancelled samples excluded. Counts reflect records visible to your role, not necessarily the whole laboratory. Live reads are not audit snapshots.</p>
      {currentSection==='Operations'&&<>
        <MetricStrip metrics={[{label:'Samples',value:data.samples.length},{label:'Projects represented',value:data.projects.length},{label:'Approved results',value:data.approved},{label:'Mean project turnaround',value:data.avgTat===null?'—':data.avgTat.toFixed(1)+' days',detail:data.tatProjects+' projects with both dates'}]}/>
        <div className="grid lg:grid-cols-2 gap-4">
          <section className="lab-section-card p-4"><h3 className="font-semibold">Department workload</h3><div className="h-72"><ResponsiveContainer><BarChart data={data.departmentWork}><CartesianGrid strokeDasharray="3 3"/><XAxis dataKey="label" tick={false}/><YAxis allowDecimals={false}/><Tooltip/><Legend/><Bar dataKey="approved" name="Approved" stackId="work" fill={colors[0]}/><Bar dataKey="pending" name="Not approved" stackId="work" fill={colors[1]}/></BarChart></ResponsiveContainer></div><ul className="text-sm">{data.departmentWork.map((d,i)=><li key={i}>{d.label}: {d.approved} approved / {d.pending} not approved</li>)}</ul></section>
          <section className="lab-section-card p-4"><h3 className="font-semibold">Mean recorded turnaround by issue month</h3>{data.tat.length?<div className="h-72"><ResponsiveContainer><LineChart data={data.tat}><CartesianGrid strokeDasharray="3 3"/><XAxis dataKey="month"/><YAxis/><Tooltip/><Line dataKey="days" stroke={colors[0]}/></LineChart></ResponsiveContainer></div>:<p>No projects with both recorded receipt and issue dates.</p>}</section>
        </div>
      </>}
      {currentSection==='Quality assurance'&&<><MetricStrip metrics={[{label:'QC samples',value:data.qc.length},{label:'QC samples with linked parent',value:data.qc.filter(s=>!!s.qc_parent_sample_id).length},{label:'Current rejected or revision required tests',value:data.rejected}]}/><Bars title="QC sample classifications" rows={data.qualityCounts}/><p className="text-sm">QC classifications are not pass/fail assessments. Use the validated QC evidence and approved laboratory limits before drawing conclusions.</p>{scope.canVisit('/validations')&&<Button asChild variant="outline"><Link to="/validations">Open validation dashboard</Link></Button>}</>}
      {currentSection==='Analytical results'&&<section className="lab-section-card p-4 space-y-3"><h3 className="font-semibold">Approved measured result series</h3><label className="block text-sm">Parameter / configuration<select className="block rounded border bg-background p-2 w-full" value={selectedSeries?.key??''} onChange={e=>setSeriesKey(e.target.value)}>{series.map(s=><option key={s.key} value={s.key}>{s.label} ({s.unit})</option>)}</select></label>{selectedSeries?<><p className="text-sm">{selectedSeries.points.length} quantified records; {selectedSeries.excluded} censored, qualified or unverified records excluded. No substituted values.</p>{selectedSeries.points.length>0&&<div className="h-72"><ResponsiveContainer><LineChart data={selectedSeries.points}><CartesianGrid strokeDasharray="3 3"/><XAxis dataKey="date"/><YAxis/><Tooltip/><Line dataKey="value" name={selectedSeries.unit} stroke={colors[0]}/></LineChart></ResponsiveContainer></div>}</>:<p>No comparable approved measured results.</p>}<p className="text-xs text-muted-foreground">Chronological sample registration, not sampling time. No exceedance classification without an approved applicable standard.</p></section>}
      {currentSection==='Resources'&&<><MetricStrip metrics={[{label:'Entered test records',value:data.entered.length},{label:'Recorded instruments',value:data.instruments.length},{label:'Missing instrument ID',value:data.entered.filter(r=>!r.instrument_id?.trim()).length}]}/><Bars title="Test records by instrument" rows={data.instruments}/>{(isAdmin||isQaOfficer||isLabSupervisor)&&<Bars title="Entered records by current analytical status" rows={counts(data.entered,r=>r.status)}/>}<p className="text-sm">Test counts are activity, not instrument capacity utilization or staff productivity rates. No capacity or shift data is assumed.</p></>}
      {currentSection==='Commercial'&&commercial&&<><Bars title="Client activity — projects represented" rows={data.clientActivity}/><p className="text-sm">Revenue, cost per test and profitability are unavailable until actual tenant-authorized financial records are configured. No estimates are substituted.</p></>}
      {currentSection!=='Commercial'&&scope.canVisit('/projects')&&<section className="lab-section-card p-4"><h3 className="font-semibold mb-2">Projects in this selection</h3><ul className="space-y-2 text-sm">{data.projects.map(p=><li key={p.id}><Link className="text-primary underline" to={'/projects/'+p.id}>{p.code} — {p.title}</Link></li>)}</ul>{!data.projects.length&&<p>No matching projects.</p>}</section>}
    </>}
  </div>;
}
