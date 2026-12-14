import { afterEach, describe, expect, it, vi } from 'vitest';
import { cleanup, renderHook, waitFor } from '@testing-library/react';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import type { ReactNode } from 'react';
import { useMethods } from './useMethods';
import { useParameters } from './useParameters';
const state=vi.hoisted(()=>({auth:{user:{id:'a'},profile:{id:'a',organization_id:'lab-a'},roles:[],loading:false},from:vi.fn()}));
vi.mock('@/hooks/useAuth',()=>({useAuth:()=>state.auth}));
vi.mock('@/integrations/supabase/client',()=>({supabase:{from:state.from}}));
afterEach(()=>{cleanup();state.from.mockReset();});
describe('catalogue isolation and completeness',()=>{
  it('loads all 1201 records per catalogue and does not display previous lab during identity hydration',async()=>{
    state.auth={user:{id:'a'},profile:{id:'a',organization_id:'lab-a'},roles:[],loading:false};
    state.from.mockImplementation((table:string)=>{
      let org='';
      const q={select:()=>q,eq:(key:string,value:string)=>{expect(key).toBe('organization_id');org=value;return q;},order:()=>q,
        range:async(from:number,to:number)=>({error:null,count:1201,data:Array.from({length:Math.max(0,Math.min(1201,to+1)-from)},(_,i)=>({id:org+table+(from+i),name:org}))})};
      return q;
    });
    const client=new QueryClient({defaultOptions:{queries:{retry:false}}});
    const wrapper=({children}:{children:ReactNode})=><QueryClientProvider client={client}>{children}</QueryClientProvider>;
    const view=renderHook(()=>({methods:useMethods(),parameters:useParameters()}),{wrapper});
    await waitFor(()=>expect(view.result.current.methods.data).toHaveLength(1201));
    await waitFor(()=>expect(view.result.current.parameters.data).toHaveLength(1201));
    state.auth={...state.auth,user:{id:'b'}};
    view.rerender();
    expect(view.result.current.methods.data).toBeUndefined();
    expect(view.result.current.parameters.data).toBeUndefined();
    state.auth={...state.auth,profile:{id:'b',organization_id:'lab-b'}};
    view.rerender();
    await waitFor(()=>expect(view.result.current.methods.data?.[0].name).toBe('lab-b'));
    await waitFor(()=>expect(view.result.current.parameters.data?.[0].name).toBe('lab-b'));
  });
});
