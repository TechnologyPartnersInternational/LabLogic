export type AnalysisState='ready'|'recorded'|'underway_unrecorded'|'complete'|'closed';
export interface AnalysisSample {sample_id:string;lab_id:string;state:AnalysisState;started_at:string|null;}
export interface AnalysisIdentity {actor_id:string;organization_id:string;project_id:string;department_id:string;}
export interface DepartmentAnalysis extends AnalysisIdentity {samples:AnalysisSample[];}
const states:readonly string[]=['ready','recorded','underway_unrecorded','complete','closed'];
function record(v:unknown):v is Record<string,unknown>{return typeof v==='object'&&v!==null&&!Array.isArray(v);}
function nonempty(v:unknown):v is string{return typeof v==='string'&&v.trim().length>0;}
function validTime(v:unknown):v is string{return nonempty(v)&&Number.isFinite(Date.parse(v));}
export function parseDepartmentAnalysis(raw:unknown,identity:AnalysisIdentity):DepartmentAnalysis {
  if(!record(raw)||Object.entries(identity).some(([k,v])=>raw[k]!==v)||!Array.isArray(raw.samples)||raw.samples.length>10000)
    throw new Error('Department analysis response could not be verified');
  const ids=new Set<string>();
  const samples=raw.samples.map((s:unknown):AnalysisSample=>{
    if(!record(s)||!nonempty(s.sample_id)||!nonempty(s.lab_id)||!nonempty(s.state)||!states.includes(s.state)||
      !(s.started_at===null||validTime(s.started_at))||
      (s.state==='recorded'&&s.started_at===null)||
      ((s.state==='ready'||s.state==='underway_unrecorded')&&s.started_at!==null)||ids.has(s.sample_id))
      throw new Error('Department sample state could not be verified');
    ids.add(s.sample_id);
    return {sample_id:s.sample_id,lab_id:s.lab_id,state:s.state as AnalysisState,started_at:s.started_at};
  });
  return {...identity,samples};
}
export function eligibleAnalysisIds(snapshot:DepartmentAnalysis):string[]{return snapshot.samples.filter(s=>s.state==='ready').map(s=>s.sample_id).sort();}
export function verifiedStart(snapshot:DepartmentAnalysis,ids:readonly string[]):boolean {
  if(!ids.length||new Set(ids).size!==ids.length)return false;
  const rows=new Map(snapshot.samples.map(s=>[s.sample_id,s]));
  return ids.every(id=>{const row=rows.get(id);return row?.state==='recorded'&&validTime(row.started_at);});
}
