export const DEFAULT_PROJECT_NUMBER_FORMAT = 'PRJ-{YYYY}-{SEQ:4}';

// Literal prefixes/separators, one UTC year and one zero-padded sequence.
export function isProjectNumberFormat(value: string): boolean {
  return value.length <= 50 && /^[A-Za-z0-9_.\/-]*\{YYYY\}[A-Za-z0-9_.\/-]*\{SEQ:[3-8]\}[A-Za-z0-9_.\/-]*$(?![\s\S])/.test(value);
}
