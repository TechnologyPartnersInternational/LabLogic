import { fireEvent, render, screen, waitFor } from '@testing-library/react';
import { describe, expect, it, vi } from 'vitest';
import { TestPackageCard } from './TestPackages';

const mocks = vi.hoisted(() => ({ create:vi.fn(), error:vi.fn(), success:vi.fn() }));
vi.mock('@/hooks/useAuth', () => ({useAuth:()=>({isAdmin:true})}));
vi.mock('@/hooks/useDepartments', () => ({useDepartments:()=>({isSuccess:true,isFetching:false,data:[{id:'wet',name:'Wet Chemistry'}]})}));
vi.mock('@/hooks/useMatrixRegistry', () => ({useMatrixRegistry:()=>({ready:true,matrices:[{value:'surface_water',label:'Surface Water'}],label:(v:string)=>v})}));
vi.mock('@/hooks/useParameterConfigs', () => ({useParameterConfigs:()=>({isSuccess:true,isFetching:false,data:[{id:'test',matrix:'surface_water',canonical_unit:'mg/L',parameter:{department_id:'wet',name:'Calcium'},method:{code:'METHOD'}}]})}));
vi.mock('@/hooks/useTestPackages', () => ({useTestPackages:()=>({isSuccess:true,isFetching:false,data:[]}),useCreateTestPackage:()=>({mutateAsync:mocks.create,isPending:false}),useResolvedTestPackage:()=>({})}));
vi.mock('sonner', () => ({toast:{error:mocks.error,success:mocks.success}}));

describe('#44 test package error boundary', () => {
  it.each([
    [Object.assign(new Error('private backend <script>secret</script>'),{code:'23505'}),'already exists'],
    [new Error('private server record secret'),'Package could not be created.'],
  ])('provides actionable errors without leaking raw messages or losing the package selection', async (failure, expected) => {
    mocks.create.mockReset().mockRejectedValueOnce(failure);
    mocks.error.mockClear(); mocks.success.mockClear();
    render(<TestPackageCard />);
    fireEvent.change(screen.getByLabelText('Package name'),{target:{value:'My package'}});
    fireEvent.change(screen.getByLabelText('Package department'),{target:{value:'wet'}});
    fireEvent.change(screen.getByLabelText('Package matrix'),{target:{value:'surface_water'}});
    fireEvent.click(screen.getByRole('checkbox',{name:'Include Calcium / METHOD'}));
    fireEvent.click(screen.getByRole('button',{name:'Create test package'}));
    await waitFor(()=>expect(mocks.error).toHaveBeenCalledTimes(1));
    expect(mocks.error.mock.calls[0][0]).toContain(expected);
    expect(mocks.error.mock.calls[0][0]).not.toMatch(/private|secret|script/);
    expect(screen.getByLabelText('Package name')).toHaveValue('My package');
    expect(screen.getByRole('checkbox',{name:'Include Calcium / METHOD'})).toBeChecked();
    expect(mocks.success).not.toHaveBeenCalled();
  });
});
