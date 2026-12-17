import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import Auth from './Auth';
import ResetPassword from './ResetPassword';

const mock = vi.hoisted(() => ({
  signIn: vi.fn(), signUp: vi.fn(), resetPasswordForEmail: vi.fn(),
  getSession: vi.fn(), updateUser: vi.fn(), rpc: vi.fn(),
}));
vi.mock('@/hooks/useAuth', () => ({ useAuth: () => ({
  user: null, loading: false, signIn: mock.signIn, signUp: mock.signUp,
}) }));
vi.mock('@/integrations/supabase/client', () => ({ supabase: {
  auth: { resetPasswordForEmail: mock.resetPasswordForEmail, getSession: mock.getSession,
    updateUser: mock.updateUser, signUp: mock.signUp }, rpc: mock.rpc,
} }));
vi.mock('sonner', () => ({ toast: { success: vi.fn(), error: vi.fn() } }));

const hostile = 'private provider token <script>alert(1)</script>';
function login() {
  render(<MemoryRouter><Auth /></MemoryRouter>);
  fireEvent.change(screen.getByLabelText('Email'), { target: { value: 'analyst@example.test' } });
  fireEvent.change(screen.getByLabelText('Password'), { target: { value: 'synthetic-password' } });
  fireEvent.click(screen.getByRole('button', { name: 'Sign In' }));
}
describe('authentication UI provider failures (#44)', () => {
  beforeEach(() => { vi.resetAllMocks(); });
  afterEach(cleanup);
  it('renders an actionable code-based login refusal, not the provider text', async () => {
    mock.signIn.mockResolvedValue({ error: Object.assign(new Error(hostile), { code: 'invalid_credentials' }) });
    login();
    expect(await screen.findByRole('alert')).toHaveTextContent('Invalid email or password');
    expect(screen.queryByText(hostile)).not.toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Sign In' })).toBeEnabled();
  });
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
    mock.getSession.mockRejectedValue(new Error(hostile));
    render(<MemoryRouter><ResetPassword /></MemoryRouter>);
    expect(await screen.findByRole('alert')).toHaveTextContent('Recovery session unavailable');
    expect(screen.queryByLabelText('New Password')).not.toBeInTheDocument();
    expect(mock.updateUser).not.toHaveBeenCalled();
    expect(screen.queryByText(hostile)).not.toBeInTheDocument();
  });
  it('shows a safe password-update refusal and lets the user try again', async () => {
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
