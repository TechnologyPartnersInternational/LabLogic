import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import MatrixConfig from './MatrixConfig';
import { toast } from 'sonner';
import ProfileSettings from './ProfileSettings';
import { ComplianceDocumentsCard } from '@/components/admin/ComplianceDocumentsCard';
import { LabCertificateLogo } from '@/components/admin/LabCertificateLogo';

const fixture = vi.hoisted(() => ({
  config: { seawater: ['Surface', 'Bottom'] },
  revision: 'synthetic-matrix-revision',
  matrices: [{ value: 'seawater', label: 'Seawater' }],
  save: vi.fn(),
  create: vi.fn(),
  removeAvatar: vi.fn(),
  removeDocument: vi.fn(),
  logoSave: vi.fn(),
  doc: { id: 'synthetic-doc', name: 'Synthetic calibration record', document_type: 'calibration_certificate', expiry_date: '2030-01-01', status: 'active' },
}));
vi.mock('@/hooks/useMatrixDepths', () => ({
  useMatrixDepths: () => ({
    data: fixture.config, revision: fixture.revision, isLoading: false, isError: false, isFetching: false,
    updateConfig: { mutateAsync: fixture.save, isPending: false },
  }),
}));
vi.mock('@/hooks/useMatrixRegistry', () => ({
  useMatrixRegistry: () => ({
    matrices: fixture.matrices, defaultMatrix: 'seawater', ready: true,
    error: null, create: fixture.create, label: (code: string) => code === 'seawater' ? 'Seawater' : code,
  }),
}));
vi.mock('sonner', () => ({toast:{error:vi.fn(),success:vi.fn()}}));
vi.mock('@/components/config/MatrixTestCoverage', () => ({ MatrixTestCoverage: () => null }));
vi.mock('@/hooks/useAuth', () => ({
  useAuth: () => ({ isAdmin: true, user: { id: 'synthetic-user', email: 'user@synthetic.test' } }),
}));
vi.mock('@/hooks/useDepartments', () => ({ useDepartments: () => ({ data: [] }) }));
vi.mock('@/hooks/useComplianceDocuments', () => ({
  useComplianceDocuments: () => ({ data: [fixture.doc], isLoading: false, isError: false }),
  useAddComplianceDocument: () => ({ mutate: vi.fn(), isPending: false }),
  useDeleteComplianceDocument: () => ({ mutate: fixture.removeDocument, isPending: false }),
  getDocumentTypeLabel: () => 'Calibration certificate',
  openComplianceFile: vi.fn(),
}));
vi.mock('@/lib/certificateLogoBrowser', () => ({ importCertificateLogo: vi.fn(), paintCertificateLogo: vi.fn() }));
vi.mock('@/hooks/useProfile', () => ({
  useProfile: () => ({
    profile: { id: 'synthetic-user', full_name: 'Synthetic user', avatar_url: '/avatars/synthetic-user/photo.png' },
    roles: [], isLoading: false, uploading: false, isUpdating: false,
    removeAvatar: fixture.removeAvatar, updateProfile: vi.fn(), uploadAvatar: vi.fn(), updatePassword: vi.fn(),
  }),
}));

