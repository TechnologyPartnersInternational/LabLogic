export type ConfigField = 'canonical_unit' | 'mdl' | 'loq' | 'min_value' | 'max_value' | 'decimal_places';
export type ConfigFields = Record<ConfigField, string>;
export type ConfigValues = { canonical_unit: string; mdl: number; loq: number; min_value: number | null; max_value: number | null; decimal_places: number };
export type ConfigValidation = { ok: true; values: ConfigValues } | { ok: false; errors: Partial<Record<ConfigField, string>> };

/** Match the database numeric(12,6) range without coercing empty fields to zero. */
export function validateParameterConfig(fields: Partial<ConfigFields>): ConfigValidation {
  const errors: Partial<Record<ConfigField, string>> = {};
  const unit = (fields.canonical_unit ?? '').trim();
  if (!unit) errors.canonical_unit = 'Enter the laboratory-approved reporting unit.';
  function number(field: Exclude<ConfigField, 'canonical_unit'>, required: boolean): number | null {
    const raw = (fields[field] ?? '').trim();
    if (!raw) {
      if (required) errors[field] = 'Enter a value explicitly.';
      return null;
    }
    const value = Number(raw);
    if (!/^[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:e[+-]?\d+)?$/i.test(raw) || !Number.isFinite(value)) {
      errors[field] = 'Enter a finite number.';
      return null;
    }
    if (field === 'decimal_places') {
      if (!Number.isInteger(value) || value < 0 || value > 10) errors[field] = 'Use a whole number from 0 to 10.';
    } else {
      if (Math.abs(value) > 999999.999999 || Number(value.toFixed(6)) !== value) errors[field] = 'Use up to six decimal places and six integer digits.';
    }
    return value;
  }
  const mdl = number('mdl', true);
  const loq = number('loq', true);
  const min = number('min_value', false);
  const max = number('max_value', false);
  const decimals = number('decimal_places', true);
  if (mdl !== null && mdl < 0) errors.mdl = 'MDL cannot be negative.';
  if (loq !== null && loq < 0) errors.loq = 'LOQ cannot be negative.';
  if (mdl !== null && loq !== null && loq < mdl) errors.loq = 'LOQ must be at least MDL.';
  if (min !== null && max !== null && max < min) errors.max_value = 'Maximum must be at least minimum.';
  if (Object.keys(errors).length || mdl === null || loq === null || decimals === null) return { ok: false, errors };
  return { ok: true, values: { canonical_unit: unit, mdl, loq, min_value: min, max_value: max, decimal_places: decimals } };
}
