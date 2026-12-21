import { describe, expect, it } from 'vitest';
import { isSpikeConcentrationUnit, verifiedConvertedEntry } from '../../../supabase/functions/_shared/entryUnits';
import { assessBlank, assessDuplicate, assessMatrixSpike, parseSpikeAddedConcentration, QcReading } from '../qcCalculations';
const r = (sampleId: string, value: number | null, extra: Partial<QcReading> = {}): QcReading => ({ sampleId, parameterConfigId: 'synthetic-config', unit: 'mg/L', value, quantified: true, ...extra });
describe('QC arithmetic (#23)', () => {
  it('computes symmetric duplicate RPD and inclusive limits', () => {
    expect(assessDuplicate(r('a', 90), r('b', 110), 20)).toMatchObject({ value: expect.closeTo(20, 8), status: 'pass' });
    expect(assessDuplicate(r('b', 110), r('a', 90), 19).status).toBe('fail');
    expect(assessDuplicate(r('a', 0), r('b', 10), 200)).toEqual({ value: 200, status: 'pass' });
  });
  it('does not assess undefined or censored pairs', () => {
    expect(assessDuplicate(r('a', 0), r('b', 0), 20).value).toBeNull();
    expect(assessDuplicate(r('a', 1), r('b', 1, { quantified: false }), 20).status).toBe('not_assessed');
    expect(assessDuplicate(r('a', 1), r('a', 1), 20).status).toBe('not_assessed');
    expect(assessDuplicate(r('a', 1), r('b', 1, { unit: 'µg/L' }), 20).status).toBe('not_assessed');
    expect(assessDuplicate(r('a', 1), r('b', 1, { parameterConfigId: 'different' }), 20).status).toBe('not_assessed');
  });
  it('computes spike recovery including low or negative recovery', () => {
    const added = { value: 10, unit: 'mg/L' }, limits = { min: 80, max: 120 };
    expect(assessMatrixSpike(r('a', 5), r('b', 15), added, limits)).toEqual({ value: 100, status: 'pass' });
    expect(assessMatrixSpike(r('a', 5), r('b', 13), added, limits)).toEqual({ value: 80, status: 'pass' });
    expect(assessMatrixSpike(r('a', 5), r('b', 4), added, limits)).toEqual({ value: -10, status: 'fail' });
    expect(assessMatrixSpike(r('a', 5), r('b', 15), { ...added, value: 0 }, limits).value).toBeNull();
    expect(assessMatrixSpike(r('a', 5), r('b', 15), { ...added, unit: 'µg/L' }, limits).value).toBeNull();
  });
  it('requires explicit valid limits and does not silently pass a blank', () => {
    expect(assessDuplicate(r('a', 5), r('b', 5)).status).toBe('not_assessed');
    expect(assessBlank(r('a', 0), 0)).toEqual({ value: 0, status: 'pass' });
    expect(assessBlank(r('a', 0.2), 0.1).status).toBe('fail');
    expect(assessBlank(r('a', 0, { quantified: false }), 1).status).toBe('not_assessed');
    expect(assessBlank(r('a', Infinity), 1).value).toBeNull();
    expect(assessBlank(r('a', 1), -1).status).toBe('not_assessed');
    expect(assessMatrixSpike(r('a', 5), r('b', 15), { value: 10, unit: 'mg/L' }, { min: 120, max: 80 }).status).toBe('not_assessed');
  });
});

it('accepts only explicit positive bounded decimal spike additions', () => {
  expect(parseSpikeAddedConcentration(' 10.25 ')).toBe(10.25);
  expect(parseSpikeAddedConcentration('1e-3')).toBe(0.001);
  for (const raw of ['', '0', '-1', 'Infinity', 'NaN', '0x10', '1,000', '2 mg/L', '1e-999', '1e999', '9007199254740992']) {
    expect(parseSpikeAddedConcentration(raw)).toBeNull();
  }
});

it('permits explicit aqueous and solid spike reporting bases, not ambiguous or non-additive units', () => {
  for (const unit of ['mg/L','µg/L as N','mg/kg','ug/kg dry weight','ng/m³','g/kg wet weight']) expect(isSpikeConcentrationUnit(unit)).toBe(true);
  for (const unit of ['', 'ppm', 'ppb', '%', 'pH', '°C', 'mS/cm', 'CFU/100mL']) expect(isSpikeConcentrationUnit(unit)).toBe(false);
  expect(verifiedConvertedEntry('50000','ug/kg','mg/kg','50')).toBe(true);
  expect(verifiedConvertedEntry('50000','ug/kg dry weight','mg/kg wet weight','50')).toBe(false);
  expect(verifiedConvertedEntry('50000','ug/L','mg/kg','50')).toBe(false);
});
