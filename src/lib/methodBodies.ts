export const METHOD_BODIES = [
  { value: 'APHA', label: 'APHA (American Public Health Association)' },
  { value: 'ASTM', label: 'ASTM International' },
  { value: 'EPA', label: 'EPA (US Environmental Protection Agency)' },
  { value: 'ISO', label: 'ISO (International Organization for Standardization)' },
  { value: 'AOAC', label: 'AOAC International' },
  { value: 'BS', label: 'BS (British Standards)' },
  { value: 'DIN', label: 'DIN (German Institute for Standardization)' },
  { value: 'NIOSH', label: 'NIOSH (US National Institute for Occupational Safety and Health)' },
  { value: 'Internal', label: 'Internal method' },
] as const;

const listedOrder: string[] = METHOD_BODIES.map((body) => body.value);

export function isListedBody(body: string): boolean {
  return listedOrder.includes(body);
}

export function bodiesInUse(bodies: string[]): string[] {
  return [...new Set(bodies)].sort((a, b) => {
    const ia = listedOrder.indexOf(a);
    const ib = listedOrder.indexOf(b);
    if (ia !== -1 && ib !== -1) return ia - ib;
    if (ia !== -1) return -1;
    if (ib !== -1) return 1;
    return a.localeCompare(b);
  });
}
