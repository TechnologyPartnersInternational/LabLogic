import { afterEach, describe, expect, it, vi } from 'vitest';
import { cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import { MatrixTestCoverage } from './MatrixTestCoverage';

const state = vi.hoisted(() => ({
  configs: [] as unknown[], departments: [] as unknown[],
  error: false, loading: false, retryConfigs: vi.fn(), retryDepartments: vi.fn(),
}));
vi.mock('@/hooks/useParameterConfigs', () => ({useParameterConfigs: () => ({
  data: state.configs, isSuccess: !state.error && !state.loading, isError: state.error, refetch: state.retryConfigs,
})}));
vi.mock('@/hooks/useDepartments', () => ({useAllDepartments: () => ({
  data: state.departments, isSuccess: true, isError: false, refetch: state.retryDepartments,
})}));
const mount = (matrix = 'seawater', label = 'Seawater') =>
  render(<MemoryRouter><MatrixTestCoverage matrix={matrix} label={label}/></MemoryRouter>);
const row = (id: string, matrix: string, parameter_id: string, name: string, department_id: string | null) => ({
  id, matrix, parameter_id, parameter: {name, department_id},
  method: {code: 'SYN', name: 'Synthetic method'}, canonical_unit: 'mg/L',
});
afterEach(() => {
  cleanup();
  state.configs = []; state.departments = []; state.error = false; state.loading = false;
  state.retryConfigs.mockReset(); state.retryDepartments.mockReset();
});

describe('matrix registry analytical coverage (#18 CFG-18)', () => {
  it('uses actual matrix-specific configurations and explicit department identity', () => {
    state.departments = [{id: 'd1', name: 'Custom Instrumentation', is_active: true}];
    state.configs = [
      row('c1', 'seawater', 'p1', 'Lead', 'd1'),
      row('c2', 'groundwater', 'p2', 'Nitrate', 'd1'),
    ];
    mount();
    const table = screen.getByRole('table', {name: 'Seawater — configured tests'});
    expect(within(table).getByText('Lead')).toBeInTheDocument();
    expect(within(table).getByText('Custom Instrumentation')).toBeInTheDocument();
    expect(within(table).getByText('SYN — Synthetic method')).toBeInTheDocument();
    expect(within(table).getByText('mg/L')).toBeInTheDocument();
    expect(within(table).getByText('Linked')).toBeInTheDocument();
    expect(screen.queryByText('Nitrate')).not.toBeInTheDocument();
    expect(screen.getByRole('link', {name: 'Manage Seawater parameters'})).toHaveAttribute('href', '/config/parameters?matrix=seawater');
  });
  it('identifies duplicate, inactive, missing and reference-only links without labelling them as approved', () => {
    state.departments = [{id: 'd1', name: 'Inactive department', is_active: false}];
    state.configs = [
      row('c1', 'seawater', 'p1', 'Lead', 'd1'),
      {...row('c2', 'seawater', 'p1', 'Lead', 'd1'), method: {code: 'REF', name: 'Reference', description: 'Setup reference only. Confirm SOP.'}},
      row('c3', 'seawater', 'p2', 'Nitrate', null),
    ];
    mount();
    expect(screen.getByText('2 configured parameters · 3 configuration records. Review conflicting or missing links before assigning tests.')).toBeInTheDocument();
    expect(screen.getByText('Conflicting configurations; Inactive department')).toBeInTheDocument();
    expect(screen.getByText('Conflicting configurations; Inactive department; Reference method only')).toBeInTheDocument();
    expect(screen.getByText('Not explicitly assigned')).toBeInTheDocument();
    expect(screen.getByText('Missing explicit link')).toBeInTheDocument();
    expect(screen.queryByText('Linked')).not.toBeInTheDocument();
  });
  it('distinguishes confirmed empty coverage from pending or unavailable data', () => {
    state.loading = true;
    const view = mount('dust', 'Dust');
    expect(screen.getByRole('status')).toHaveTextContent('Loading test and department coverage');
    state.loading = false; state.error = true;
    view.rerender(<MemoryRouter><MatrixTestCoverage matrix="dust" label="Dust"/></MemoryRouter>);
    expect(screen.getByRole('alert')).toHaveTextContent('Do not assume that this matrix has no tests');
    fireEvent.click(screen.getByRole('button', {name: 'Retry coverage'}));
    expect(state.retryConfigs).toHaveBeenCalledTimes(1);
    expect(state.retryDepartments).toHaveBeenCalledTimes(1);
    state.error = false;
    view.rerender(<MemoryRouter><MatrixTestCoverage matrix="dust" label="Dust"/></MemoryRouter>);
    expect(screen.getByRole('status')).toHaveTextContent('No tests have been configured for this matrix');
  });
});
