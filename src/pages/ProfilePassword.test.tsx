import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import ProfileSettings from './ProfileSettings';

const mock = vi.hoisted(() => ({
  getSession: vi.fn(), updateUser: vi.fn(), reauthenticate: vi.fn(),
  success: vi.fn(), error: vi.fn(),
}));
vi.mock('@/hooks/useAuth', () => ({
  useAuth: () => ({ user: { id: 'synthetic', email: 'profile@example.test' } }),
}));
vi.mock('@/hooks/useDepartments', () => ({ useDepartments: () => ({ data: [] }) }));
vi.mock('sonner', () => ({ toast: { success: mock.success, error: mock.error } }));
vi.mock('@/integrations/supabase/client', () => ({ supabase: {
  auth: { getSession: mock.getSession, updateUser: mock.updateUser, reauthenticate: mock.reauthenticate },
  from: (table: string) => ({ select: () => ({ eq: () => table === 'profiles' ?
    { single: async () => ({ data: { id: 'synthetic', email: 'profile@example.test', full_name: null, avatar_url: null, created_at: null, updated_at: null }, error: null }) } :
    Promise.resolve({ data: [], error: null }) }) }),
} }));

const replacement = 'new-synthetic-passphrase';
const providerFailure = (code: string) => Object.assign(new Error('private provider diagnostic'), { code });
async function openProfile(password = replacement, confirmation = password) {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  render(<QueryClientProvider client={client}><ProfileSettings /></QueryClientProvider>);
  fireEvent.change(await screen.findByLabelText('New Password'), { target: { value: password } });
  fireEvent.change(screen.getByLabelText('Confirm New Password'), { target: { value: confirmation } });
}
function submit() { fireEvent.click(screen.getByRole('button', { name: 'Update Password' })); }
async function requireCode() {
  mock.updateUser.mockResolvedValueOnce({ data: { user: null }, error: providerFailure('reauthentication_needed') });
  await openProfile();
  submit();
  await screen.findByLabelText('Email verification code');
}
function enterCode(code: string) { fireEvent.change(screen.getByLabelText('Email verification code'), { target: { value: code } }); }

describe('profile password policy and provider-backed reauthentication (#10, #44)', () => {
  beforeEach(() => {
    vi.resetAllMocks();
    mock.getSession.mockResolvedValue({ data: { session: { user: { id: 'synthetic' } } }, error: null });
    mock.updateUser.mockResolvedValue({ data: { user: { id: 'synthetic' } }, error: null });
    mock.reauthenticate.mockResolvedValue({ error: null });
  });
  afterEach(cleanup);

  it.each(['password', 'Abcd-23456789!'])('refuses weak new credentials before the provider call: %s', async (password) => {
    await openProfile(password);
    submit();
    await screen.findByText(password === 'password' ? /Choose a less common password/ : /Password must be at least 15 characters/);
    expect(mock.updateUser).not.toHaveBeenCalled();
    expect(mock.getSession).not.toHaveBeenCalled();
  });

  it('refuses mismatching confirmation', async () => {
    await openProfile(replacement, replacement + 'x');
    submit();
    expect(await screen.findByText("Passwords don't match")).toBeInTheDocument();
    expect(mock.updateUser).not.toHaveBeenCalled();
  });

  it('does not send a password or a verification request for a different session actor', async () => {
    await requireCode();
    mock.getSession.mockResolvedValue({ data: { session: { user: { id: 'other' } } }, error: null });
    fireEvent.click(screen.getByRole('button', { name: 'Send verification code' }));
    await waitFor(() => expect(mock.error).toHaveBeenCalledWith('Could not send a verification code. Check your session and try again.'));
    expect(mock.reauthenticate).not.toHaveBeenCalled();
    enterCode('123456');
    submit();
    await waitFor(() => expect(mock.error).toHaveBeenCalledWith('Password could not be updated. Check your session and try again.'));
    expect(mock.updateUser).toHaveBeenCalledTimes(1);
    expect(mock.success).not.toHaveBeenCalled();
  });

  it('uses provider challenge, permits retry after incorrect code and clears secrets on success', async () => {
    await requireCode();
    expect(screen.getByRole('button', { name: 'Update Password' })).toBeDisabled();
    fireEvent.click(screen.getByRole('button', { name: 'Send verification code' }));
    await waitFor(() => expect(mock.success).toHaveBeenCalledWith('Verification code sent. Check your email.'));
    mock.updateUser.mockResolvedValueOnce({ data: { user: null }, error: providerFailure('reauthentication_not_valid') });
    enterCode('000001');
    submit();
    await waitFor(() => expect(mock.error).toHaveBeenCalledWith('The verification code is invalid or expired. Request a new code and try again.'));
    expect(mock.updateUser).toHaveBeenNthCalledWith(2, { password: replacement, nonce: '000001' });
    expect(screen.getByLabelText('Email verification code')).toHaveValue('');
    expect(screen.getByRole('button', { name: 'Update Password' })).toBeDisabled();
    enterCode('123456');
    submit();
    await waitFor(() => expect(mock.success).toHaveBeenCalledWith('Password updated successfully'));
    expect(mock.updateUser).toHaveBeenNthCalledWith(3, { password: replacement, nonce: '123456' });
    await waitFor(() => expect(screen.queryByLabelText('Email verification code')).not.toBeInTheDocument());
    expect(screen.getByLabelText('New Password')).toHaveValue('');
    expect(screen.getByLabelText('Confirm New Password')).toHaveValue('');
  });

  it('keeps verification available after a rate-limited email request without displaying provider diagnostics', async () => {
    await requireCode();
    mock.reauthenticate.mockResolvedValueOnce({ error: providerFailure('over_email_send_rate_limit') });
    fireEvent.click(screen.getByRole('button', { name: 'Send verification code' }));
    await waitFor(() => expect(mock.error).toHaveBeenCalledWith('Too many email requests. Try again later.'));
    expect(screen.getByLabelText('Email verification code')).toBeInTheDocument();
    await waitFor(() => expect(screen.getByRole('button', { name: 'Send verification code' })).toBeEnabled());
    expect(mock.success).not.toHaveBeenCalled();
  });

  it('accepts a confirmed current-session update without demanding a nonce unnecessarily', async () => {
    await openProfile();
    submit();
    await waitFor(() => expect(mock.success).toHaveBeenCalledWith('Password updated successfully'));
    expect(mock.updateUser).toHaveBeenCalledWith({ password: replacement });
    expect(mock.reauthenticate).not.toHaveBeenCalled();
    expect(screen.queryByLabelText('Email verification code')).not.toBeInTheDocument();
  });
});
