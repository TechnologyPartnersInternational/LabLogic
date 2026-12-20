import { describe, expect, it } from 'vitest';
import { execFileSync } from 'node:child_process';
import industry from '@/data/industryStarterPacks.json';
import { matrices, matrixCodePattern, matrixLabel } from './matrices';
import { labTemplates, workspaceLabTemplates } from '@/data/labTemplates';

describe('multi-industry catalogue', () => {
  it('ships four additional starter packs and unique matrices without disturbing environmental coverage', () => {
    expect(industry.packs.map(p=>p.id)).toEqual(['petrochemical','food_beverage','agricultural','construction_geotechnical']);
    const codes = [...matrices.map(m=>m.value),...industry.packs.flatMap(p=>p.matrices.map(m=>m.code))];
    expect(codes).toHaveLength(50);
    expect(new Set(codes).size).toBe(50);
    expect(codes.every(c=>matrixCodePattern.test(c))).toBe(true);
    expect(labTemplates).toHaveLength(5);
    expect(matrixLabel('diesel')).toBe('Diesel');
    expect(matrixLabel('custom_fluid')).toBe('Custom Fluid');
  });
  it('has reproducible matrix-specific reference rows, a documented method, result type and unit but no assumed limits', () => {
    const availableMethods = new Set(industry.methods.map(m=>m.code));
    let rows=0;
    for(const p of industry.packs){
      const keys=new Set<string>();
      for(const profile of p.profiles){
        expect(availableMethods.has(profile.methodCode)).toBe(true);
        expect(profile.basis.trim()).not.toBe('');
        expect(profile.unit.trim()).not.toBe('');
        expect(profile).not.toHaveProperty('mdl');
        expect(profile).not.toHaveProperty('loq');
        for(const matrix of profile.matrices){
          expect(p.matrices.some(m=>m.code===matrix)).toBe(true);
          const key=JSON.stringify([matrix,profile.parameterName.toLowerCase(),profile.labSection]);
          expect(keys.has(key)).toBe(false);
          keys.add(key);rows++;
        }
      }
      expect(p.matrices.every(m=>p.profiles.some(r=>r.matrices.includes(m.code)))).toBe(true);
    }
    expect(rows).toBe(639);
    expect(()=>execFileSync(process.execPath,['scripts/generate-industry-catalogues.mjs','--check'])).not.toThrow();
  });
  it('maps all workspace pack previews to the exact shared catalogue sections, not custom prefixed departments',()=>{
    for(const pack of industry.packs){
      const template=workspaceLabTemplates.find(t=>t.id===pack.id)!;
      const expected=[...new Set(pack.profiles.map(p=>p.labSection.replace(/_/g,'-')))].sort();
      expect(template.departments.map(d=>d.slug).sort()).toEqual(expected);
      expect(labTemplates.find(t=>t.id===pack.id)!.departments.every(d=>d.slug.startsWith(pack.id.replace(/_/g,'-')+'-'))).toBe(true);
    }
  });
  it('distinguishes qualitative food pathogen tests from numerical counts',()=>{
    const profiles=industry.packs.find(p=>p.id==='food_beverage')!.profiles;
    expect(profiles.some(p=>p.resultType==='presence_absence' && p.parameterName.includes('Salmonella') && p.unit==='per test portion')).toBe(true);
    expect(profiles.some(p=>p.unit==='CFU/g')).toBe(true);
  });
});
