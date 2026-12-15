/** Parse only explicit finite numbers; never silently retain a cleared or malformed input. */
export function parseCalculationDraft(draft: Record<string, string>): Record<string, number> | null {
  const parsed: Record<string, number> = Object.create(null);
  for (const [key, raw] of Object.entries(draft)) {
    if (!raw.trim() || !/^[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?$/.test(raw.trim())) return null;
    const value = Number(raw);
    if (!Number.isFinite(value)) return null;
    parsed[key] = value;
  }
  return parsed;
}
