import { act, cleanup, render, screen, waitFor } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { AuthProvider, useAuth } from './useAuth';

const mock = vi.hoisted(() => ({
  event: null as null | ((event: string, session: unknown) => void),
  getSession: vi.fn(),
  from: vi.fn(),
  signOut: vi.fn(),
}));
vi.mock('@/integrations/supabase/client', () => ({supabase: {
  auth: {
    onAuthStateChange: (cb: (event: string, session: unknown) => void) => {
      mock.event = cb;
      return {data: {subscription: {unsubscribe: vi.fn()}}};
    },
    getSession: mock.getSession,
    signOut: mock.signOut,
  },
  from: mock.from,
}}));

function deferred<T>() {
  let resolve!: (value: T) => void;
  const promise = new Promise<T>(done => { resolve = done; });
  return {promise, resolve};
}
const profile = (id: string, organization_id: string) => ({
  data: {id, organization_id, email: id+'@synthetic.test', full_name: id, avatar_url: null, has_completed_tour: true},
  error: null,
});
const role = (organization_id: string, name: string) => ({
  role: name, organization_id, lab_section: null, department_id: null,
});
function Consumer() {
  const auth = useAuth();
  return <div>
    <span data-testid="user">{auth.user?.id ?? 'none'}</span>
    <span data-testid="profile">{auth.profile?.id ?? 'none'}</span>
    <span data-testid="admin">{String(auth.isAdmin)}</span>
    <span data-testid="qa">{String(auth.isQaOfficer)}</span>
    <span data-testid="loading">{String(auth.loading)}</span>
  </div>;
}
function emit(event: string, id: string | null) {
  act(() => { mock.event?.(event, id ? {user: {id}} : null); });
}
function start() { render(<AuthProvider><Consumer/></AuthProvider>); }
describe('session hydration identity isolation (#9, #16)', () => {
  beforeEach(() => {
    mock.event = null;
    mock.getSession.mockReset().mockImplementation(() => new Promise(() => {}));
    mock.from.mockReset();
    mock.signOut.mockReset().mockResolvedValue({error:null});
  });
  afterEach(() => cleanup());

  it('never commits a previous session response after another user signs in', async () => {
    const oldProfile = deferred<ReturnType<typeof profile>>();
    const oldRoles = deferred<{data: ReturnType<typeof role>[]; error: null}>();
    mock.from.mockImplementation((table: string) => ({
      select: () => ({eq: (_column: string, id: string) => table === 'profiles'
        ? {maybeSingle: () => id === 'old' ? oldProfile.promise : Promise.resolve(profile(id,'lab-new'))}
        : id === 'old' ? oldRoles.promise : Promise.resolve({data:[role('lab-new','qa_officer'),role('lab-old','admin')],error:null})}),
    }));
    start();
    emit('SIGNED_IN','old');
    await waitFor(() => expect(mock.from).toHaveBeenCalledTimes(2));
    emit('SIGNED_IN','new');
    expect(screen.getByTestId('admin')).toHaveTextContent('false');
    await waitFor(() => expect(screen.getByTestId('qa')).toHaveTextContent('true'));
    expect(screen.getByTestId('profile')).toHaveTextContent('new');
    expect(screen.getByTestId('admin')).toHaveTextContent('false');
    await act(async () => {
      oldProfile.resolve(profile('old','lab-old'));
      oldRoles.resolve({data:[role('lab-old','admin')],error:null});
      await oldProfile.promise; await oldRoles.promise;
    });
    expect(screen.getByTestId('user')).toHaveTextContent('new');
    expect(screen.getByTestId('profile')).toHaveTextContent('new');
    expect(screen.getByTestId('admin')).toHaveTextContent('false');
    expect(screen.getByTestId('qa')).toHaveTextContent('true');
  });

  it('never restores profile or roles after sign-out during hydration', async () => {
    const p = deferred<ReturnType<typeof profile>>();
    mock.from.mockImplementation((table: string) => ({
      select: () => ({eq: () => table === 'profiles'
        ? {maybeSingle: () => p.promise} : Promise.resolve({data:[role('lab-old','admin')],error:null})}),
    }));
    start(); emit('SIGNED_IN','old');
    await waitFor(() => expect(mock.from).toHaveBeenCalledTimes(2));
    emit('SIGNED_OUT',null);
    await act(async () => { p.resolve(profile('old','lab-old')); await p.promise; });
    expect(screen.getByTestId('user')).toHaveTextContent('none');
    expect(screen.getByTestId('profile')).toHaveTextContent('none');
    expect(screen.getByTestId('admin')).toHaveTextContent('false');
    expect(screen.getByTestId('loading')).toHaveTextContent('false');
  });

  it('hydrates a first token refresh and ignores a stale initial-session response', async () => {
    const initial = deferred<{data:{session:unknown}}>();
    mock.getSession.mockReturnValue(initial.promise);
    mock.from.mockImplementation((table: string) => ({
      select: () => ({eq: (_column: string, id: string) => table === 'profiles'
        ? {maybeSingle: async () => profile(id,'lab-new')} : Promise.resolve({data:[role('lab-new','qa_officer')],error:null})}),
    }));
    start(); emit('TOKEN_REFRESHED','new');
    await waitFor(() => expect(screen.getByTestId('qa')).toHaveTextContent('true'));
    await act(async () => { initial.resolve({data:{session:{user:{id:'old'}}}}); await initial.promise; });
    expect(screen.getByTestId('user')).toHaveTextContent('new');
    expect(screen.getByTestId('profile')).toHaveTextContent('new');
    expect(screen.getByTestId('loading')).toHaveTextContent('false');
  });

  it('refreshes revoked roles when a same-user token renews', async () => {
    let assigned = [role('lab-new','qa_officer')];
    mock.from.mockImplementation((table: string) => ({
      select: () => ({eq: (_column: string, id: string) => table === 'profiles'
        ? {maybeSingle: async () => profile(id,'lab-new')} : Promise.resolve({data:assigned,error:null})}),
    }));
    start(); emit('SIGNED_IN','new');
    await waitFor(() => expect(screen.getByTestId('qa')).toHaveTextContent('true'));
    assigned = [];
    emit('TOKEN_REFRESHED','new');
    await waitFor(() => expect(screen.getByTestId('qa')).toHaveTextContent('false'));
    expect(screen.getByTestId('user')).toHaveTextContent('new');
    expect(screen.getByTestId('profile')).toHaveTextContent('new');
    expect(screen.getByTestId('loading')).toHaveTextContent('false');
  });

  it('refreshes role assignments on returning to the application', async () => {
    let assigned = [role('lab-new','admin')];
    mock.from.mockImplementation((table: string) => ({
      select: () => ({eq: (_column: string, id: string) => table === 'profiles'
        ? {maybeSingle: async () => profile(id,'lab-new')} : Promise.resolve({data:assigned,error:null})}),
    }));
    start(); emit('SIGNED_IN','new');
    await waitFor(() => expect(screen.getByTestId('admin')).toHaveTextContent('true'));
    assigned = [role('lab-new','qa_officer')];
    act(() => window.dispatchEvent(new Event('focus')));
    await waitFor(() => expect(screen.getByTestId('qa')).toHaveTextContent('true'));
    expect(screen.getByTestId('admin')).toHaveTextContent('false');
    expect(screen.getByTestId('loading')).toHaveTextContent('false');
  });
});