describe('UX-03 destructive settings confirmations', () => {
  beforeEach(() => { vi.clearAllMocks(); fixture.create.mockReset(); fixture.save.mockReset(); fixture.removeAvatar.mockReset(); fixture.removeDocument.mockReset(); fixture.logoSave.mockReset().mockResolvedValue(undefined); });
  afterEach(() => { cleanup(); vi.restoreAllMocks(); });

  it('retains matrix input and shows safe guidance after an unknown provider error (#44)', async () => {
    fixture.create.mockRejectedValueOnce(new Error('synthetic private matrix transport detail'));
    render(<MatrixConfig />);
    fireEvent.click(screen.getByRole('button', {name:'Add Matrix'}));
    fireEvent.change(screen.getByLabelText('Matrix name'), {target:{value:'Synthetic hydraulic fluid'}});
    fireEvent.click(screen.getByRole('button', {name:'Create matrix'}));
    await waitFor(()=>expect(toast.error).toHaveBeenCalledWith('Matrix creation could not be confirmed. Refresh the registry and check the unique code before retrying.'));
    expect(toast.error).toHaveBeenCalledTimes(1);
    expect(toast.success).not.toHaveBeenCalled();
    expect(screen.getByRole('dialog')).toBeInTheDocument();
    expect(screen.getByLabelText('Matrix name')).toHaveValue('Synthetic hydraulic fluid');
    expect(fixture.create).toHaveBeenCalledWith('synthetic_hydraulic_fluid','Synthetic hydraulic fluid');
  });
  it('requires confirmation before persisting removal of a previously saved depth', () => {
    const confirm = vi.spyOn(window, 'confirm').mockReturnValue(false);
    render(<MatrixConfig />);
    fireEvent.click(screen.getByRole('button', { name: 'Remove depth Surface' }));
    expect(fixture.save).not.toHaveBeenCalled();
    expect(screen.queryByRole('button', { name: 'Remove depth Surface' })).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole('button', { name: 'Save Changes' }));
    expect(confirm).toHaveBeenCalledWith(expect.stringContaining('1 saved depth option'));
    expect(fixture.save).not.toHaveBeenCalled();
    confirm.mockReturnValue(true);
    fireEvent.click(screen.getByRole('button', { name: 'Save Changes' }));
    expect(fixture.save).toHaveBeenCalledTimes(1);
    expect(fixture.save).toHaveBeenCalledWith({ config: { seawater: ['Bottom'] }, expectedRevision: fixture.revision });
  });

  it('does not demand destructive confirmation for an unchanged depth configuration', () => {
    const confirm = vi.spyOn(window, 'confirm').mockReturnValue(false);
    render(<MatrixConfig />);
    fireEvent.click(screen.getByRole('button', { name: 'Save Changes' }));
    expect(confirm).not.toHaveBeenCalled();
    expect(fixture.save).toHaveBeenCalledWith({ config: fixture.config, expectedRevision: fixture.revision });
  });

  it('does not remove a profile photo until the user confirms', () => {
    const confirm = vi.spyOn(window, 'confirm').mockReturnValue(false);
    render(<ProfileSettings />);
    fireEvent.click(screen.getByRole('button', { name: 'Remove' }));
    expect(confirm).toHaveBeenCalledWith('Remove your profile photo?');
    expect(fixture.removeAvatar).not.toHaveBeenCalled();
    confirm.mockReturnValue(true);
    fireEvent.click(screen.getByRole('button', { name: 'Remove' }));
    expect(fixture.removeAvatar).toHaveBeenCalledTimes(1);
  });

  it('requires explicit consent before removing a compliance tracking record', () => {
    const confirm = vi.spyOn(window, 'confirm').mockReturnValue(false);
    render(<ComplianceDocumentsCard />);
    const remove = screen.getByRole('button', { name: 'Remove tracking record for Synthetic calibration record' });
    fireEvent.click(remove);
    expect(confirm).toHaveBeenCalledWith(expect.stringContaining('uploaded file will be retained'));
    expect(fixture.removeDocument).not.toHaveBeenCalled();
    confirm.mockReturnValue(true);
    fireEvent.click(remove);
    expect(fixture.removeDocument).toHaveBeenCalledTimes(1);
    expect(fixture.removeDocument).toHaveBeenCalledWith(fixture.doc);
  });

  it('makes removal of the saved certificate logo an explicit, cancellable second step', async () => {
    render(<LabCertificateLogo value="synthetic-raster" disabled={false} save={fixture.logoSave} />);
    fireEvent.click(screen.getByRole('button', { name: 'Remove certificate logo' }));
    expect(screen.getByRole('status')).toHaveTextContent('Save certificate logo to confirm removal');
    expect(fixture.logoSave).not.toHaveBeenCalled();
    fireEvent.click(screen.getByRole('button', { name: 'Cancel logo change' }));
    expect(screen.getByRole('img', { name: 'Certificate logo preview' })).toBeInTheDocument();
    expect(fixture.logoSave).not.toHaveBeenCalled();
    fireEvent.click(screen.getByRole('button', { name: 'Remove certificate logo' }));
    fireEvent.click(screen.getByRole('button', { name: 'Save certificate logo' }));
    await waitFor(() => expect(fixture.logoSave).toHaveBeenCalledTimes(1));
    expect(fixture.logoSave).toHaveBeenCalledWith('');
  });
});
