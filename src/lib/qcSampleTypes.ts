// These persisted codes must agree with the sample_type database constraint.
export const QC_SAMPLE_TYPES = ['CS', 'FB', 'TB', 'EB', 'DUP', 'MS', 'MSD'] as const;
export type QcSampleType = typeof QC_SAMPLE_TYPES[number];

export function isQcSampleType(value: unknown): value is QcSampleType {
  return typeof value === 'string' && (QC_SAMPLE_TYPES as readonly string[]).includes(value);
}

export function registrationSampleType(kind: 'normal' | 'qc', qcType?: string): 'grab' | QcSampleType {
  if (kind === 'normal') return 'grab';
  if (!isQcSampleType(qcType)) throw new Error('Choose a valid QC sample type before registering.');
  return qcType;
}

export function isBlankQcSampleType(value: unknown): value is 'FB' | 'TB' | 'EB' {
  return value === 'FB' || value === 'TB' || value === 'EB';
}
