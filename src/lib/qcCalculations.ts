/** QC arithmetic only: callers must establish the pairing and use an approved SOP. */
export interface QcReading {
  sampleId: string;
  parameterConfigId: string;
  unit: string;
  value: number | null;
  quantified: boolean;
}
export interface QcAssessment {
  value: number | null;
  status: 'pass' | 'fail' | 'not_assessed';
  reason?: string;
}
const unavailable = (reason: string): QcAssessment => ({ value: null, status: 'not_assessed', reason });
const nonnegative = (value: unknown): value is number => typeof value === 'number' && Number.isFinite(value) && value >= 0;
const valid = (r: QcReading): r is QcReading & { value: number } => Boolean(r.sampleId.trim() && r.parameterConfigId.trim() && r.unit.trim()) && r.quantified === true && nonnegative(r.value);
const comparable = (a: QcReading, b: QcReading) => a.sampleId !== b.sampleId && a.parameterConfigId === b.parameterConfigId && a.unit === b.unit;
const assess = (value: number, min: number | undefined, max: number | undefined): QcAssessment => {
  if (!Number.isFinite(value)) return unavailable('Calculation is outside the numerical domain.');
  if (!nonnegative(min) || !nonnegative(max) || min > max) return { value, status: 'not_assessed', reason: 'No valid approved acceptance range supplied.' };
  return { value, status: value >= min && value <= max ? 'pass' : 'fail' };
};

/** Relative percent difference: 100 × |a−b| / mean(a,b). No default limit. */
export function assessDuplicate(a: QcReading, b: QcReading, maxRpd?: number): QcAssessment {
  if (!valid(a) || !valid(b) || !comparable(a,b)) return unavailable('Distinct, comparable quantified sample results are required.');
  const scale = Math.max(a.value,b.value);
  if (scale === 0) return unavailable('RPD is undefined when both results are zero.');
  const mean = a.value / 2 + b.value / 2;
  const rpd = mean >= 2.2250738585072014e-308
    ? (Math.abs(a.value-b.value) / mean) * 100
    : 200 * (Math.abs(a.value-b.value) / scale) / (a.value / scale + b.value / scale);
  return assess(rpd, 0, maxRpd);
}

/** Matrix spike recovery: 100 × (spiked−native)/added; all on the same concentration basis. */
export function assessMatrixSpike(native: QcReading, spiked: QcReading, added: { value: number; unit: string }, limits?: { min: number; max: number }): QcAssessment {
  if (!valid(native) || !valid(spiked) || !comparable(native,spiked)) return unavailable('Distinct, comparable quantified sample results are required.');
  if (!nonnegative(added.value) || added.value === 0 || added.unit !== native.unit) return unavailable('Positive added concentration in the same unit is required.');
  return assess((spiked.value-native.value) / added.value * 100, limits?.min, limits?.max);
}

/** Quantified blank against an explicit maximum; censored blank policy is not inferred. */
export function assessBlank(blank: QcReading, maxConcentration?: number): QcAssessment {
  if (!valid(blank)) return unavailable('A quantified blank is required; censored results need an approved policy.');
  return assess(blank.value, 0, maxConcentration);
}

/** Transient advisory spike preview accepts explicit positive decimal concentration. */
export function parseSpikeAddedConcentration(raw: string): number | null {
  const text = raw.trim();
  if (!/^(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?$/.test(text)) return null;
  const value = Number(text);
  return Number.isFinite(value) && value > 0 && value <= Number.MAX_SAFE_INTEGER ? value : null;
}
