/** Error payloads from Supabase need not be Error instances. */
export function errorMessage(value: unknown, fallback: string): string {
  if (value && typeof value === 'object' && 'message' in value && typeof value.message === 'string' && value.message.trim()) return value.message;
  return fallback;
}
