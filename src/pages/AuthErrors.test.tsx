import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import Auth from './Auth';
import ResetPassword from './ResetPassword';

const mock = vi.hoisted(() => ({
  signIn: vi.fn(), signUp: vi.fn(), resetPasswordForEmail: vi.fn(),
  getSession: vi.fn(), updateUser: vi.fn(), rpc: vi.fn(), signOut: vi.fn(),
  recoveryActor: null as string | null,
}));
vi.mock('@/hooks/useAuth', () => ({ useAuth: () => ({
  user: null, loading: false, signIn: mock.signIn, signUp: mock.signUp,
}) }));
vi.mock('@/integrations/supabase/client', () => ({ supabase: {
  auth: { resetPasswordForEmail: mock.resetPasswordForEmail, getSession: mock.getSession,
    updateUser: mock.updateUser, signUp: mock.signUp, signOut: mock.signOut }, rpc: mock.rpc,
} }));
vi.mock('@/hooks/usePasswordRecovery', () => ({
  usePasswordRecovery: () => mock.recoveryActor,
  currentPasswordRecovery: () => mock.recoveryActor,
  consumePasswordRecovery: (actor: string) => {
    if (mock.recoveryActor !== actor) return false;
    mock.recoveryActor = null;
    return true;
  },
}));
vi.mock('sonner', () => ({ toast: { success: vi.fn(), error: vi.fn() } }));

