/** Registration has two independent transactions: Auth signup and laboratory
 * creation. Never treat an unconfirmed/obfuscated signup user as a session. */
export class RegistrationError extends Error {}
export const validLabSlug = (slug: string) => /^[a-z0-9](?:[a-z0-9-]{0,46}[a-z0-9])$/.test(slug);
export type RegistrationInput = {
  actor?: string; email: string; password: string; fullName: string; labName: string; slug: string;
};
export type RegistrationTransport = {
  slugTaken: (slug: string) => Promise<boolean>;
  signUp: (email: string, password: string, fullName: string) => Promise<{ userId: string | null; sessionUserId: string | null }>;
  currentUser: () => Promise<string | null>;
  register: (actor: string, name: string, slug: string) => Promise<string>;
};
export async function completeRegistration(input: RegistrationInput, transport: RegistrationTransport):
  Promise<{ kind: 'confirm' } | { kind: 'created'; organizationId: string }> {
  if (!validLabSlug(input.slug) || input.labName.trim().length < 2)
    throw new RegistrationError('Enter a laboratory name and a web name of 2–48 letters, numbers or hyphens (no leading or trailing hyphen).');
  if (await transport.slugTaken(input.slug))
    throw new RegistrationError('That laboratory web name is already in use. Choose a different one.');
  let actor = input.actor;
  if (!actor) {
    const signup = await transport.signUp(input.email.trim(), input.password, input.fullName.trim());
    if (!signup.sessionUserId) return { kind: 'confirm' };
    if (!signup.userId || signup.userId !== signup.sessionUserId)
      throw new RegistrationError('Account sign-in could not be verified. Sign in before continuing.');
    actor = signup.userId;
  }
  if (await transport.currentUser() !== actor)
    throw new RegistrationError('Your account session changed. Sign in as the intended administrator and try again.');
  let organizationId: string;
  try {
    organizationId = await transport.register(actor, input.labName.trim(), input.slug);
  } catch (error: unknown) {
    // A second founder may reserve the slug after the initial availability check.
    // Recheck only a uniqueness refusal; other constraints must not be mislabeled.
    if (error && typeof error === 'object' && (error as { code?: unknown }).code === '23505') {
      let taken = false;
      try { taken = await transport.slugTaken(input.slug); } catch { /* preserve the original refusal */ }
      if (taken) throw new RegistrationError('That laboratory web name is already in use. Choose a different one. If your account was created, continue with that account.');
    }
    throw error;
  }
  if (!organizationId) throw new RegistrationError('Laboratory creation was not confirmed. Sign in again to check your workspace before retrying.');
  return { kind: 'created', organizationId };
}
