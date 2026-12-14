import { afterEach, describe, expect, it, vi } from 'vitest';
import { act, cleanup, renderHook, waitFor } from '@testing-library/react';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { MemoryRouter } from 'react-router-dom';
import type { ReactNode } from 'react';
import { useGlobalSearch } from './useGlobalSearch';

const state = vi.hoisted(() => ({
  auth: { user: { id: 'a' }, profile: { id: 'a', organization_id: 'lab-a' }, roles: [{ role: 'admin', department_id: null, lab_section: null }] as {role:string;department_id:string|null;lab_section:string|null}[], loading:false, isAdmin:true, isLabSupervisor:false, isQaOfficer:false },
  from: vi.fn(),
}));
vi.mock('@/hooks/useAuth', () => ({ useAuth: () => state.auth }));
vi.mock('@/integrations/supabase/client', () => ({ supabase: { from: state.from } }));

function setup(fail = false) {
  state.auth = { ...state.auth, user:{id:'a'}, profile:{id:'a',organization_id:'lab-a'}, roles:[{role:'admin',department_id:null,lab_section:null}], isAdmin:true };
  const reads: {table:string;org:string}[] = [];
  state.from.mockImplementation((table:string) => {
    let org = '';
    const q = { select:()=>q, eq:(key:string,value:string)=>{expect(key).toBe('organization_id');org=value;return q;}, or:()=>q, order:()=>q, limit:()=>q,
      abortSignal:async()=>{ reads.push({table,org}); return {data: table==='projects'?[{id:org,code:org,title:'Synthetic'}]:[],error:fail && table==='samples'?new Error('offline'):null}; } };
    return q;
  });
  const client = new QueryClient({defaultOptions:{queries:{retry:false}}});
  const wrapper = ({children}:{children:ReactNode}) => <QueryClientProvider client={client}><MemoryRouter>{children}</MemoryRouter></QueryClientProvider>;
  return { view:renderHook(()=>useGlobalSearch(),{wrapper}), reads };
}
afterEach(()=>{cleanup();state.from.mockReset();});
describe('global search tenant and route access',()=>{
  it('clears search and results synchronously on identity or role change and limits queries to current lab',async()=>{
    const {view,reads}=setup();
    act(()=>view.result.current.setQuery('test'));
    await waitFor(()=>expect(view.result.current.results[0]?.title).toBe('lab-a'));
    expect(reads).toHaveLength(5);
    state.auth={...state.auth,user:{id:'b'}};
    view.rerender();
    expect(view.result.current.results).toEqual([]);
    expect(view.result.current.query).toBe('');
    state.auth={...state.auth,profile:{id:'b',organization_id:'lab-b'},roles:[],isAdmin:false};
    view.rerender();
    act(()=>view.result.current.setQuery('test'));
    await waitFor(()=>expect(view.result.current.results[0]?.title).toBe('lab-b'));
    expect(reads.slice(5)).toEqual([{table:'projects',org:'lab-b'},{table:'samples',org:'lab-b'},{table:'clients',org:'lab-b'}]);
    state.auth={...state.auth,roles:[{role:'qa_officer',department_id:null,lab_section:null}]};
    view.rerender();
    expect(view.result.current.results).toEqual([]);
  });
  it('does not present a failed partial search as complete',async()=>{
    const {view}=setup(true);
    act(()=>view.result.current.setQuery('test'));
    await waitFor(()=>expect(view.result.current.isError).toBe(true));
    expect(view.result.current.results).toEqual([]);
  });
});
