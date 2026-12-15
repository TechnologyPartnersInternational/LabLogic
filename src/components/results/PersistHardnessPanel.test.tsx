import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { act, cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { PersistHardnessPanel, isHardnessTarget, isReservedCalculationTarget } from './PersistHardnessPanel';
import type { Result } from '@/hooks/useResults';

const { rpc, identity } = vi.hoisted(() => ({ rpc: vi.fn(), identity:{actor:'analyst',lab:'lab',loading:false} }));
vi.mock('@/hooks/useAuth',()=>({useAuth:()=>({user:{id:identity.actor},profile:{id:identity.actor,organization_id:identity.lab},roles:[{role:'wet_chemistry_analyst',department_id:'wet',lab_section:null}],loading:identity.loading})}));
vi.mock('@/integrations/supabase/client', () => ({ supabase: { rpc } }));
vi.mock('sonner', () => ({ toast: { success: vi.fn(), error: vi.fn() } }));

const draft: Result = {
  id: 'computed', sample_id: 's', parameter_config_id: 'cfg',
  entered_value: null, entered_unit: null, canonical_value: null, canonical_unit: null,
  is_below_mdl: false, is_calculated: false, status: 'draft', entered_by: 'analyst', entered_at: null,
  analyst_notes: null, rejection_reason: null, rejected_at: null, rejected_by: null,
  created_at: '2026-12-12T00:00:00Z', updated_at: '2026-12-12T00:00:01Z',
  parameter_config: { id: 'cfg', parameter_id: 'p', matrix: 'surface_water', mdl: 0, loq: 0,
    canonical_unit: 'mg/L as CaCO3', decimal_places: 1, method: { code: 'CALC_TH' },
    parameter: { id: 'p', name: 'Total Hardness', abbreviation: 'TH', lab_section: 'wet_chemistry', analyte_group: 'Physico-Chemical' } },
};
const measured: Result = { ...draft, id: 'measured', entered_value: '150', canonical_value: 150 };
const samples = [{ id: 's', sample_id: 'HARD-S1' }];
const renderPanel = (rows: Result[], disabled = false) => {
  const client = new QueryClient({ defaultOptions: { mutations: { retry: false }, queries: { retry: false } } });
  const element = (results: Result[], projectId='project') => <QueryClientProvider client={client}>
    <PersistHardnessPanel projectId={projectId} results={results} samples={samples} disabled={disabled} />
  </QueryClientProvider>;
  const view = render(element(rows));
  return { ...view, refresh: (results: Result[], projectId='project') => view.rerender(element(results,projectId)) };
};

describe('hardness calculation entry point (#33)', () => {
  beforeEach(() => { identity.actor='analyst';identity.lab='lab';identity.loading=false;rpc.mockReset(); rpc.mockResolvedValue({ data: 174.3, error: null }); });
  afterEach(cleanup);
  it('offers only the eligible draft and sends the exact version, not a caller-supplied concentration', async () => {
    renderPanel([draft, measured, { ...draft, id: 'approved', status: 'approved' }]);
    const select = screen.getByLabelText('Calculation target');
    expect(screen.getAllByRole('option')).toHaveLength(2);
    const submit = screen.getByRole('button', { name: 'Calculate and store draft' });
    expect(submit).toBeDisabled();
    fireEvent.change(select, { target: { value: draft.id } });
    fireEvent.click(submit);
    await waitFor(() => expect(rpc).toHaveBeenCalledTimes(1));
    expect(rpc).toHaveBeenCalledWith('persist_calculation_for_actor', {
      _expected_actor:'analyst',_expected_lab:'lab',
      _project_id: 'project', _result_id: draft.id, _expected_updated_at: draft.updated_at,
    });
  });
  it.each(['CALC_TDS_CHECK','CALC_TS_CHECK','CALC_ORG_N','CALC_TN'])('offers an authorized %s draft through the same server-only entry point', async (code) => {
    const row: Result = {...draft, parameter_config: {...draft.parameter_config!, method: {code}}};
    renderPanel([row]);
    fireEvent.change(screen.getByLabelText('Calculation target'), {target: {value: row.id}});
    fireEvent.click(screen.getByRole('button', {name:'Calculate and store draft'}));
    await waitFor(() => expect(rpc).toHaveBeenCalledWith('persist_calculation_for_actor', {
      _expected_actor:'analyst',_expected_lab:'lab',
      _project_id:'project',_result_id:row.id,_expected_updated_at:row.updated_at,
    }));
  });
  it.each(['CALC_LSI','CALC_TDS_EC','CALC_SAR','CALC_ION_BAL','CALC_BICARB','CALC_CARB','CALC_FREE_CO2',' calc_lsi '])('reserves preview-only method %s without offering persistence', (code) => {
    const row: Result = {...draft, parameter_config: {...draft.parameter_config!, method: {code}}};
    expect(isReservedCalculationTarget(row)).toBe(true);
    expect(isHardnessTarget(row)).toBe(false);
    renderPanel([row]);
    expect(screen.queryByLabelText('Calculation target')).toBeNull();
    expect(rpc).not.toHaveBeenCalled();
  });
  it('does not reserve a normal measured method', () => {
    const row: Result = {...draft, parameter_config: {...draft.parameter_config!, method: {code:'SM 2340 C'}}};
    expect(isReservedCalculationTarget(row)).toBe(false);
  });
  it('blocks a changed draft until it has been explicitly selected again', () => {
    const view = renderPanel([draft]);
    fireEvent.change(screen.getByLabelText('Calculation target'), { target: { value: draft.id } });
    view.refresh([{ ...draft, updated_at: '2026-12-12T00:00:02Z' }]);
    expect(screen.getByRole('alert')).toHaveTextContent('Selection changed');
    const submit = screen.getByRole('button', { name: 'Calculate and store draft' });
    expect(submit).toBeDisabled();
    fireEvent.click(submit);
    expect(rpc).not.toHaveBeenCalled();
  });
  it('requires a fresh selection on a project, account or laboratory change',()=>{
    const view=renderPanel([draft]);
    const choose=()=>fireEvent.change(screen.getByLabelText('Calculation target'),{target:{value:draft.id}});
    const blocked=()=>expect(screen.getByRole('button',{name:'Calculate and store draft'})).toBeDisabled();
    choose();view.refresh([draft],'other-project');blocked();
    choose();identity.actor='other-analyst';view.refresh([draft],'other-project');blocked();
    choose();identity.lab='other-lab';view.refresh([draft],'other-project');blocked();
    identity.loading=true;view.refresh([draft],'other-project');
    expect(screen.queryByLabelText('Calculation target')).not.toBeInTheDocument();
    expect(rpc).not.toHaveBeenCalled();
  });
  it('serializes repeated confirmation while a calculation is in flight',async()=>{
    let finish!: (value:{data:number;error:null})=>void;
    rpc.mockReturnValue(new Promise(resolve=>{finish=resolve;}));
    renderPanel([draft]);
    fireEvent.change(screen.getByLabelText('Calculation target'),{target:{value:draft.id}});
    const button=screen.getByRole('button',{name:'Calculate and store draft'});
    act(()=>{button.click();button.click();});
    await waitFor(()=>expect(rpc).toHaveBeenCalledTimes(1));
    await act(async()=>{finish({data:174.3,error:null});});
    await waitFor(()=>expect(button).toBeDisabled());
    expect(rpc).toHaveBeenCalledTimes(1);
  });
  it('refuses entry when the surrounding workflow is disabled', () => {
    renderPanel([draft], true);
    expect(screen.getByLabelText('Calculation target')).toBeDisabled();
    expect(screen.getByRole('button', { name: 'Calculate and store draft' })).toBeDisabled();
    expect(rpc).not.toHaveBeenCalled();
  });
});
