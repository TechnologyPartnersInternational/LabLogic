import { describe, expect, it } from 'vitest';
import { execFileSync } from 'node:child_process';
import { matrices } from './matrices';
import { starterForMatrix, starterForParameter, starterMethods, starterParameters, starterProfiles } from './matrixCatalogue';

describe('environmental starter catalogue', () => {
  it('covers all twelve concrete matrices, including explicit seawater', () => {
    expect(matrices).toHaveLength(12);
    expect(new Set(starterProfiles.map(p => p.matrix))).toEqual(new Set(matrices.map(m => m.value)));
    for (const matrix of matrices) {
      expect(starterForMatrix(matrix.value).length).toBeGreaterThanOrEqual(25);
    }
  });
  it('has one reference per matrix, analyte and lab section with real method and parameter definitions', () => {
    const keys = starterProfiles.map(p => JSON.stringify([p.matrix, p.parameterName, p.labSection]));
    expect(new Set(keys).size).toBe(keys.length);
    for (const p of starterProfiles) {
      expect(starterMethods.some(m => m.code === p.methodCode)).toBe(true);
      expect(starterParameters.some(a => a.name === p.parameterName && a.labSection === p.labSection)).toBe(true);
      expect(p.unit).not.toBe('');
      expect(p.basis).not.toBe('');
      expect(p).not.toHaveProperty('mdl');
      expect(p).not.toHaveProperty('loq');
    }
    expect(() => execFileSync(process.execPath, ['scripts/generate-environmental-catalogue.mjs', '--check'])).not.toThrow();
  });
  it('separates particulate metals, gaseous THC and speciated VOCs in Air', () => {
    const air = starterForMatrix('air');
    for (const metal of ['Lead', 'Cadmium', 'Chromium', 'Nickel', 'Vanadium', 'Mercury', 'Arsenic', 'Copper', 'Zinc', 'Iron', 'Manganese', 'Cobalt']) {
      const profile = air.find(p => p.parameterName === metal);
      expect(profile?.unit).toBe('µg/m³');
      expect(profile?.basis).toMatch(/particulate/i);
    }
    const thc = starterForParameter('air', {name:' total hydrocarbon content ',lab_section:'instrumentation'});
    expect(thc).toMatchObject({methodCode:'LAB-THC-FID',unit:'ppmC'});
    expect(air.find(p=>p.parameterName==='Volatile Organic Compounds')).toMatchObject({methodCode:'EPA-TO-15A',unit:'µg/m³'});
    expect(starterForParameter('air', {name:'Lead',lab_section:'wet_chemistry'})).toBeUndefined();
  });
});
