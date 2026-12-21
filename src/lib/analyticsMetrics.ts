import {isQcSampleType} from './qcSampleTypes';
import {parseResultEntry,type EntryType} from './resultEntryParser';

/** Analytics is a read-only view of visible saved records, not an approval or certificate engine. */
export type SampleRow = {id:string; sample_id:string; project_id:string; matrix:string; status:string; sample_type:string; created_at:string; qc_parent_sample_id:string|null};
export type ProjectRow = {id:string;code:string;title:string;client_id?:string|null;status:string;sample_receipt_date:string|null;results_issued_date:string|null;client?:{name:string}|null};
export type ResultRow = {id:string;sample_id:string;status:string;entered_at:string|null;entered_by:string|null;instrument_id:string|null;rejected_at:string|null;canonical_value:number|null;canonical_unit:string|null;is_below_mdl:boolean|null;is_calculated:boolean;qualifier:string|null;entered_value:string|null;parameter_config_id:string;parameter_config:{matrix:string;canonical_unit:string;mdl:number;loq:number;method:{code:string}|null;parameter:{name:string;department_id:string|null;lab_section:string;result_type:EntryType}|null}|null};
export type DepartmentRow={id:string;name:string};
export type Filters={project:string;matrix:string;department:string};
type Count={label:string;count:number};
const ALL='all';
export function departmentKey(r:ResultRow) {const p=r.parameter_config?.parameter; return p?.department_id ? 'id:'+p.department_id : p?.lab_section ? 'legacy:'+p.lab_section : 'unknown';}
const label=(key:string,departments:readonly DepartmentRow[])=>key.startsWith('id:')?departments.find(d=>d.id===key.slice(3))?.name??'Unresolved department':key.startsWith('legacy:')?key.slice(7).replace(/_/g,' ')+' (legacy)':'Unmapped';
export function counts<T>(rows:readonly T[], name:(row:T)=>string):Count[] {
  const map=new Map<string,number>();
  for(const r of rows){const key=name(r);map.set(key,(map.get(key)??0)+1);}
  return Array.from(map,([label,count])=>({label,count})).sort((a,b)=>b.count-a.count||a.label.localeCompare(b.label));
}
export function dashboardRows(samples:readonly SampleRow[],results:readonly ResultRow[],projects:readonly ProjectRow[],departments:readonly DepartmentRow[],filters:Filters) {
  const visible=new Map(samples.filter(s=>s.status!=='cancelled'&&(filters.project===ALL||s.project_id===filters.project)&&(filters.matrix===ALL||s.matrix===filters.matrix)).map(s=>[s.id,s]));
  const rows=results.filter(r=>visible.has(r.sample_id)&&(filters.department===ALL||departmentKey(r)===filters.department));
  const resultSamples=new Set(rows.map(r=>r.sample_id));
  // A department filter restricts sample and project denominators to samples with visible tests in that department.
  const selected=Array.from(visible.values()).filter(s=>filters.department===ALL||resultSamples.has(s.id));
  const selectedProjects=new Set(selected.map(s=>s.project_id));
  const projectRows=projects.filter(p=>selectedProjects.has(p.id));
  const approved=rows.filter(r=>r.status==='approved');
  const groups=new Map<string,{label:string;approved:number;pending:number}>();
  for(const r of rows){const k=departmentKey(r);const g=groups.get(k)??{label:label(k,departments),approved:0,pending:0};if(r.status==='approved')g.approved++;else g.pending++;groups.set(k,g);}
  const qc=selected.filter(s=>isQcSampleType(s.sample_type));
  const entered=rows.filter(r=>r.entered_at&&r.entered_value?.trim());
  const cohortDates=projectRows.flatMap(p=>{
    if(!p.sample_receipt_date||!p.results_issued_date) return [];
    const start=Date.parse(p.sample_receipt_date.slice(0,10)),end=Date.parse(p.results_issued_date.slice(0,10));
    return Number.isFinite(start)&&Number.isFinite(end)&&end>=start?[{label:p.code,days:(end-start)/86400000}]:[];
  });
  const dateGroups=new Map<string,number[]>();
  for(const p of projectRows){if(!p.sample_receipt_date||!p.results_issued_date)continue;const a=Date.parse(p.sample_receipt_date.slice(0,10)),b=Date.parse(p.results_issued_date.slice(0,10));if(!Number.isFinite(a)||!Number.isFinite(b)||b<a)continue;const k=p.results_issued_date.slice(0,7);dateGroups.set(k,[...(dateGroups.get(k)??[]),(b-a)/86400000]);}
  const tat=Array.from(dateGroups,([month,days])=>({month,days:days.reduce((a,b)=>a+b,0)/days.length,projects:days.length})).sort((a,b)=>a.month.localeCompare(b.month));
  const byClient=new Map<string,{label:string;count:number}>();
  for(const p of projectRows){if(!p.client_id)continue;const g=byClient.get(p.client_id)??{label:p.client?.name??'Client not visible',count:0};g.count++;byClient.set(p.client_id,g);}
  return {samples:selected,projects:projectRows,results:rows,approved:approved.length,departmentWork:Array.from(groups.values()).sort((a,b)=>b.approved+b.pending-a.approved-a.pending),qc,qualityCounts:counts(qc,s=>s.sample_type),rejected:rows.filter(r=>r.status==='rejected'||r.status==='revision_required').length,entered, instruments:counts(entered.filter(r=>!!r.instrument_id?.trim()),r=>r.instrument_id!),clientActivity:Array.from(byClient.values()).sort((a,b)=>b.count-a.count),tat,tatProjects:cohortDates.length,avgTat:cohortDates.length?cohortDates.reduce((a,b)=>a+b.days,0)/cohortDates.length:null};
}
export function departmentOptions(results:readonly ResultRow[],departments:readonly DepartmentRow[]) {
  return Array.from(new Set(results.map(departmentKey)),key=>({key,label:label(key,departments)})).sort((a,b)=>a.label.localeCompare(b.label));
}
/** No numeric substitutions for censored results, no cross-matrix/method/config pooling. */
export function analyticalSeries(samples:readonly SampleRow[],results:readonly ResultRow[]) {
  const bySample=new Map(samples.map(s=>[s.id,s]));
  const groups=new Map<string,{key:string;label:string;unit:string;points:{sample:string;date:string;value:number;project:string}[];excluded:number}>();
  for(const r of results){
    const s=bySample.get(r.sample_id), c=r.parameter_config;
    if(!s||!c?.parameter||c.matrix!==s.matrix||r.status!=='approved'||r.is_calculated!==false||!r.canonical_unit||r.canonical_unit!==c.canonical_unit)continue;
    const key=JSON.stringify([r.parameter_config_id,s.matrix,r.canonical_unit,c.method?.code??null]);
    const g=groups.get(key)??{key,label:c.parameter.name+' · '+s.matrix+' · '+(c.method?.code??'Method not visible'),unit:r.canonical_unit,points:[],excluded:0};
    const raw=r.entered_value?.trim()??'';
    const n=r.canonical_value;
    const parsed=parseResultEntry(raw,{type:c.parameter.result_type,mdl:c.mdl,loq:c.loq});
    if(!parsed.ok||parsed.value===null||parsed.qualifier!==null||parsed.belowMdl||parsed.belowLoq||r.is_below_mdl!==false||!!r.qualifier?.trim()||n===null||!Number.isFinite(n)||!Number.isFinite(c.mdl)||!Number.isFinite(c.loq)||n<Math.max(c.mdl,c.loq)){g.excluded++;}
    else {g.points.push({sample:s.sample_id,date:s.created_at.slice(0,10),value:n,project:s.project_id});}
    groups.set(key,g);
  }
  return Array.from(groups.values()).map(g=>({...g,points:g.points.sort((a,b)=>a.date.localeCompare(b.date)||a.sample.localeCompare(b.sample))})).sort((a,b)=>a.label.localeCompare(b.label));
}