const hostile = 'private provider token <script>alert(1)</script>';
function login() {
  render(<MemoryRouter><Auth /></MemoryRouter>);
  fireEvent.change(screen.getByLabelText('Email'), { target: { value: 'analyst@example.test' } });
  fireEvent.change(screen.getByLabelText('Password'), { target: { value: 'synthetic-password' } });
  fireEvent.click(screen.getByRole('button', { name: 'Sign In' }));
}
describe('authentication UI provider failures (#44)', () => {
  beforeEach(() => { vi.resetAllMocks(); mock.recoveryActor = null; });
  afterEach(cleanup);
  it('renders an actionable code-based login refusal, not the provider text', async () => {
    mock.signIn.mockResolvedValue({ error: Object.assign(new Error(hostile), { code: 'invalid_credentials' }) });
    login();
    expect(await screen.findByRole('alert')).toHaveTextContent('Invalid email or password');
    expect(screen.queryByText(hostile)).not.toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Sign In' })).toBeEnabled();
  });
  it.each(['invalid_credentials', 'user_not_found', 'email_not_confirmed', 'user_banned', 'user_sso_managed'])(
    'does not reveal account status for %s', async (code) => {
      mock.signIn.mockResolvedValue({ error: Object.assign(new Error(hostile), { code }) });
      login();
      expect(await screen.findByRole('alert')).toHaveTextContent(/^Invalid email or password. Please try again\.$/);
      expect(screen.queryByText(hostile)).not.toBeInTheDocument();
    },
  );
  it('passes existing nonempty credentials through without applying new-password length rules', async () => {
    mock.signIn.mockResolvedValue({ error: null });
    render(<MemoryRouter><Auth /></MemoryRouter>);
    fireEvent.change(screen.getByLabelText('Email'), { target: { value: 'analyst@example.test' } });
    fireEvent.change(screen.getByLabelText('Password'), { target: { value: 'short' } });
    fireEvent.click(screen.getByRole('button', { name: 'Sign In' }));
    await waitFor(() => expect(mock.signIn).toHaveBeenCalledWith('analyst@example.test', 'short'));
  });
  it.each(['success', 'absent-return', 'absent-throw'])(
    'shows the same reset receipt for %s', async (mode) => {
      const absent = Object.assign(new Error(hostile), { code: 'user_not_found' });
      if (mode === 'absent-throw') mock.resetPasswordForEmail.mockRejectedValue(absent);
      else mock.resetPasswordForEmail.mockResolvedValue({ error: mode === 'absent-return' ? absent : null });
      render(<MemoryRouter initialEntries={['/auth?reset=1']}><Auth /></MemoryRouter>);
      fireEvent.change(screen.getByLabelText('Email'), { target: { value: 'analyst@example.test' } });
      fireEvent.click(screen.getByRole('button', { name: 'Send Reset Link' }));
      expect(await screen.findByText('Check your email')).toBeInTheDocument();
      expect(screen.getByText(/If the address is eligible, a password reset link will be sent to/)).toBeInTheDocument();
      expect(screen.queryByRole('alert')).not.toBeInTheDocument();
    },
  );
  it('recovers the login form from a rejected transport without exposing the error', async () => {
    mock.signIn.mockRejectedValue(new Error(hostile));
    login();
    expect(await screen.findByRole('alert')).toHaveTextContent('Sign-in failed');
    expect(screen.queryByText(hostile)).not.toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Sign In' })).toBeEnabled();
  });
  it('handles reset request failures without leaking provider messages', async () => {
    mock.resetPasswordForEmail.mockRejectedValue(Object.assign(new Error(hostile), { code: 'over_email_send_rate_limit' }));
    render(<MemoryRouter><Auth /></MemoryRouter>);
    fireEvent.click(screen.getByRole('button', { name: 'Forgot password?' }));
    fireEvent.change(screen.getByLabelText('Email'), { target: { value: 'analyst@example.test' } });
    fireEvent.click(screen.getByRole('button', { name: 'Send Reset Link' }));
    expect(await screen.findByRole('alert')).toHaveTextContent('Too many email requests');
    expect(screen.queryByText(hostile)).not.toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Send Reset Link' })).toBeEnabled();
  });
  it('withholds the password form if the recovery session cannot be verified', async () => {
    mock.recoveryActor = 'synthetic';
    mock.getSession.mockRejectedValue(new Error(hostile));
    render(<MemoryRouter><ResetPassword /></MemoryRouter>);
    expect(await screen.findByRole('alert')).toHaveTextContent('Recovery session unavailable');
    expect(screen.queryByLabelText('New Password')).not.toBeInTheDocument();
    expect(mock.updateUser).not.toHaveBeenCalled();
    expect(screen.queryByText(hostile)).not.toBeInTheDocument();
  });
  it('shows a safe password-update refusal and lets the user try again', async () => {
    mock.recoveryActor = 'synthetic';
    mock.getSession.mockResolvedValue({ data: { session: { user: { id: 'synthetic' } } }, error: null });
    mock.updateUser.mockRejectedValue(Object.assign(new Error(hostile), { code: 'same_password' }));
    render(<MemoryRouter><ResetPassword /></MemoryRouter>);
    fireEvent.change(await screen.findByLabelText('New Password'), { target: { value: 'synthetic-password' } });
    fireEvent.change(screen.getByLabelText('Confirm Password'), { target: { value: 'synthetic-password' } });
    fireEvent.click(screen.getByRole('button', { name: 'Update Password' }));
    expect(await screen.findByRole('alert')).toHaveTextContent('different from your current password');
    expect(screen.queryByText(hostile)).not.toBeInTheDocument();
    await waitFor(() => expect(screen.getByRole('button', { name: 'Update Password' })).toBeEnabled());
  });
});

