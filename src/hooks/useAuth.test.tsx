import { act, cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { AuthProvider, useAuth } from './useAuth';
import { QueryClient } from '@tanstack/react-query';
import { MemoryRouter, Route, Routes, useNavigate } from 'react-router-dom';
import { ProtectedRoute } from '@/components/auth/ProtectedRoute';

const mock = vi.hoisted(() => ({
  event: null as null | ((event: string, session: unknown) => void),
  getSession: vi.fn(),
  from: vi.fn(),
  signOut: vi.fn(),
  toastError: vi.fn(),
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

vi.mock('sonner', () => ({ toast: { error: mock.toastError } }));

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
    <span data-testid="lab">{auth.profile?.organization_id ?? 'none'}</span>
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
    mock.toastError.mockReset();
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


describe('ROLE-13: cached and mounted workspace data follows effective grants', () => {
  let client: QueryClient;
  let assigned: ReturnType<typeof role>[];
  let lab: string;
  let clear: ReturnType<typeof vi.fn>;
  beforeEach(() => {
    client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
    assigned = [role('lab-new','admin'),role('lab-new','qa_officer')];
    lab = 'lab-new';
    clear = vi.fn(() => client.clear());
    mock.event = null;
    mock.getSession.mockReset().mockImplementation(() => new Promise(() => {}));
    mock.from.mockReset().mockImplementation((table: string) => ({
      select: () => ({eq: (_column: string, id: string) => table === 'profiles'
        ? {maybeSingle: async () => profile(id,lab)}
        : Promise.resolve({data:assigned,error:null})}),
    }));
  });
  afterEach(() => { cleanup(); client.clear(); });
  async function open() {
    render(<AuthProvider clearSessionCache={clear}><Consumer/>
      <input aria-label="Workspace draft" defaultValue="" />
    </AuthProvider>);
    emit('SIGNED_IN','new');
    await waitFor(() => expect(screen.getByTestId('admin')).toHaveTextContent('true'));
    clear.mockClear();
    fireEvent.change(screen.getByLabelText('Workspace draft'), {target:{value:'old privileged draft'}});
    client.setQueryData(['workspace'], ['old privileged records']);
  }
  it('disposes cached and locally held records on same-account role revocation and cancels old reads', async () => {
    await open();
    const late = deferred<string[]>();
    const pending = client.fetchQuery({queryKey:['late-workspace'],queryFn:()=>late.promise}).catch(()=>undefined);
    assigned = [role('lab-new','qa_officer')];
    act(() => window.dispatchEvent(new Event('focus')));
    await waitFor(() => expect(screen.getByTestId('admin')).toHaveTextContent('false'));
    expect(screen.getByTestId('qa')).toHaveTextContent('true');
    expect(screen.getByTestId('user')).toHaveTextContent('new');
    expect(clear).toHaveBeenCalledTimes(1);
    expect(screen.getByLabelText('Workspace draft')).toHaveValue('');
    expect(client.getQueryData(['workspace'])).toBeUndefined();
    await act(async()=>{late.resolve(['old results']);await pending;});
    expect(client.getQueryData(['late-workspace'])).toBeUndefined();
  });
  it('also invalidates when the same account changes laboratory', async () => {
    await open();
    lab='lab-other';
    assigned=[role('lab-other','admin'),role('lab-other','qa_officer')];
    emit('TOKEN_REFRESHED','new');
    await waitFor(()=>expect(screen.getByTestId('lab')).toHaveTextContent('lab-other'));
    expect(clear).toHaveBeenCalledTimes(1);
    expect(screen.getByLabelText('Workspace draft')).toHaveValue('');
    expect(client.getQueryData(['workspace'])).toBeUndefined();
  });
  it('does not discard work when effective assignments merely arrive in a different order', async () => {
    await open();
    assigned=[...assigned].reverse();
    const calls=mock.from.mock.calls.length;
    await act(async()=>{
      window.dispatchEvent(new Event('focus'));
      await new Promise(resolve=>setTimeout(resolve,10));
    });
    expect(mock.from.mock.calls.length).toBeGreaterThan(calls);
    expect(clear).not.toHaveBeenCalled();
    expect(screen.getByLabelText('Workspace draft')).toHaveValue('old privileged draft');
    expect(client.getQueryData(['workspace'])).toEqual(['old privileged records']);
  });
});

function WorkspaceProbe() {
  const { signOut } = useAuth();
  return <><h1>Private laboratory data</h1><button onClick={() => void signOut()}>Sign out now</button></>;
}
function SignInProbe() {
  const navigate = useNavigate();
  return <><h1>Sign in required</h1><button onClick={() => navigate(-1)}>Back</button><button onClick={() => navigate('/projects')}>Protected address</button></>;
}

describe('AUTH-09: sign-out and cached workspace isolation', () => {
  let client: QueryClient;
  beforeEach(() => {
    client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
    mock.event = null;
    mock.toastError.mockReset();
    mock.getSession.mockReset().mockImplementation(() => new Promise(() => {}));
    mock.signOut.mockReset().mockResolvedValue({ error: null });
    mock.from.mockReset().mockImplementation((table: string) => ({
      select: () => ({ eq: (_column: string, id: string) => table === 'profiles'
        ? { maybeSingle: async () => profile(id, 'lab-new') }
        : Promise.resolve({ data: [role('lab-new', 'admin')], error: null }) }),
    }));
  });
  afterEach(() => { cleanup(); client.clear(); });

  async function openWorkspace() {
    render(<AuthProvider clearSessionCache={() => client.clear()}>
      <MemoryRouter initialEntries={['/projects', '/projects']}>
        <Routes>
          <Route path="/projects" element={<ProtectedRoute><WorkspaceProbe /></ProtectedRoute>} />
          <Route path="/auth" element={<SignInProbe />} />
        </Routes>
      </MemoryRouter>
    </AuthProvider>);
    emit('SIGNED_IN', 'new');
    await screen.findByRole('heading', { name: 'Private laboratory data' });
    client.setQueryData(['projects'], ['synthetic private project']);
  }

  it('blocks a deactivated account with a previously valid session and stale roles', async () => {
    await openWorkspace();
    mock.from.mockImplementation((table: string) => ({
      select: () => ({ eq: (_column: string, id: string) => table === 'profiles'
        ? { maybeSingle: async () => {const response=profile(id,'lab-new');return {...response,data:{...response.data,deactivated_at:'2026-12-17T00:00:00Z'}};} }
        : Promise.resolve({data:[role('lab-new','admin')],error:null}) }),
    }));
    act(() => window.dispatchEvent(new Event('focus')));
    await screen.findByRole('heading',{name:'Laboratory access deactivated'});
    expect(screen.queryByText('Private laboratory data')).not.toBeInTheDocument();
    expect(client.getQueryData(['projects'])).toBeUndefined();
  });

  it('clears cached and pending results on confirmed logout and blocks Back and a protected address', async () => {
    await openWorkspace();
    const late = deferred<string[]>();
    const pending = client.fetchQuery({queryKey: ['late-projects'], queryFn: () => late.promise}).catch(() => undefined);
    fireEvent.click(screen.getByRole('button', { name: 'Sign out now' }));
    await screen.findByRole('heading', { name: 'Sign in required' });
    expect(client.getQueryData(['projects'])).toBeUndefined();
    await act(async () => { late.resolve(['old synthetic data']); await pending; });
    expect(client.getQueryData(['late-projects'])).toBeUndefined();
    fireEvent.click(screen.getByRole('button', { name: 'Back' }));
    await screen.findByRole('heading', { name: 'Sign in required' });
    fireEvent.click(screen.getByRole('button', { name: 'Protected address' }));
    await screen.findByRole('heading', { name: 'Sign in required' });
    expect(screen.queryByText('Private laboratory data')).not.toBeInTheDocument();
  });

  it('does not claim logout succeeded when the provider rejects it', async () => {
    await openWorkspace();
    mock.signOut.mockResolvedValue({ error: new Error('private provider detail') });
    fireEvent.click(screen.getByRole('button', { name: 'Sign out now' }));
    await waitFor(() => expect(mock.toastError).toHaveBeenCalledWith('Sign-out could not be confirmed. Check your connection and try again.'));
    expect(screen.getByRole('heading', { name: 'Private laboratory data' })).toBeInTheDocument();
    expect(client.getQueryData(['projects'])).toEqual(['synthetic private project']);
  });

  it('clears the cache on an external sign-out event or a change to a different account', async () => {
    await openWorkspace();
    emit('SIGNED_IN', 'second');
    expect(client.getQueryData(['projects'])).toBeUndefined();
    await screen.findByRole('heading', { name: 'Private laboratory data' });
    client.setQueryData(['projects'], ['second synthetic project']);
    emit('SIGNED_OUT', null);
    await screen.findByRole('heading', { name: 'Sign in required' });
    expect(client.getQueryData(['projects'])).toBeUndefined();
  });
});
