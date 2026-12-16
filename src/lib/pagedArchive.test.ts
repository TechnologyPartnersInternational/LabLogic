import {describe,expect,it} from 'vitest';
import {validateArchivePage,type ArchiveCollection} from './pagedArchive';
const e={actor:'actor',lab:'lab',collection:'results' as ArchiveCollection,after:null,total:null,downloaded:0,limit:2};
const row=(key:string,lab='lab')=>({key,record:{id:key,organization_id:lab}});
const first={schema_version:1,archive_type:'laboratory_operational_page',exported_by:'actor',organization_id:'lab',collection:'results',after:null,page_size:2,total_count:3,has_more:true,next_cursor:'b',records:[row('a'),row('b')],coverage:{full_database_backup:false,cross_page_snapshot:false}};
describe('bounded archive',()=>{
 it('accounts for every row in ordered pages',()=>{
 expect(validateArchivePage(JSON.stringify(first),e)).toEqual({total:3,count:2,next:'b'});
 expect(validateArchivePage(JSON.stringify({...first,after:'b',records:[row('c')],has_more:false,next_cursor:null}),{...e,after:'b',total:3,downloaded:2})).toEqual({total:3,count:1,next:null});
 });
 it('rejects stale identity, tenant, collection, and cursor',()=>{
 for(const patch of [{exported_by:'other'},{organization_id:'other'},{collection:'clients'},{after:'x'},{records:[row('a','other'),row('b')]}])expect(()=>validateArchivePage(JSON.stringify({...first,...patch}),e)).toThrow();
 });
 it('rejects duplicates, malformed continuation, partial pages, wrong totals',()=>{
 for(const patch of [{records:[row('a'),row('a')]},{records:[row('b'),row('a')]},{next_cursor:'z'},{records:[row('a')]},{has_more:false,next_cursor:null},{total_count:1}])expect(()=>validateArchivePage(JSON.stringify({...first,...patch}),e)).toThrow();
 expect(()=>validateArchivePage(JSON.stringify({...first,after:'b',records:[row('c')],total_count:4,has_more:false,next_cursor:null}),{...e,after:'b',total:3,downloaded:2})).toThrow();
 });
 it('binds cursors to actual records and immutable certificate versions',()=>{
 expect(()=>validateArchivePage(JSON.stringify({...first,records:[{key:'a',record:{id:'wrong',organization_id:'lab'}},row('b')]}),e)).toThrow();
 const cert={...first,collection:'issued_certificates',page_size:1,total_count:1,has_more:false,next_cursor:null,records:[{key:'p',record:{project_id:'p',organization_id:'lab'}}]};
 expect(validateArchivePage(JSON.stringify(cert),{...e,collection:'issued_certificates'}).count).toBe(1);
 expect(()=>validateArchivePage(JSON.stringify({...cert,records:[{key:'p',record:{project_id:'wrong',organization_id:'lab'}}]}),{...e,collection:'issued_certificates'})).toThrow();
 const amended={...cert,collection:'certificate_amendments',records:[{key:'p/0002',record:{project_id:'p',version:2,organization_id:'lab'}}]};
 expect(validateArchivePage(JSON.stringify(amended),{...e,collection:'certificate_amendments'}).count).toBe(1);
 expect(()=>validateArchivePage(JSON.stringify({...amended,records:[{key:'p/0002',record:{project_id:'p',version:3,organization_id:'lab'}}]}),{...e,collection:'certificate_amendments'})).toThrow();
 const snapshot={...cert,collection:'approval_snapshots',records:[{key:'r/2026-12-13 12:00:00.123456+00',record:{result_id:'r',approved_at:'2026-12-13T12:00:00.123456+00:00',organization_id:'lab'}}]};
 expect(validateArchivePage(JSON.stringify(snapshot),{...e,collection:'approval_snapshots'}).count).toBe(1);
 expect(()=>validateArchivePage(JSON.stringify({...snapshot,records:[{key:'r/2026-12-13 12:00:00.123457+00',record:snapshot.records[0].record}]}),{...e,collection:'approval_snapshots'})).toThrow();
 });
 it('validates tenant registry and installed-pack identities and pagination',()=>{
   for(const [collection,keys,field,extra] of [
      ['lab_matrices',['diesel','hydraulic_fluid','soil'],'code',{label:'Test Matrix'}],
      ['lab_starter_packs',['agricultural','environmental','petrochemical'],'pack_id',{installed_at:'2026-12-16T14:00:00.123456+00:00'}],
   ] as const){
     const context={...e,collection};
     const records=keys.map(key=>({key,record:{[field]:key,organization_id:'lab',...extra}}));
     const page={...first,collection,records:records.slice(0,2),next_cursor:keys[1]};
     expect(validateArchivePage(JSON.stringify(page),context)).toEqual({total:3,count:2,next:keys[1]});
     expect(validateArchivePage(JSON.stringify({...page,after:keys[1],records:records.slice(2),has_more:false,next_cursor:null}),
       {...context,after:keys[1],total:3,downloaded:2})).toEqual({total:3,count:1,next:null});
     for(const record of [
       {...records[0],record:{...records[0].record,organization_id:'other'}},
       {...records[0],record:{...records[0].record,[field]:'wrong_key'}},
     ]) expect(()=>validateArchivePage(JSON.stringify({...page,records:[record,records[1]]}),context)).toThrow();
   }
 });
 it('handles empty collections and scoped organization rows',()=>{
 expect(validateArchivePage(JSON.stringify({...first,total_count:0,records:[],has_more:false,next_cursor:null}),e)).toEqual({total:0,count:0,next:null});
 const org={...first,collection:'organizations',total_count:1,has_more:false,next_cursor:null,records:[{key:'lab',record:{id:'lab'}}]};
 expect(validateArchivePage(JSON.stringify(org),{...e,collection:'organizations'}).count).toBe(1);
 expect(()=>validateArchivePage(JSON.stringify({...org,records:[{key:'other',record:{id:'other'}}]}),{...e,collection:'organizations'})).toThrow();
 });
});

