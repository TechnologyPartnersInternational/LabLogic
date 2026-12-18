import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { act, cleanup, renderHook, waitFor } from '@testing-library/react';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import type { ReactNode } from 'react';
import { useNotifications } from './useNotifications';

const mock = vi.hoisted(() => ({
  from: vi.fn(), rpc: vi.fn(), error: vi.fn(), success: vi.fn(),
  auth: {user:{id:'actor'},profile:{id:'actor',organization_id:'lab'},loading:false},
}));
vi.mock('./useAuth', () => ({useAuth: () => mock.auth}));
vi.mock('@/integrations/supabase/client', () => ({supabase:{from:mock.from,rpc:mock.rpc}}));
vi.mock('sonner', () => ({toast:{error:mock.error,success:mock.success}}));

type ReadResponse = {data: unknown; count: number | null; error: unknown};
function query(response: ReadResponse) {
  const builder = {
    select: vi.fn(), eq: vi.fn(), order: vi.fn(), limit: vi.fn(), update: vi.fn(),
    then: (resolve: (value: ReadResponse) => unknown) => Promise.resolve(response).then(resolve),
  };
  for (const method of ['select','eq','order','limit','update'] as const) builder[method].mockReturnValue(builder);
  return builder;
}
describe('notification query scope and bulk actions', () => {
  let client: QueryClient;
  beforeEach(() => {
    mock.from.mockReset(); mock.rpc.mockReset(); mock.error.mockReset(); mock.success.mockReset();
    mock.auth = {user:{id:'actor'},profile:{id:'actor',organization_id:'lab'},loading:false};
    client = new QueryClient({defaultOptions:{queries:{retry:false},mutations:{retry:false}}});
  });
  afterEach(() => { cleanup(); client.clear(); });
  function setup(action: 'read' | 'dismiss' | 'none' = 'none', failed = false, exactUnread = 1150, mutationData: unknown = null, bulk = false, rpcError: unknown = null) {
    const recent = query({data:Array.from({length:50},(_,id)=>({id:String(id),read:true})), count:1200, error:null});
    const unread = query({data:null,count:failed ? null : exactUnread,error:failed ? new Error('count unavailable') : null});
    const mutation = query({data:mutationData,count:null,error:null});
    const afterRecent = query({data:action === 'dismiss' ? [] : Array.from({length:50},(_,id)=>({id:String(id),read:true})),count:action === 'dismiss' ? 0 : 1200,error:null});
    const afterUnread = query({data:null,count:0,error:null});
    mock.from.mockReturnValueOnce(recent).mockReturnValueOnce(unread);
    if (bulk) mock.rpc.mockResolvedValueOnce({data:mutationData,error:rpcError});
    else mock.from.mockReturnValueOnce(mutation);
    mock.from.mockReturnValueOnce(afterRecent).mockReturnValueOnce(afterUnread);
    const wrapper = ({children}:{children:ReactNode}) => <QueryClientProvider client={client}>{children}</QueryClientProvider>;
    return {...renderHook(() => useNotifications(), {wrapper}), recent, unread, mutation};
  }
  it('uses exact tenant and recipient scoped counts, including older unread rows', async () => {
    const {result,recent,unread} = setup();
    await waitFor(() => expect(result.current.unreadCount).toBe(1150));
    expect(result.current.totalCount).toBe(1200);
    expect(result.current.notifications).toHaveLength(50);
    expect(recent.select).toHaveBeenCalledWith(expect.any(String),{count:'exact'});
    expect(recent.limit).toHaveBeenCalledWith(50);
    expect(unread.select).toHaveBeenCalledWith('id',{count:'exact',head:true});
    for (const builder of [recent,unread]) {
      expect(builder.eq).toHaveBeenCalledWith('organization_id','lab');
      expect(builder.eq).toHaveBeenCalledWith('user_id','actor');
      expect(builder.eq).toHaveBeenCalledWith('dismissed',false);
    }
    expect(unread.eq).toHaveBeenCalledWith('read',false);
  });
  it('marks all active unread rows with a confirmed server count, not only the newest 50', async () => {
    const {result} = setup('read', false, 1150, 1150, true);
    await waitFor(() => expect(result.current.unreadCount).toBe(1150));
    act(() => result.current.markAllAsRead());
    await waitFor(() => expect(mock.rpc).toHaveBeenCalledWith('update_notification_inbox_for_actor',{
      _expected_actor:'actor',_expected_lab:'lab',_action:'mark_read',
    }));
    await waitFor(() => expect(mock.success).toHaveBeenCalledWith('1150 notification(s) marked as read.'));
    expect(result.current.unreadCount).toBe(0);
    expect(result.current.totalCount).toBe(1200);
  });
  it('clears every active row using the same actor-bound scope', async () => {
    const {result} = setup('dismiss', false, 1150, 1200, true);
    await waitFor(() => expect(result.current.totalCount).toBe(1200));
    act(() => result.current.clearAll());
    await waitFor(() => expect(mock.rpc).toHaveBeenCalledWith('update_notification_inbox_for_actor',{
      _expected_actor:'actor',_expected_lab:'lab',_action:'dismiss',
    }));
    await waitFor(() => expect(mock.success).toHaveBeenCalledWith('1200 notification(s) cleared.'));
    expect(result.current.totalCount).toBe(0);
    expect(result.current.notifications).toEqual([]);
  });
  it('handles an already-cleared inbox as a confirmed zero, not a failure', async () => {
    const {result} = setup('dismiss',false,1150,0,true);
    await waitFor(() => expect(result.current.totalCount).toBe(1200));
    act(() => result.current.clearAll());
    await waitFor(() => expect(mock.success).toHaveBeenCalledWith('No active notifications remained.'));
    expect(mock.error).not.toHaveBeenCalled();
  });
  it.each([null,-1,1.5,'1200'])('refuses an unconfirmed bulk receipt (%s)', async receipt => {
    const {result} = setup('dismiss',false,1150,receipt,true);
    await waitFor(() => expect(result.current.totalCount).toBe(1200));
    act(() => result.current.clearAll());
    await waitFor(() => expect(mock.error).toHaveBeenCalled());
    expect(mock.success).not.toHaveBeenCalled();
  });
  it('does not report success when the database rejects a stale actor', async () => {
    const {result} = setup('dismiss',false,1150,null,true,{code:'42501'});
    await waitFor(() => expect(result.current.totalCount).toBe(1200));
    act(() => result.current.clearAll());
    await waitFor(() => expect(mock.error).toHaveBeenCalled());
    expect(mock.success).not.toHaveBeenCalled();
  });
  it.each(['markAsRead','dismissNotification'] as const)('requires the exact scoped row for %s', async action => {
    const {result,mutation} = setup('read', false, 1150, [{id:'12'}]);
    await waitFor(() => expect(result.current.unreadCount).toBe(1150));
    act(() => result.current[action]('12'));
    await waitFor(() => expect(mutation.select).toHaveBeenCalledWith('id'));
    expect(mutation.eq.mock.calls).toEqual([['organization_id','lab'],['user_id','actor'],['id','12']]);
    await waitFor(() => expect(result.current.unreadCount).toBe(0));
    expect(mock.error).not.toHaveBeenCalled();
  });
  it.each([{rows:[]}, {rows:[{id:'other'}]}])('refuses stale or unavailable single notification updates ($rows)', async ({rows}) => {
    const {result,mutation} = setup('read', false, 1150, rows);
    await waitFor(() => expect(result.current.unreadCount).toBe(1150));
    act(() => result.current.dismissNotification('12'));
    await waitFor(() => expect(mock.error).toHaveBeenCalled());
    expect(mutation.select).toHaveBeenCalledWith('id');
  });
  it('exposes a failed count as an error rather than a successful empty inbox', async () => {
    const {result} = setup('none', true);
    await waitFor(() => expect(result.current.isError).toBe(true));
    expect(result.current.notifications).toEqual([]);
  });
  it('rejects inconsistent exact counts rather than displaying an impossible inbox', async () => {
    const {result} = setup('none', false, 1190);
    await waitFor(() => expect(result.current.isError).toBe(true));
    expect(result.current.notifications).toEqual([]);
    expect(result.current.totalCount).toBe(0);
    expect(result.current.unreadCount).toBe(0);
  });
});
