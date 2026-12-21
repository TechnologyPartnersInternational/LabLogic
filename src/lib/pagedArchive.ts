export const archiveCollections=["organizations","clients","projects","samples","results","departments","parameters","parameter_configs","methods","lab_matrices","lab_starter_packs","test_packages","test_package_parameters","calculation_rule_configs","validation_rule_configs","validation_errors","compliance_documents","user_roles","result_calculation_provenance","qc_spike_assessments","profiles","lab_settings","approval_snapshots","audit_events","issued_certificates","certificate_amendments"] as const;
export type ArchiveCollection=typeof archiveCollections[number];
type Obj=Record<string,unknown>;
const object=(x:unknown):x is Obj=>!!x&&typeof x==='object'&&!Array.isArray(x);
const count=(x:unknown):x is number=>typeof x==='number'&&Number.isSafeInteger(x)&&x>=0;
export function validateArchivePage(text:string,e:{actor:string;lab:string;collection:ArchiveCollection;after:string|null;total:number|null;downloaded:number;limit:number}):{total:number;count:number;next:string|null} {
 const x:unknown=JSON.parse(text);
 if(!object(x)||x.schema_version!==1||x.archive_type!=='laboratory_operational_page'||
 x.exported_by!==e.actor||x.organization_id!==e.lab||x.collection!==e.collection||x.after!==e.after||
 !count(x.total_count)||!count(x.page_size)||x.page_size<1||x.page_size>e.limit||
 !Array.isArray(x.records)||x.records.length>x.page_size||typeof x.has_more!=='boolean'||
 !object(x.coverage)||x.coverage.full_database_backup!==false||x.coverage.cross_page_snapshot!==false)
 throw new Error('Archive page identity or format changed');
 if(e.total!==null&&e.total!==x.total_count)throw new Error('Collection count changed; restart export');
 let previous=e.after;
 for(const row of x.records as unknown[]){
 if(!object(row)||typeof row.key!=='string'||!row.key||row.key.length>128||
 (previous!==null&&row.key<=previous)||!object(row.record)||
 (e.collection==='organizations'?row.record.id!==e.lab:row.record.organization_id!==e.lab))
 throw new Error('Archive row identity or order changed');
 // Bind each cursor to its actual server record identity, not just its order.
 const record=row.record;
 if(e.collection==='issued_certificates'){
   if(record.project_id!==row.key)throw new Error('Certificate archive key changed');
 }else if(e.collection==='certificate_amendments'){
   if(typeof record.project_id!=='string'||!count(record.version)||record.version<2||
      row.key!==record.project_id+'/'+String(record.version).padStart(4,'0'))throw new Error('Certificate amendment archive key changed');
 }else if(e.collection==='lab_matrices'){
   if(typeof record.code!=='string'||!/^[a-z][a-z0-9_]{1,63}$/.test(record.code)||
      row.key!==record.code||record.code==='all'||record.code==='custom'||
      typeof record.label!=='string'||record.label.trim().length<2||record.label.trim().length>100)
     throw new Error('Matrix registry archive key changed');
 }else if(e.collection==='lab_starter_packs'){
   if(typeof record.pack_id!=='string'||!/^[a-z][a-z0-9_]{1,63}$/.test(record.pack_id)||
      row.key!==record.pack_id||typeof record.installed_at!=='string'||
      !Number.isFinite(Date.parse(record.installed_at)))
     throw new Error('Installed starter pack archive key changed');
 }else if(e.collection==='approval_snapshots'){
   // Server function sets UTC; retain exact fractional-second precision.
   if(typeof record.result_id!=='string'||typeof record.approved_at!=='string'||
      row.key!==record.result_id+'/'+record.approved_at.replace('T',' ').replace(/\+00:00$/,'+00'))
     throw new Error('Approval archive key changed');
 }else if(record.id!==row.key)throw new Error('Archive record key changed');
 previous=row.key;
 }
 const seen=e.downloaded+x.records.length;
 if(seen>x.total_count||(x.has_more?x.records.length!==x.page_size||x.next_cursor!==previous||seen>=x.total_count:
 x.next_cursor!==null||seen!==x.total_count))throw new Error('Collection incomplete; restart export');
 return {total:x.total_count,count:x.records.length,next:x.has_more?previous:null};
}

