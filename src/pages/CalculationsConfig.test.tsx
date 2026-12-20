import { render, screen, within, fireEvent } from '@testing-library/react';
import { describe, expect, it, vi } from 'vitest';
import { TooltipProvider } from '@/components/ui/tooltip';
import { CALCULATION_RULES } from '@/lib/labCalculations';
import CalculationsConfig from './CalculationsConfig';

const mocks = vi.hoisted(() => ({ rules: vi.fn(), mutateAsync: vi.fn() }));

vi.mock('@/hooks/useAuth', () => ({
  useAuth: () => ({
    user: { id: 'admin' },
    profile: { id: 'admin', organization_id: 'lab' },
    roles: [{ role: 'admin', department_id: null, lab_section: null }],
    loading: false,
  }),
}));
vi.mock('@/hooks/useCalculationRuleConfigs', () => ({
  useCalculationRuleConfigs: mocks.rules,
  useUpdateCalculationRuleConfig: () => ({ mutateAsync: mocks.mutateAsync, isPending: false }),
}));

describe('#57 calculation settings required and optional inputs', () => {
  it('renders the registry’s optional inputs distinctly and labels hydroxide as an estimate', () => {
    mocks.rules.mockReturnValue({
      isLoading: false,
      error: null,
      data: CALCULATION_RULES.filter(rule => ['CALC_TH', 'CALC_LSI', 'CALC_ION_BAL', 'CALC_OH'].includes(rule.id)).map(rule => ({
        id: rule.id,
        organization_id: 'lab',
        rule_id: rule.id,
        rule_name: rule.name,
        category: rule.category,
        enabled: true,
        overrides: {},
        created_at: '2026-12-16',
        updated_at: '2026-12-16',
      })),
    });
    render(<TooltipProvider><CalculationsConfig /></TooltipProvider>);

    expect(screen.getByText('Required: pH, Temperature, TDS, Alkalinity')).toBeInTheDocument();
    expect(screen.getByText('Optional: Ca Hardness, Ca')).toBeInTheDocument();
    expect(screen.getByText('Required: Ca, Mg, Na, K, Cl, SO4, HCO3')).toBeInTheDocument();
    expect(screen.getByText('Optional: CO3, NO3-N')).toBeInTheDocument();
    const hardnessHeader = screen.getByRole('heading', { name: 'Total Hardness' }).closest('.shadow-none');
    expect(hardnessHeader).not.toBeNull();
    expect(within(hardnessHeader as HTMLElement).getByText('Required: Ca, Mg')).toBeInTheDocument();
    expect(within(hardnessHeader as HTMLElement).queryByText(/^Optional:/)).not.toBeInTheDocument();
    const ohCard = screen.getByRole('heading', { name: 'Hydroxide Alkalinity' }).closest('.shadow-none');
    expect(ohCard).not.toBeNull();
    expect(within(ohCard as HTMLElement).getByText('Required: pH, Alkalinity')).toBeInTheDocument();
    expect(within(ohCard as HTMLElement).getByText('Context required: verified freshwater and temperature at 25 °C. Estimate only.')).toBeInTheDocument();
    expect(mocks.mutateAsync).not.toHaveBeenCalled();
  });
});


describe('#44 calculation settings error boundary', () => {
  it('does not expose unknown backend messages and offers a retry', () => {
    const refetch = vi.fn();
    mocks.rules.mockReturnValue({ isLoading:false, data:undefined, error:new Error('private server record <script>secret</script>'), refetch });
    render(<TooltipProvider><CalculationsConfig /></TooltipProvider>);
    expect(screen.getByRole('alert')).toHaveTextContent('Calculation settings could not be loaded.');
    expect(screen.getByRole('alert')).not.toHaveTextContent(/private server|secret|script/);
    fireEvent.click(screen.getByRole('button', {name:'Retry loading calculation settings'}));
    expect(refetch).toHaveBeenCalledOnce();
  });
});
