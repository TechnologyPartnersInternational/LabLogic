import {afterEach,describe,expect,it,vi} from 'vitest';
import {webcrypto} from 'node:crypto';
import {verifiedCertificateBytes} from './certificateArtifact';
const base64=btoa('%PDF-1.4\nsynthetic');
const hash='56eff5be559c9c48e89e6f7763f8b9f6f08183a7b80c8b87e72b98b0f9dd3629';
describe('stored certificate fingerprint',()=>{
 afterEach(()=>vi.unstubAllGlobals());
 it('verifies the original bytes including PostgreSQL base64 line wrapping',async()=>{
  vi.stubGlobal('crypto',webcrypto);
  expect(await verifiedCertificateBytes(base64,hash)).toEqual(Uint8Array.from(atob(base64),c=>c.charCodeAt(0)));
  expect(await verifiedCertificateBytes(base64.slice(0,8)+'\n'+base64.slice(8),hash)).toEqual(await verifiedCertificateBytes(base64,hash));
 });
 it('rejects altered, missing, oversize and malformed artifacts',async()=>{
  vi.stubGlobal('crypto',webcrypto);
  for(const [b,h] of [[base64,'0'.repeat(64)],[base64,null],[null,hash],['wrong',hash],[btoa('not PDF'),hash],[btoa('%PDF-'),hash],['A'.repeat(14000001),hash]])
   await expect(verifiedCertificateBytes(b,h)).rejects.toThrow();
 });
});
