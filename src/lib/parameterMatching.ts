export interface ParameterLabels {
  abbreviation?: string | null;
  parameterName?: string | null;
}

const IGNORED_CHARACTERS = /[\s\-‐‑‒–—−]/g;

export function normaliseParameterLabel(label: string | null | undefined): string {
  if (!label) return '';
  return label.normalize('NFKC').toLowerCase().replace(IGNORED_CHARACTERS, '');
}

export function matchesParameter(param: ParameterLabels, aliases: readonly string[]): boolean {
  const abbreviation = normaliseParameterLabel(param.abbreviation);
  const name = normaliseParameterLabel(param.parameterName);
  return aliases.some(alias => {
    const target = normaliseParameterLabel(alias);
    return target !== '' && (target === abbreviation || target === name);
  });
}

export function findParameter<T extends ParameterLabels>(
  params: readonly T[],
  aliases: readonly string[],
): T | undefined {
  return params.find(param => matchesParameter(param, aliases));
}

export function resolveParameterKey(
  param: ParameterLabels,
  aliasMap: Readonly<Record<string, readonly string[]>>,
): string | null {
  for (const [key, aliases] of Object.entries(aliasMap)) {
    if (matchesParameter(param, aliases)) return key;
  }
  return null;
}
