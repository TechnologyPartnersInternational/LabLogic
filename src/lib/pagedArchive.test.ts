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
 it('handles empty collections and scoped organization rows',()=>{
 expect(validateArchivePage(JSON.stringify({...first,total_count:0,records:[],has_more:false,next_cursor:null}),e)).toEqual({total:0,count:0,next:null});
 const org={...first,collection:'organizations',total_count:1,has_more:false,next_cursor:null,records:[{key:'lab',record:{id:'lab'}}]};
 expect(validateArchivePage(JSON.stringify(org),{...e,collection:'organizations'}).count).toBe(1);
 expect(()=>validateArchivePage(JSON.stringify({...org,records:[{key:'other',record:{id:'other'}}]}),{...e,collection:'organizations'})).toThrow();
 });
});
