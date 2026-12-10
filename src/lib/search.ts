export function toIlikePattern(query: string): string | null {
  const cleaned = query
    .replace(/[,()"\\%*]/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
  return cleaned.length >= 2 ? `%${cleaned}%` : null;
}

export function listSearchUrl(path: string, term: string): string {
  return `${path}?${new URLSearchParams({ q: term }).toString()}`;
}
