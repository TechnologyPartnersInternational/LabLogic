import { describe, expect, it } from 'vitest';
import { parseResultEntry, type EntryConfig } from './resultEntryParser';
const cfg: EntryConfig = {type:'numeric',mdl:0.01,loq:0.05,min:0,max:10000};
describe('result entry parser',()=>{
  it.each(['abc 12,5','12,5','12abc','NaN','Infinity','1e999','1e-999','-5','10001','9'.repeat(257)])('rejects %s',raw=>expect(parseResultEntry(raw,cfg).ok).toBe(false));
  it.each(['1e3','1.25','.5','+2','0','0e3'])('accepts complete number %s',raw=>expect(parseResultEntry(raw,cfg).ok).toBe(true));
  it('clears a draft without inventing zero',()=>expect(parseResultEntry(' ',cfg)).toMatchObject({ok:true,text:null,value:null,qualifier:null,belowMdl:false}));
  it('keeps qualified bounds out of canonical point values',()=>{
    expect(parseResultEntry('<0.01',cfg)).toMatchObject({ok:true,value:null,qualifier:'<',belowMdl:true});
    expect(parseResultEntry('<1',cfg)).toMatchObject({ok:true,value:null,belowMdl:false});
    expect(parseResultEntry('>10',cfg)).toMatchObject({ok:true,value:null,qualifier:'>'});
    expect(parseResultEntry('ND',cfg)).toMatchObject({ok:true,value:null,belowMdl:true});
  });
  it('separates detection and quantification limits',()=>{
    expect(parseResultEntry('0.001',cfg)).toMatchObject({ok:true,belowMdl:true,belowLoq:false});
    expect(parseResultEntry('0.01',cfg)).toMatchObject({ok:true,belowMdl:false,belowLoq:true});
    expect(parseResultEntry('0.05',cfg)).toMatchObject({ok:true,belowMdl:false,belowLoq:false});
  });
  it('accepts microbiology conventions only for configured result types',()=>{
    expect(parseResultEntry('7.50x10^1',{...cfg,type:'cfu'})).toMatchObject({ok:true,value:75});
    expect(parseResultEntry('TNTC',{...cfg,type:'mpn'})).toMatchObject({ok:true,value:null,qualifier:'TNTC'});
    expect(parseResultEntry('Present',{...cfg,type:'presence_absence'})).toMatchObject({ok:true,value:null,qualifier:'present'});
    expect(parseResultEntry('TNTC',cfg).ok).toBe(false);
    for (const type of ['cfu','mpn'] as const) expect(parseResultEntry('Nil',{...cfg,type})).toEqual({ok:true,text:'Nil',value:null,qualifier:'Nil',belowMdl:false,belowLoq:false});
    expect(parseResultEntry('Nil',cfg).ok).toBe(false);
    expect(parseResultEntry('Nil',{...cfg,type:'presence_absence'}).ok).toBe(false);
  });
  it('rejects loss of precision in the current numeric(12,6) storage contract',()=>{
    const unrestricted: EntryConfig = {type:'cfu',mdl:1,loq:2};
    for(const raw of ['1e-7','0.12345600000000001','1000000','7.50x10^-8','0e999']) expect(parseResultEntry(raw,unrestricted).ok).toBe(false);
    for(const raw of ['0.1234560000','1e-6','999999.999999','<0.0000001']) expect(parseResultEntry(raw,unrestricted).ok).toBe(true);
    expect(parseResultEntry('0.29x10^1',unrestricted)).toMatchObject({ok:true,value:2.9});
  });
  it('allows signed values when explicitly permitted',()=>expect(parseResultEntry('-5',{...cfg,min:-10,mdl:0,loq:0})).toMatchObject({ok:true,value:-5}));
});
