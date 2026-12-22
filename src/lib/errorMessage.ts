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
  'LL012': 'An invited department is no longer active. Contact your laboratory administrator to review the invitation.',
  'LL016': 'The laboratory must retain at least one administrator. Assign another administrator before removing this role.',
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

/** Untrusted API/provider error messages must never be copied to the UI.
 * Use stable codes, not message matching. Unknown failures get contextual guidance.
 * See https://supabase.com/docs/guides/auth/debugging/error-codes
 */
const authMessages: Record<string, string> = {
  invalid_credentials: 'Invalid email or password. Please try again.',
  email_not_confirmed: 'Confirm your email using the verification link before signing in.',
  weak_password: 'Choose a stronger password that meets the laboratory password requirements.',
  same_password: 'Choose a password different from your current password.',
  over_request_rate_limit: 'Too many requests. Try again in a few minutes.',
  over_email_send_rate_limit: 'Too many email requests. Try again later.',
  otp_expired: 'This link has expired. Request a new link and try again.',
  flow_state_expired: 'This sign-in or recovery link has expired. Request a new link.',
  flow_state_not_found: 'This sign-in or recovery link is unavailable. Request a new link.',
  session_not_found: 'Your session has expired. Sign in again.',
  refresh_token_not_found: 'Your session has expired. Sign in again.',
  reauthentication_needed: 'Verify your identity before changing your password.',
  reauthentication_not_valid: 'The verification code is invalid or expired. Request a new code and try again.',
  signup_disabled: 'Account registration is unavailable. Contact your laboratory administrator.',
  email_provider_disabled: 'Account registration is unavailable. Contact your laboratory administrator.',
  email_address_invalid: 'Enter a valid email address and try again.',
  captcha_failed: 'Complete the security check and try again.',
};

/** Use at external-error boundaries even when the provider returns an Error subclass. */
export function providerErrorMessage(value: unknown, fallback: string): string {
  if (!value || typeof value !== 'object') return fallback;
  const { code } = value as { code?: unknown };
  if (typeof code !== 'string') return fallback;
  if (Object.prototype.hasOwnProperty.call(authMessages, code)) return authMessages[code];
  if (Object.prototype.hasOwnProperty.call(databaseMessages, code)) return databaseMessages[code];
  return fallback;
}

/** Public sign-in must not identify existing, unconfirmed, suspended or SSO accounts. */
export function signInErrorMessage(value: unknown): string {
  const fallback = 'Sign-in failed. Check your credentials and connection, then try again.';
  const code = value && typeof value === 'object' ? (value as { code?: unknown }).code : undefined;
  if (typeof code !== 'string') return fallback;
  if (['invalid_credentials', 'user_not_found', 'email_not_confirmed', 'user_banned', 'user_sso_managed', 'weak_password'].includes(code)) {
    return 'Invalid email or password. Please try again.';
  }
  if (['over_request_rate_limit', 'captcha_failed'].includes(code)) return providerErrorMessage(value, fallback);
  return fallback;
}

/** A reset request for an absent account must look like a successful request. */
export function isAbsentResetAccount(value: unknown): boolean {
  return Boolean(value && typeof value === 'object' && (value as { code?: unknown }).code === 'user_not_found');
}
