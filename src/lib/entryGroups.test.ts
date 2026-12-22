import {describe,it,expect} from 'vitest';
import {orderedEntryGroups,departmentGroupDraft} from './entryGroups';
const groups=[{key:'anions',label:'Anions / IC'},{key:'physico_chemical',label:'Physical chemistry'},{key:'heavy_metals',label:'Metals'}];
describe('laboratory-specific result entry tabs',()=>{
  it('honors catalogue order and labels without replacing the actual group keys used by entry and bulk upload',()=>{
    expect(orderedEntryGroups(['Heavy Metals','Other','Physico-Chemical','anions'],groups)).toEqual([{key:'anions',label:'Anions / IC'},{key:'Physico-Chemical',label:'Physical chemistry'},{key:'Heavy Metals',label:'Metals'},{key:'Other',label:'Other'}]);
  });
  it('does not combine ambiguous or historic groups or hide an unlisted group',()=>{
    const raw=['Heavy Metals','heavy_metals','A','A'];
    const result=orderedEntryGroups(raw,groups);
    expect(new Set(result.map(g=>g.key))).toEqual(new Set(raw));
    expect(result.every(g=>g.key===g.label)).toBe(true);
    expect(orderedEntryGroups(['anions'],[...groups,{key:'other',label:'anions'}])).toEqual([{key:'anions',label:'anions'}]);
  });
  it('keeps exact group identities when an administrator reorders and adds groups',()=>{
    expect(departmentGroupDraft(['Physical chemistry','New group','Anions / IC'],groups)).toEqual([{key:'physico_chemical',label:'Physical chemistry'},{key:'new_group',label:'New group'},{key:'anions',label:'Anions / IC'}]);
  });
  it('does not synthesize configuration entries when actual results are empty',()=>{
    expect(orderedEntryGroups([],groups)).toEqual([]);
    expect(orderedEntryGroups(['New test group'],[])).toEqual([{key:'New test group',label:'New test group'}]);
  });
});
