import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import MatrixConfig from './MatrixConfig';
import ProfileSettings from './ProfileSettings';

const fixture = vi.hoisted(() => ({
  config: { seawater: ['Surface', 'Bottom'] },
  matrices: [{ value: 'seawater', label: 'Seawater' }],
  save: vi.fn(),
  removeAvatar: vi.fn(),
}));
vi.mock('@/hooks/useMatrixDepths', () => ({
  useMatrixDepths: () => ({
    data: fixture.config, isLoading: false, isError: false,
    updateConfig: { mutateAsync: fixture.save, isPending: false },
  }),
}));
vi.mock('@/hooks/useMatrixRegistry', () => ({
  useMatrixRegistry: () => ({
    matrices: fixture.matrices, defaultMatrix: 'seawater', ready: true,
    error: null, label: (code: string) => code === 'seawater' ? 'Seawater' : code,
  }),
}));
vi.mock('@/components/config/MatrixTestCoverage', () => ({ MatrixTestCoverage: () => null }));
vi.mock('@/hooks/useAuth', () => ({
  useAuth: () => ({ isAdmin: true, user: { id: 'synthetic-user', email: 'user@synthetic.test' } }),
}));
vi.mock('@/hooks/useDepartments', () => ({ useDepartments: () => ({ data: [] }) }));
vi.mock('@/hooks/useProfile', () => ({
  useProfile: () => ({
    profile: { id: 'synthetic-user', full_name: 'Synthetic user', avatar_url: '/avatars/synthetic-user/photo.png' },
    roles: [], isLoading: false, uploading: false, isUpdating: false,
    removeAvatar: fixture.removeAvatar, updateProfile: vi.fn(), uploadAvatar: vi.fn(), updatePassword: vi.fn(),
  }),
}));

describe('UX-03 destructive settings confirmations', () => {
  beforeEach(() => { fixture.save.mockReset(); fixture.removeAvatar.mockReset(); });
  afterEach(() => { cleanup(); vi.restoreAllMocks(); });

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
    expect(fixture.save).toHaveBeenCalledWith({ seawater: ['Bottom'] });
  });

  it('does not demand destructive confirmation for an unchanged depth configuration', () => {
    const confirm = vi.spyOn(window, 'confirm').mockReturnValue(false);
    render(<MatrixConfig />);
    fireEvent.click(screen.getByRole('button', { name: 'Save Changes' }));
    expect(confirm).not.toHaveBeenCalled();
    expect(fixture.save).toHaveBeenCalledWith(fixture.config);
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
});
