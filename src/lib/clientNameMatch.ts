/** An advisory same-name warning, not a uniqueness restriction. */
export function hasClientNameMatch(name: string, clients: readonly { name: string }[]): boolean {
  const key = (value: string) => value.normalize('NFKC').trim().replace(/\s+/g, ' ').toLowerCase();
  const candidate = key(name);
  return candidate.length > 0 && clients.some(client => key(client.name) === candidate);
}

