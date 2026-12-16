/**
 * Translate database/API failures into actionable copy. Never display the
 * server's message, details, hint, constraint name, or record identifiers.
 * Native application errors retain their intentional, user-facing messages.
 */
const databaseMessages: Record<string, string> = {
  '23505': 'A record with these details already exists. Check for an existing record or choose a different identifier.',
  '23503': 'This record is linked to other records. Check those records before continuing.',
  '23502': 'A required value is missing. Check the form and try again.',
  '23514': 'One or more values do not meet the required rules. Review the entries and try again.',
  '22P02': 'An entered value has an invalid format. Review the entries and try again.',
  '22007': 'An entered date is not valid. Check the date and try again.',
  '22003': 'An entered number is outside the supported range. Check the value and try again.',
  '22001': 'An entered value is too long. Shorten it and try again.',
  '42501': 'You do not have permission to make this change. Contact your laboratory administrator.',
  'PGRST301': 'Your session may have expired. Sign in again and retry.',
  'PGRST302': 'Your session may have expired. Sign in again and retry.',
  'PGRST116': 'The record is unavailable or has changed. Refresh the page and try again.',
  '40001': 'The record changed while you were working. Refresh and try again.',
  'PT409': 'The record changed while you were working. Refresh and try again.',
  '40P01': 'Another operation is using this record. Wait briefly and try again.',
  '57014': 'The request timed out. Refresh and check whether it completed before retrying.',
  'P0001': 'This operation is not allowed in the current record state. Check the entered values and workflow status.',
};

// Deterministic stale-record conflicts use PostgREST HTTP 409/PT409 to
// avoid a server retry loop. Keep 40001 recognized for genuine serialization
// failures and older deployments. Neither case should retry a write silently.
export function isConflictError(value: unknown): boolean {
  if (!value || typeof value !== 'object') return false;
  const code = (value as { code?: unknown }).code;
  return code === 'PT409' || code === '40001';
}

export function errorMessage(value: unknown, fallback: string): string {
  if (!value || typeof value !== 'object') return fallback;

  // Supabase/PostgREST payloads can be structural objects or Error subclasses.
  const payload = value as { code?: unknown; message?: unknown; details?: unknown; hint?: unknown };
  if (typeof payload.code === 'string') {
    return Object.prototype.hasOwnProperty.call(databaseMessages, payload.code) ? databaseMessages[payload.code] : fallback;
  }
  if ('details' in payload || 'hint' in payload || !(value instanceof Error)) return fallback;

  const message = value.message.trim();
  if (!message) return fallback;
  // Also fail safely when a raw backend failure has been wrapped in Error.
  if (/duplicate key value violates unique constraint/i.test(message)) return databaseMessages['23505'];
  if (/foreign key constraint/i.test(message)) return databaseMessages['23503'];
  if (/check constraint/i.test(message)) return databaseMessages['23514'];
  if (/row.level security|permission denied/i.test(message)) return databaseMessages['42501'];
  if (/failed to fetch|network error|load failed/i.test(message)) return 'Could not reach LabLogic. Check your connection and refresh before trying again.';
  if (/SQLSTATE|violates .*constraint|syntax error at or near|PostgREST|invalid input syntax|relation .* does not exist/i.test(message)) return fallback;
  return message;
}


