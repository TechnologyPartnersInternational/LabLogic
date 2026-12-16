import { act, cleanup, render } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { ReportLiveRefresh, SampleStatusSyncManager } from './SampleStatusSyncManager';
import { analyticalReadScope } from '@/lib/analyticalReadScope';
type Handler=(p:{new:unknown})=>void;
type Filter={event:string;schema:string;table:string;filter:string};
type Subscription={events:{filter:Filter;callback:Handler}[];status?:(s:string)=>void;on:(t:string,f:Filter,c:Handler)=>Subscription;subscribe:(c:(s:string)=>void)=>Subscription};
const mock=vi.hoisted(()=>({
  auth:{user:{id:'actor'},profile:{id:'actor',organization_id:'lab-a'},roles:[{role:'qa_officer',department_id:null as string|null,lab_section:null as string|null}],loading:false},
  channel:vi.fn(),remove:vi.fn(),client:{invalidateQueries:vi.fn()},
}));
vi.mock('@/hooks/useAuth',()=>({useAuth:()=>mock.auth}));
vi.mock('@/integrations/supabase/client',()=>({supabase:{channel:mock.channel,removeChannel:mock.remove}}));
vi.mock('@tanstack/react-query',()=>({useQueryClient:()=>mock.client}));
describe('Reports read-only subscription (#8/#36)',()=>{
  let subscriptions:Subscription[];
  beforeEach(()=>{
    vi.useFakeTimers();subscriptions=[];
    mock.auth={user:{id:'actor'},profile:{id:'actor',organization_id:'lab-a'},roles:[{role:'qa_officer',department_id:null,lab_section:null}],loading:false};
    mock.channel.mockReset().mockImplementation(()=>{
      const ch:Subscription={events:[],on(_t,filter,callback){this.events.push({filter,callback});return this;},subscribe(callback){this.status=callback;return this;}};
      subscriptions.push(ch);return ch;
    });
    mock.remove.mockReset().mockResolvedValue('ok');
    mock.client.invalidateQueries.mockReset().mockResolvedValue(undefined);
  });
  afterEach(()=>{cleanup();vi.useRealTimers();});
  const tick=()=>act(()=>{vi.advanceTimersByTime(150);});
  it('filters events and coalesces current-scope reads without writes',()=>{
    render(<ReportLiveRefresh/>);
    const ch=subscriptions[0];
    expect(ch.events).toHaveLength(6);
    expect(ch.events.every(e=>e.filter.filter==='organization_id=eq.lab-a'&&['INSERT','UPDATE'].includes(e.filter.event))).toBe(true);
    expect(new Set(ch.events.map(e=>e.filter.table))).toEqual(new Set(['results','samples','projects']));
    for(const e of ch.events){e.callback({new:{organization_id:'lab-b'}});e.callback({new:{}});}
    tick();expect(mock.client.invalidateQueries).not.toHaveBeenCalled();
    ch.status?.('SUBSCRIBED');for(const e of ch.events)e.callback({new:{organization_id:'lab-a'}});
    tick();expect(mock.client.invalidateQueries).toHaveBeenCalledTimes(1);
    const predicate=mock.client.invalidateQueries.mock.calls[0][0].predicate as (q:{queryKey:readonly unknown[]})=>boolean;
    expect(predicate({queryKey:['releasable-projects','lab-a','actor','qa_officer:']})).toBe(true);
    expect(predicate({queryKey:['project-report','p','lab-a','actor','qa_officer:']})).toBe(true);
    expect(predicate({queryKey:['releasable-projects','lab-b','actor','qa_officer:']})).toBe(false);
    expect(predicate({queryKey:['releasable-projects','lab-a','other','qa_officer:']})).toBe(false);
    expect(predicate({queryKey:['releasable-projects','lab-a','actor','admin:']})).toBe(false);
  });
  it('cancels queued and late callbacks on scope changes',()=>{
    mock.auth.loading=true;const view=render(<ReportLiveRefresh/>);expect(subscriptions).toHaveLength(0);
    mock.auth.loading=false;view.rerender(<ReportLiveRefresh/>);
    const old=subscriptions[0];old.status?.('SUBSCRIBED');
    mock.auth={...mock.auth,user:{id:'other'},profile:{id:'other',organization_id:'lab-b'}};
    view.rerender(<ReportLiveRefresh/>);expect(mock.remove).toHaveBeenCalledWith(old);
    old.status?.('SUBSCRIBED');old.events[0].callback({new:{organization_id:'lab-a'}});
    tick();expect(mock.client.invalidateQueries).not.toHaveBeenCalled();
    expect(subscriptions[1].events.every(e=>e.filter.filter==='organization_id=eq.lab-b')).toBe(true);
    subscriptions[1].events[0].callback({new:{organization_id:'lab-b'}});
    tick();expect(mock.client.invalidateQueries).toHaveBeenCalledTimes(1);
    view.unmount();expect(mock.remove).toHaveBeenCalledWith(subscriptions[1]);
  });
  it('does not reuse a topic during asynchronous cleanup and remount',()=>{
    const first=render(<ReportLiveRefresh/>);
    first.unmount();
    const second=render(<ReportLiveRefresh/>);
    expect(mock.channel.mock.calls[0][0]).not.toBe(mock.channel.mock.calls[1][0]);
    second.unmount();
    expect(mock.remove).toHaveBeenCalledTimes(2);
  });

  it('refreshes only the current dashboard identity, including analyst-only accounts, without status writes',()=>{
    mock.auth.roles=[{role:'wet_chemistry_analyst',department_id:'wet',lab_section:null}];
    render(<SampleStatusSyncManager/>);
    const ch=subscriptions[0];
    expect(ch.events).toHaveLength(8);
    expect(new Set(ch.events.map(e=>e.filter.table))).toEqual(new Set(['results','samples','projects','validation_errors']));
    expect(ch.events.every(e=>e.filter.filter==='organization_id=eq.lab-a')).toBe(true);
    ch.events[0].callback({new:{organization_id:'lab-b'}});
    tick();expect(mock.client.invalidateQueries).not.toHaveBeenCalled();
    ch.events[0].callback({new:{organization_id:'lab-a'}});
    tick();expect(mock.client.invalidateQueries).toHaveBeenCalledTimes(1);
    const predicate=mock.client.invalidateQueries.mock.calls[0][0].predicate as (q:{queryKey:readonly unknown[]})=>boolean;
    const {key}=analyticalReadScope('actor',mock.auth.profile,mock.auth.roles,false);
    for(const prefix of ['dashboard-workflow-control','dashboard-exact-counts','dashboard-persisted-alert-count','projects','samples']){
      expect(predicate({queryKey:[prefix,...key]})).toBe(true);
      expect(predicate({queryKey:[prefix,'other',key[1],key[2]]})).toBe(false);
      expect(predicate({queryKey:[prefix,key[0],'lab-b',key[2]]})).toBe(false);
      expect(predicate({queryKey:[prefix,key[0],key[1],'other-role']})).toBe(false);
    }
    expect(predicate({queryKey:['lab-activity-results','2026-12-16',...key]})).toBe(true);
    expect(predicate({queryKey:['today-summary',...key,'2026-12-16']})).toBe(true);
    expect(predicate({queryKey:['results','sample','s',...key]})).toBe(true);
    expect(predicate({queryKey:['project-report','p','lab-a','actor','qa_officer:']})).toBe(false);
  });
  it('refreshes the shared release register for reporting roles only',()=>{
    render(<SampleStatusSyncManager/>);
    subscriptions[0].events[0].callback({new:{organization_id:'lab-a'}});
    tick();
    const predicate=mock.client.invalidateQueries.mock.calls[0][0].predicate as (q:{queryKey:readonly unknown[]})=>boolean;
    expect(predicate({queryKey:['releasable-projects','lab-a','actor','qa_officer:']})).toBe(true);
    expect(predicate({queryKey:['releasable-projects','lab-b','actor','qa_officer:']})).toBe(false);
    expect(predicate({queryKey:['releasable-projects','lab-a','other','qa_officer:']})).toBe(false);
    expect(predicate({queryKey:['releasable-projects','lab-a','actor','admin:']})).toBe(false);
  });
  it('refreshes the visible dashboard after a missed event and cancels its fallback on unmount',()=>{
    const visibility=vi.spyOn(document,'visibilityState','get').mockReturnValue('visible');
    try {
      const view=render(<SampleStatusSyncManager/>);
      act(()=>{vi.advanceTimersByTime(60_150);});
      expect(mock.client.invalidateQueries).toHaveBeenCalledTimes(1);
      visibility.mockReturnValue('hidden');
      act(()=>{vi.advanceTimersByTime(60_150);});
      expect(mock.client.invalidateQueries).toHaveBeenCalledTimes(1);
      visibility.mockReturnValue('visible');
      view.unmount();
      act(()=>{vi.advanceTimersByTime(60_150);});
      expect(mock.client.invalidateQueries).toHaveBeenCalledTimes(1);
    } finally { visibility.mockRestore(); }
  });
});
