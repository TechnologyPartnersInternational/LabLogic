import {afterEach,describe,expect,it,vi} from 'vitest';
import {createHash,webcrypto} from 'node:crypto';
import {Buffer} from 'node:buffer';
import {organizationLogoReference,packOrganizationLogoPage} from './logoArchive';
const url=(path:string)=>'https://synthetic.test/storage/v1/object/public/org-logos/'+path;
const page=(logo_url:string|null)=>JSON.stringify({collection:'organizations',organization_id:'lab-a',records:[{key:'lab-a',record:{id:'lab-a',logo_url}}]});
describe('organization logo archive',()=>{
 afterEach(()=>vi.unstubAllGlobals());
 it('preserves original JSON and exact SDK-scoped logo bytes',async()=>{
   const text=page(url('lab-a/logo.png')),ref=organizationLogoReference(text,'lab-a',url);
   expect(ref).toEqual({status:'stored',path:'lab-a/logo.png',mime:'image/png'});
   vi.stubGlobal('crypto',webcrypto);
   const bytes=new Uint8Array([1,2,3,4]);
   const blob=new Blob([bytes],{type:'image/png'});
   Object.defineProperty(blob,'arrayBuffer',{value:async()=>bytes.buffer});
   const result=JSON.parse(await packOrganizationLogoPage(text,ref,blob));
   expect(result.archive_page_json).toBe(text);
   expect(result.attachment).toMatchObject({bucket:'org-logos',path:'lab-a/logo.png',mime:'image/png',size:4,sha256:createHash('sha256').update(bytes).digest('hex'),base64:Buffer.from(bytes).toString('base64')});
 });
 it('refuses foreign, ambiguous and unsupported object paths',()=>{
   for(const path of [url('lab-b/logo.png'),url('lab-a/../logo.png'),url('lab-a/%2flogo.png'),url('lab-a/logo.png?x=1'),url('lab-a/x.svg'),'https://synthetic.test/other/logo.png','lab-b/logo.png','javascript:bad'])
     expect(()=>organizationLogoReference(page(path),'lab-a',url)).toThrow();
   expect(()=>organizationLogoReference(page(null),'lab-b',url)).toThrow();
 });
 it('labels external references and missing logos without fetching; supports WebP',async()=>{
   expect(organizationLogoReference(page('lab-a/logo.webp'),'lab-a',url)).toMatchObject({mime:'image/webp'});
   for(const path of [null,'https://other.test/logo.png']){
     const text=page(path),ref=organizationLogoReference(text,'lab-a',url);
     expect(JSON.parse(await packOrganizationLogoPage(text,ref)).attachment.status).toBe(path?'external_reference_not_archived':'no_attachment');
   }
 });
 it('refuses missing, wrong-type or oversized attachments',async()=>{
   const text=page('lab-a/logo.png'),ref=organizationLogoReference(text,'lab-a',url);
   await expect(packOrganizationLogoPage(text,ref)).rejects.toThrow();
   await expect(packOrganizationLogoPage(text,ref,new Blob(['x'],{type:'image/jpeg'}))).rejects.toThrow();
   await expect(packOrganizationLogoPage(text,ref,new Blob([new Uint8Array(2*1024*1024+1)],{type:'image/png'}))).rejects.toThrow();
 });
});