describe('AUTH-07/08: recovery event, identity and reset completion', () => {
  beforeEach(() => {
    vi.resetAllMocks();
    mock.recoveryActor = null;
    mock.getSession.mockResolvedValue({ data: { session: { user: { id: 'synthetic' } } }, error: null });
  });
  afterEach(cleanup);
  async function submitReset() {
    fireEvent.change(await screen.findByLabelText('New Password'), { target: { value: 'new-synthetic-password' } });
    fireEvent.change(screen.getByLabelText('Confirm Password'), { target: { value: 'new-synthetic-password' } });
    fireEvent.click(screen.getByRole('button', { name: 'Update Password' }));
  }
  it('rejects an ordinary stored session on a missing, invalid or already-used recovery link', async () => {
    render(<MemoryRouter><ResetPassword /></MemoryRouter>);
    expect(await screen.findByRole('alert')).toHaveTextContent('Invalid or expired reset link');
    expect(screen.getByRole('button', { name: 'Request a new reset link' })).toBeEnabled();
    expect(screen.queryByLabelText('New Password')).not.toBeInTheDocument();
    expect(mock.updateUser).not.toHaveBeenCalled();
  });
  it('rejects a recovery event for an account that is no longer signed in', async () => {
    mock.recoveryActor = 'other-synthetic';
    render(<MemoryRouter><ResetPassword /></MemoryRouter>);
    expect(await screen.findByRole('alert')).toHaveTextContent('Invalid or expired reset link');
    expect(mock.updateUser).not.toHaveBeenCalled();
  });
  it.each(['password','12345678'])('refuses a common replacement password: %s',async(password)=>{
    mock.recoveryActor = 'synthetic';
    render(<MemoryRouter><ResetPassword /></MemoryRouter>);
    fireEvent.change(await screen.findByLabelText('New Password'),{target:{value:password}});
    fireEvent.change(screen.getByLabelText('Confirm Password'),{target:{value:password}});
    fireEvent.click(screen.getByRole('button',{name:'Update Password'}));
    expect(await screen.findByRole('alert')).toHaveTextContent('common password');
    expect(mock.updateUser).not.toHaveBeenCalled();
    expect(mock.recoveryActor).toBe('synthetic');
  });
  it('refuses a non-common replacement password shorter than 15 characters', async () => {
    mock.recoveryActor = 'synthetic';
    mock.getSession.mockResolvedValue({data:{session:{user:{id:'synthetic'}}},error:null});
    render(<MemoryRouter><ResetPassword /></MemoryRouter>);
    fireEvent.change(await screen.findByLabelText('New Password'),{target:{value:'Abcd-23456789!'}});
    fireEvent.change(screen.getByLabelText('Confirm Password'),{target:{value:'Abcd-23456789!'}});
    fireEvent.click(screen.getByRole('button',{name:'Update Password'}));
    expect(await screen.findByRole('alert')).toHaveTextContent('at least 15 characters');
    expect(mock.updateUser).not.toHaveBeenCalled();
  });
  it('rechecks the recovery session before writing the password', async () => {
    mock.recoveryActor = 'synthetic';
    mock.getSession.mockResolvedValueOnce({ data: { session: { user: { id: 'synthetic' } } }, error: null })
      .mockResolvedValueOnce({ data: { session: { user: { id: 'other' } } }, error: null });
    render(<MemoryRouter><ResetPassword /></MemoryRouter>);
    await submitReset();
    expect(await screen.findByRole('alert')).toHaveTextContent('Invalid or expired reset link');
    expect(mock.updateUser).not.toHaveBeenCalled();
  });
  it('consumes a successful recovery and signs out the recovery session before returning to login', async () => {
    mock.recoveryActor = 'synthetic';
    mock.updateUser.mockResolvedValue({ data: { user: { id: 'synthetic' } }, error: null });
    mock.signOut.mockResolvedValue({ error: null });
    render(<MemoryRouter><ResetPassword /></MemoryRouter>);
    await submitReset();
    expect(await screen.findByText('Password Updated')).toBeInTheDocument();
    expect(mock.recoveryActor).toBeNull();
    fireEvent.click(screen.getByRole('button', { name: 'Continue to Sign In' }));
    await waitFor(() => expect(mock.signOut).toHaveBeenCalledWith({ scope: 'local' }));
  });
  it('opens a new reset request directly from the invalid-link route', () => {
    render(<MemoryRouter initialEntries={['/auth?reset=1']}><Auth /></MemoryRouter>);
    expect(screen.getByRole('button', { name: 'Send Reset Link' })).toBeEnabled();
  });
});
