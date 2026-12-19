import { fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { MemoryRouter, Route, Routes } from 'react-router-dom';
import { describe, expect, it, vi } from 'vitest';
import { MainLayout } from './MainLayout';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';

vi.mock('@/hooks/useAuth', () => ({
  useAuth: () => ({ isAdmin: true, isQaOfficer: false, isLabSupervisor: false, roles: [] }),
}));
vi.mock('@/hooks/useOrganization', () => ({ useOrganization: () => ({ organization: null }) }));
vi.mock('@/hooks/useDepartments', () => ({ useDepartments: () => ({ data: [] }) }));
vi.mock('./AppHeader', () => ({ AppHeader: () => <header>Application header</header> }));
vi.mock('@/components/tour/WelcomeTour', () => ({ WelcomeTour: () => null }));

describe('Shared authenticated layout', () => {
  it('retains the same shell, sidebar and main spacing through workspace, quality and administration', () => {
    render(
      <MemoryRouter>
        <Routes>
          <Route element={<MainLayout />}>
            <Route path="/" element={<h1>Dashboard page</h1>} />
            <Route path="/projects" element={<h1>Projects page</h1>} />
            <Route path="/samples" element={<h1>Samples page</h1>} />
            <Route path="/review" element={<h1>Review page</h1>} />
            <Route path="/validations" element={<h1>Validation page</h1>} />
            <Route path="/audit" element={<h1>Audit page</h1>} />
            <Route path="/reports" element={<h1>Reports page</h1>} />
            <Route path="/config/departments" element={<h1>Departments page</h1>} />
            <Route path="/config/parameters" element={<h1>Parameter Library page</h1>} />
            <Route path="/admin/users" element={<h1>Staff page</h1>} />
          </Route>
        </Routes>
      </MemoryRouter>,
    );
    const sidebar = screen.getByRole('complementary');
    const main = screen.getByRole('main');
    const shell = sidebar.parentElement!;
    const shellClasses = shell.className;
    const sidebarClasses = sidebar.className;
    const mainClasses = main.className;

    expect(shell).toHaveClass('contour', 'bg-background');
    expect(shell).not.toHaveClass('workflow-control-shell');
    expect(sidebar).toHaveClass('bg-sidebar', 'w-64');
    expect(screen.getByRole('link', { name: 'Dashboard' })).toHaveClass('bg-sidebar-accent');
    for (const [link, heading] of [
      ['Projects', 'Projects page'], ['Samples', 'Samples page'], ['Review & Approval', 'Review page'],
      ['Validation Dashboard', 'Validation page'], ['Audit History', 'Audit page'], ['Reports', 'Reports page'],
      ['Configuration', 'Departments page'], ['User Management', 'Staff page'], ['Dashboard', 'Dashboard page'],
    ]) {
      fireEvent.click(screen.getByRole('link', { name: link }));
      expect(screen.getByRole('heading', { name: heading })).toBeInTheDocument();
      expect(screen.getByRole('complementary')).toBe(sidebar);
      expect(sidebar.parentElement).toBe(shell);
      expect(screen.getByRole('main')).toBe(main);
      expect(shell.className).toBe(shellClasses);
      expect(sidebar.className).toBe(sidebarClasses);
      expect(main.className).toBe(mainClasses);
      expect(screen.getByRole('link', { name: link })).toHaveClass('bg-sidebar-accent');
    }
  });

  it('opens full labelled navigation on a phone, closes after navigation, and restores desktop on resize', async () => {
    const originalWidth = window.innerWidth;
    try {
      Object.defineProperty(window, 'innerWidth', { configurable: true, writable: true, value: 390 });
      render(
        <MemoryRouter>
          <Routes>
            <Route element={<MainLayout />}>
              <Route path="/" element={<h1>Dashboard page</h1>} />
              <Route path="/samples" element={<h1>Samples page</h1>} />
            </Route>
          </Routes>
        </MemoryRouter>,
      );
      expect(screen.queryByRole('link', { name: 'Samples' })).not.toBeInTheDocument();
      fireEvent.click(screen.getByRole('button', { name: 'Open laboratory navigation' }));
      const drawer = await screen.findByRole('dialog', { name: 'Laboratory navigation' });
      expect(within(drawer).getByRole('link', { name: 'Samples' })).toBeVisible();
      fireEvent.click(within(drawer).getByRole('link', { name: 'Samples' }));
      await waitFor(() => expect(screen.queryByRole('dialog')).not.toBeInTheDocument());
      expect(screen.getByRole('heading', { name: 'Samples page' })).toBeVisible();
      window.innerWidth = 1280;
      fireEvent.resize(window);
      await waitFor(() => expect(screen.getByRole('link', { name: 'Samples' })).toHaveClass('bg-sidebar-accent'));
      expect(screen.queryByRole('button', { name: 'Open laboratory navigation' })).not.toBeInTheDocument();
    } finally {
      window.innerWidth = originalWidth;
      fireEvent.resize(window);
    }
  });

  it('keeps dashboard styling out of the shared shell and inherits the existing card and theme tokens', () => {
    const workflowStyles = readFileSync(resolve(process.cwd(), 'src/pages/workflow-control.css'), 'utf8');
    expect(workflowStyles).not.toMatch(/workflow-control-shell|#app-sidebar|--sidebar-[\w-]+\s*:|--background\s*:/);
    const workspaceStyles = readFileSync(resolve(process.cwd(), 'src/components/workspace/workspace.css'), 'utf8');
    expect(workspaceStyles).not.toMatch(/workflow-control-shell|#app-sidebar|--sidebar-[\w-]+\s*:|--background\s*:/);
    expect(workflowStyles).toMatch(/\.wfc-hero\s*\{[^}]*background:hsl\(var\(--card\)\)/);
  });
});
