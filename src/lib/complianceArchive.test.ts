import {afterEach,describe,expect,it,vi} from 'vitest';
import {createHash,webcrypto} from 'node:crypto';
import {Buffer} from 'node:buffer';
import {complianceReference,packCompliancePage,assertCompliancePageUnchanged} from './complianceArchive';
const page=(path:string|null)=>JSON.stringify({organization_id:'lab-a',collection:'compliance_documents',records:[{key:'doc',record:{id:'doc',organization_id:'lab-a',file_url:path}}],total_count:1,next_cursor:null,has_more:false});
describe('compliance attachment archive',()=>{
 afterEach(()=>vi.unstubAllGlobals());
 it('preserves exact original JSON and binary with its digest',async()=>{
 const text=page('lab-a/test.pdf'), bytes=new TextEncoder().encode('%PDF-1.4 synthetic');
 vi.stubGlobal('crypto',webcrypto);
 const blob=new Blob([bytes],{type:'application/pdf'});
 Object.defineProperty(blob,'arrayBuffer',{value:async()=>bytes.buffer});
 const packed=JSON.parse(await packCompliancePage(text,complianceReference(text,'lab-a'),blob));
 expect(packed.archive_page_json).toBe(text);
 expect(packed.attachment).toMatchObject({status:'stored',path:'lab-a/test.pdf',mime:'application/pdf',size:bytes.length,sha256:createHash('sha256').update(bytes).digest('hex'),base64:Buffer.from(bytes).toString('base64')});
 });
 it('refuses foreign, traversal, encoded or unsupported paths',()=>{
 for(const path of ['lab-b/test.pdf','lab-a/../test.pdf','lab-a/%2f.pdf','lab-a/a.svg','lab-a/a.pdf?x=1','lab-a/a\\b.pdf'])
 expect(()=>complianceReference(page(path),'lab-a')).toThrow();
 });
 it('marks missing or external references without fetching',async()=>{
 for(const path of [null,'https://example.test/doc.pdf']){
 const text=page(path),ref=complianceReference(text,'lab-a');
 expect(JSON.parse(await packCompliancePage(text,ref)).attachment.status).toBe(path?'external_reference_not_archived':'no_attachment');
 }
 });
 it('compares exact numeric literals and ignores nested records keys and escaped brackets',()=>{
 const a=JSON.stringify({nested:{records:[0]},records:[{note:'"records": [ ]',amount:'EXACT_AMOUNT'}],total_count:1,next_cursor:null,has_more:false}).replace('"EXACT_AMOUNT"','9007199254740992');
 const b=a.replace('9007199254740992','9007199254740993');
 expect(JSON.stringify(JSON.parse(a))).toBe(JSON.stringify(JSON.parse(b)));
 expect(()=>assertCompliancePageUnchanged(a,b)).toThrow();
 expect(()=>assertCompliancePageUnchanged(a,a)).not.toThrow();
 });
 it('rejects missing or mismatched bytes and a changed metadata row',async()=>{
 const text=page('lab-a/test.pdf'),ref=complianceReference(text,'lab-a');
 await expect(packCompliancePage(text,ref)).rejects.toThrow();
 await expect(packCompliancePage(text,ref,new Blob(['x'],{type:'image/png'}))).rejects.toThrow();
 expect(()=>assertCompliancePageUnchanged(text,page('lab-a/other.pdf'))).toThrow();
 expect(()=>assertCompliancePageUnchanged(text,JSON.stringify({...JSON.parse(text),exported_at:'new'}))).not.toThrow();
 });
 it('rejects changes to archive identity even if the retained record bytes are identical',()=>{
 const original={...JSON.parse(page('lab-a/test.pdf')),exported_by:'actor-a',archive_type:'laboratory_operational_records',schema_version:1};
 const raw=JSON.stringify(original);
 for(const patch of [{organization_id:'lab-b'},{collection:'profiles'},{exported_by:'actor-b'},{archive_type:'other'},{schema_version:2}])
 expect(()=>assertCompliancePageUnchanged(raw,JSON.stringify({...original,...patch}))).toThrow();
 expect(()=>assertCompliancePageUnchanged(raw,raw)).not.toThrow();
 });
});
