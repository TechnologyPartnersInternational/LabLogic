// AUTH-04: immediate local feedback for new passwords only.
// This small baseline is not a breached-password database or provider enforcement.
// Never normalize the credential that is sent to authentication.
const commonPasswords = new Set([
  'password', 'password1', 'password123', '12345678', '123456789',
  '1234567890', 'qwerty123', 'qwertyuiop', 'letmein123', 'admin123',
  'iloveyou', '11111111', '00000000', 'abcdefgh', '1234abcd',
]);

export function newPasswordError(password: string): string | null {
  const comparison = password.trim().toLowerCase();
  if (password && (!comparison || commonPasswords.has(comparison) || /^(.)\1+$/u.test(comparison))) {
    return 'Choose a less common password, preferably a long unique passphrase.';
  }
  // The approved minimum applies to new credentials, not existing sign-ins.
  // Count Unicode code points; never trim or rewrite the submitted secret.
  if (Array.from(password).length < 15) return 'Password must be at least 15 characters.';
  return null;
}
