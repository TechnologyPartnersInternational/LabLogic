import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import AuditHistoryPage from './AuditHistory';
import type { AuditRow } from '@/lib/auditHistory';

const state=vi.hoisted(()=>({
  rpc:vi.fn(),
  auth:{user:{id:'actor'},profile:{id:'actor',organization_id:'lab'},roles:[{role:'qa_officer',department_id:null,lab_section:null}],loading:false,isAdmin:false,isQaOfficer:true},
}));
vi.mock('@/hooks/useAuth',()=>({useAuth:()=>state.auth}));
vi.mock('@/integrations/supabase/client',()=>({supabase:{rpc:state.rpc}}));
const make=(n:number,org='lab'):AuditRow=>({
  id:'event-'+n,organization_id:org,created_at:'2026-12-13T00:00:00.000001+00:00',
  entity_type:'results',entity_id:'a7100000-0000-4000-8000-000000000099',action:'update',
  user_id:'synthetic-analyst',actor_source:'authenticated',actor_name:'Current Analyst',reason:'Corrected entry',
  previous_text:'{"value": 149.3}',new_text:'{"value": 174.3, "note": "<script>synthetic</script>"}',
});
const renderPage=()=>{
  const client=new QueryClient({defaultOptions:{queries:{retry:false}}});
  return render(<QueryClientProvider client={client}><AuditHistoryPage/></QueryClientProvider>);
};
describe('read-only QA audit history',()=>{
  beforeEach(()=>{
    state.rpc.mockReset();
    state.auth={user:{id:'actor'},profile:{id:'actor',organization_id:'lab'},roles:[{role:'qa_officer',department_id:null,lab_section:null}],loading:false,isAdmin:false,isQaOfficer:true};
  });
  afterEach(()=>cleanup());
  it('binds reads to the current actor and laboratory, shows literal snapshots and advances without showing the look-ahead row',async()=>{
    const page=Array.from({length:51},(_,i)=>make(i));
    state.rpc.mockResolvedValueOnce({data:page,error:null}).mockResolvedValueOnce({data:[make(50)],error:null});
    const {container}=renderPage();
    await screen.findByText('Page 1 · 50 events');
    expect(state.rpc).toHaveBeenCalledWith('read_audit_page',{_expected_actor:'actor',_expected_lab:'lab',_entity_type:null,_entity_id:null,_before_created_at:null,_before_id:null});
    expect(container.querySelectorAll('details')).toHaveLength(50);
    expect(container.querySelector('script')).toBeNull();
    expect(container.querySelector('pre')?.textContent).toContain('149.3');
    fireEvent.click(screen.getByRole('button',{name:'Next page'}));
    await screen.findByText('Page 2 · 1 events');
    expect(state.rpc).toHaveBeenLastCalledWith('read_audit_page',{_expected_actor:'actor',_expected_lab:'lab',_entity_type:null,_entity_id:null,_before_created_at:page[49].created_at,_before_id:page[49].id});
    expect(container.querySelectorAll('details')).toHaveLength(1);
    expect(screen.getByRole('button',{name:'Next page'})).toBeDisabled();
  });
  it('denies non-QA users without requesting history',()=>{
    state.auth.isQaOfficer=false;
    renderPage();
    expect(screen.getByRole('alert')).toHaveTextContent('administrator or QA access');
    expect(state.rpc).not.toHaveBeenCalled();
  });
  it('rejects a mismatched tenant and hides any data',async()=>{
    state.rpc.mockResolvedValue({data:[make(1,'foreign')],error:null});
    const {container}=renderPage();
    await screen.findByRole('alert');
    expect(container.querySelectorAll('details')).toHaveLength(0);
  });
  it('validates record filters and restarts pagination',async()=>{
    state.rpc.mockResolvedValue({data:[],error:null});
    renderPage();
    await screen.findByText('No retained audit events match these filters.');
    const id=screen.getByLabelText('Entity ID (optional)');
    fireEvent.change(id,{target:{value:'invalid'}});
    expect(screen.getByRole('button',{name:'Apply filters'})).toBeDisabled();
    const entity='a7100000-0000-4000-8000-000000000099';
    fireEvent.change(id,{target:{value:entity}});
    fireEvent.change(screen.getByLabelText('Entity type'),{target:{value:'results'}});
    fireEvent.click(screen.getByRole('button',{name:'Apply filters'}));
    await waitFor(()=>expect(state.rpc).toHaveBeenLastCalledWith('read_audit_page',{_expected_actor:'actor',_expected_lab:'lab',_entity_type:'results',_entity_id:entity,_before_created_at:null,_before_id:null}));
  });
});
