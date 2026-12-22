import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { act, cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { ProjectClientVisibility } from './ProjectClientVisibility';
import type { Project } from '@/hooks/useProjects';

const state = vi.hoisted(() => ({
  rpc: vi.fn(), requireIdentity: vi.fn(),
  auth: { isAdmin: false, isAnalyst: true, isLabSupervisor: false, isQaOfficer: false, user: { id: 'actor' }, profile: { id: 'actor' } },
  scope: { enabled: true, userId: 'actor', orgId: 'lab', key: ['actor', 'lab', 'analyst'] },
}));
vi.mock('@/hooks/useAuth', () => ({ useAuth: () => state.auth }));
vi.mock('@/hooks/useCommercialScope', () => ({
  useCommercialScope: () => state.scope,
  requireCommercialIdentity: state.requireIdentity,
}));
vi.mock('@/integrations/supabase/client', () => ({ supabase: { rpc: state.rpc } }));

const project: Project = {
  id: 'project', code: 'SYN-1', title: 'Synthetic project', status: 'active',
  client_id: 'client', analyst_client_name_visible: false,
  location: null, notes: null, sample_collection_date: null, sample_receipt_date: null,
  analysis_start_date: null, analysis_end_date: null, results_issued_date: null,
  created_at: '2026-12-21T00:00:00Z', updated_at: '2026-12-21T01:00:00Z',
};
const contact = { id: 'client', name: 'Private synthetic client', contact_name: 'Private contact', email: 'private@example.test', phone: '0001' };
let queryClient: QueryClient;
function mount(value: Project = project) {
  const view = render(<QueryClientProvider client={queryClient}><ProjectClientVisibility project={value}/></QueryClientProvider>);
  return { ...view, changeProject: (next: Project) => view.rerender(<QueryClientProvider client={queryClient}><ProjectClientVisibility project={next}/></QueryClientProvider>) };
}
describe('project-specific analyst client-name disclosure', () => {
  beforeEach(() => {
    queryClient = new QueryClient({ defaultOptions: { queries: { retry: false }, mutations: { retry: false } } });
    Object.assign(state.auth, { isAdmin: false, isAnalyst: true, isLabSupervisor: false, isQaOfficer: false });
    Object.assign(state.scope, { enabled: true, userId: 'actor', orgId: 'lab', key: ['actor', 'lab', 'analyst'] });
    state.rpc.mockReset();
    state.requireIdentity.mockReset();
    state.requireIdentity.mockResolvedValue({ userId: 'actor', orgId: 'lab' });
  });
  afterEach(() => { cleanup(); queryClient.clear(); });
  it('refuses cached full-contact name for analyst-only and disabled scopes', () => {
    const view = mount({ ...project, client: contact });
    expect(screen.getByText('Restricted or unavailable')).toBeInTheDocument();
    expect(screen.queryByText(contact.name)).not.toBeInTheDocument();
    expect(state.rpc).not.toHaveBeenCalled();
    state.auth.isAdmin = true;
    state.auth.isAnalyst = false;
    view.changeProject({ ...project, client: contact });
    expect(screen.getByText(contact.name)).toBeInTheDocument();
    state.scope.enabled = false;
    view.changeProject({ ...project, client: contact });
    expect(screen.queryByText(contact.name)).not.toBeInTheDocument();
    expect(screen.getByText('Restricted or unavailable')).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: 'Authorize analyst name access' })).not.toBeInTheDocument();
  });
  it('reads only the scoped projection, and clears it when revoked on an open view', async () => {
    state.rpc.mockResolvedValue({ data: 'Authorized name only', error: null });
    mount({ ...project, client: contact, analyst_client_name_visible: true });
    expect(await screen.findByText('Authorized name only')).toBeInTheDocument();
    expect(screen.queryByText(contact.name)).not.toBeInTheDocument();
    expect(screen.queryByText(contact.contact_name)).not.toBeInTheDocument();
    expect(state.rpc).toHaveBeenCalledWith('get_operational_client_name_for_actor', {
      _expected_actor: 'actor', _expected_lab: 'lab', _project_id: 'project',
    });
    state.rpc.mockResolvedValue({ data: null, error: null });
    await act(async () => { await queryClient.invalidateQueries({ queryKey: ['operational-client-name'] }); });
    expect(await screen.findByText('Restricted or unavailable')).toBeInTheDocument();
    expect(screen.queryByText('Authorized name only')).not.toBeInTheDocument();
  });
  it('does not retrieve a name for a closed project or display an administrator control to an analyst', () => {
    mount({ ...project, status: 'completed', analyst_client_name_visible: true });
    expect(screen.getByText('Restricted or unavailable')).toBeInTheDocument();
    expect(state.rpc).not.toHaveBeenCalled();
    expect(screen.queryByRole('button', { name: /analyst name access/ })).not.toBeInTheDocument();
  });
  it('requires an operational reason and exact actor, lab, client and revision for grant', async () => {
    state.auth.isAdmin = true;
    state.auth.isAnalyst = false;
    state.rpc.mockResolvedValue({ data: true, error: null });
    mount({ ...project, client: contact });
    const grant = screen.getByRole('button', { name: 'Authorize analyst name access' });
    expect(grant).toBeDisabled();
    fireEvent.change(screen.getByLabelText('Operational reason'), { target: { value: '  Sample identification  ' } });
    expect(grant).not.toBeDisabled();
    fireEvent.click(grant);
    expect(await screen.findByText('Name-only disclosure authorized for assigned analysts.')).toBeInTheDocument();
    expect(state.rpc).toHaveBeenCalledWith('set_project_client_name_visibility_for_actor', {
      _expected_actor: 'actor', _expected_lab: 'lab', _project_id: 'project',
      _expected_client: 'client', _expected_updated_at: project.updated_at,
      _expected_visible: false, _visible: true, _reason: 'Sample identification',
    });
  });
  it('does not claim withdrawal on an unconfirmed response', async () => {
    state.auth.isAdmin = true;
    state.auth.isAnalyst = false;
    state.rpc.mockResolvedValue({ data: true, error: null });
    mount({ ...project, client: contact, analyst_client_name_visible: true });
    fireEvent.change(screen.getByLabelText('Operational reason'), { target: { value: 'No longer needed' } });
    fireEvent.click(screen.getByRole('button', { name: 'Withdraw analyst name access' }));
    await waitFor(() => expect(screen.getByRole('status')).toHaveTextContent('Disclosure change could not be confirmed'));
    expect(screen.queryByText('Name-only disclosure withdrawn.')).not.toBeInTheDocument();
  });
});
