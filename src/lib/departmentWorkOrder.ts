/** Work orders contain assignment metadata only, never analytical values. */
export interface WorkOrderAssignment {
  sample_id:string; lab_id:string; field_id:string|null; matrix:string; collection_date:string;
  config_id:string; parameter_name:string; abbreviation:string; method_code:string; unit:string;
}
export interface DepartmentWorkOrder {
  actor_id:string; organization_id:string; project_id:string; department_id:string;
  project_code:string; project_title:string; department_name:string; generated_at:string;
  assignments:WorkOrderAssignment[];
}
type Identity=Pick<DepartmentWorkOrder,'actor_id'|'organization_id'|'project_id'|'department_id'>;
function record(v:unknown):v is Record<string,unknown>{return typeof v==='object'&&v!==null&&!Array.isArray(v);}
function str(v:unknown):v is string{return typeof v==='string'&&v.trim().length>0;}
export function parseDepartmentWorkOrder(raw:unknown,identity:Identity):DepartmentWorkOrder {
  if(!record(raw)||Object.entries(identity).some(([k,v])=>raw[k]!==v)||
      !str(raw.project_code)||!str(raw.project_title)||!str(raw.department_name)||
      !str(raw.generated_at)||!Number.isFinite(Date.parse(raw.generated_at))||
      !Array.isArray(raw.assignments)||raw.assignments.length>10000)
    throw new Error('Work order response could not be verified');
  const keys=new Set<string>();
  const assignments:WorkOrderAssignment[]=raw.assignments.map((a:unknown)=>{
    if(!record(a)||!str(a.sample_id)||!str(a.lab_id)||!(a.field_id===null||typeof a.field_id==='string')||
       !str(a.matrix)||!str(a.collection_date)||!str(a.config_id)||!str(a.parameter_name)||
       !str(a.abbreviation)||!str(a.method_code)||!str(a.unit))
      throw new Error('Incomplete work order assignment');
    const key=JSON.stringify([a.sample_id,a.config_id]);
    if(keys.has(key))throw new Error('Duplicate work order assignment');
    keys.add(key);
    return {sample_id:a.sample_id,lab_id:a.lab_id,field_id:a.field_id,matrix:a.matrix,collection_date:a.collection_date,
      config_id:a.config_id,parameter_name:a.parameter_name,abbreviation:a.abbreviation,method_code:a.method_code,unit:a.unit};
  });
  return {...identity,project_code:raw.project_code,project_title:raw.project_title,department_name:raw.department_name,
    generated_at:raw.generated_at,assignments};
}
export function workOrderCounts(order:DepartmentWorkOrder) {
  return {samples:new Set(order.assignments.map(a=>a.sample_id)).size,tests:order.assignments.length};
}
