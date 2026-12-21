import {beforeEach,describe,expect,it,vi} from 'vitest';
import {analyticalReadScope} from '@/lib/analyticalReadScope';
import {completeAnalyticsExport,requireAnalyticsIdentity} from './analyticsIdentity';

const m=vi.hoisted(()=>({getUser:vi.fn(),profile:vi.fn(),roles:vi.fn()}));
vi.mock('@/hooks/useAuth',()=>({useAuth:vi.fn()}));
vi.mock('@/integrations/supabase/client',()=>({supabase:{
  auth:{getUser:m.getUser},
  from:(table:string)=>({select:()=>({eq:()=>table==='profiles'?{maybeSingle:m.profile}:{eq:m.roles}})}),
}}));

const profile={id:'actor',organization_id:'lab',deactivated_at:null};
const admin={role:'admin',department_id:null,lab_section:null,organization_id:'lab'};
const qa={role:'qa_officer',department_id:null,lab_section:null,organization_id:'lab'};
const scope={...analyticalReadScope('actor',profile,[admin,qa],false),userId:'actor'};
function grants(data:typeof admin[],count=data.length){m.roles.mockResolvedValue({data,count,error:null});}

describe('analytics identity and download boundary',()=>{
  beforeEach(()=>{
    vi.resetAllMocks();
    m.getUser.mockResolvedValue({data:{user:{id:'actor'}},error:null});
    m.profile.mockResolvedValue({data:profile,error:null});
    grants([qa,admin]);
  });
  it('permits equivalent current grants independent of query order',async()=>{
    await expect(requireAnalyticsIdentity(scope)).resolves.toEqual({userId:'actor',orgId:'lab'});
    expect(m.getUser).toHaveBeenCalledTimes(2);
  });
  it('refuses stale commercial export after same-account admin revocation',async()=>{
    grants([qa]);
    const download=vi.fn();
    await expect(completeAnalyticsExport(scope,()=>true,download)).rejects.toThrow('Analytics access changed');
    expect(download).not.toHaveBeenCalled();
  });
  it('refuses tenant reassignment or suspended profile',async()=>{
    m.profile.mockResolvedValueOnce({data:{...profile,organization_id:'other'},error:null});
    await expect(requireAnalyticsIdentity(scope)).rejects.toThrow('Analytics access changed');
    m.profile.mockResolvedValueOnce({data:{...profile,deactivated_at:'2026-01-01'},error:null});
    await expect(requireAnalyticsIdentity(scope)).rejects.toThrow('Analytics access changed');
  });
  it('refuses truncated or foreign grants',async()=>{
    grants([qa,admin],3);
    await expect(requireAnalyticsIdentity(scope)).rejects.toThrow('Analytics access changed');
    grants([qa,{...admin,organization_id:'other'}]);
    await expect(requireAnalyticsIdentity(scope)).rejects.toThrow('Analytics access changed');
  });
  it('refuses a department reassignment',async()=>{
    const analyst={role:'wet_chemistry_analyst',department_id:'d',lab_section:null,organization_id:'lab'};
    const expected={...analyticalReadScope('actor',profile,[analyst],false),userId:'actor'};
    m.roles.mockResolvedValue({data:[{...analyst,department_id:'e'}],count:1,error:null});
    await expect(requireAnalyticsIdentity(expected)).rejects.toThrow('Analytics access changed');
  });
  it('refuses account switching during access verification',async()=>{
    m.getUser.mockResolvedValueOnce({data:{user:{id:'actor'}},error:null})
      .mockResolvedValueOnce({data:{user:{id:'other'}},error:null});
    const download=vi.fn();
    await expect(completeAnalyticsExport(scope,()=>true,download)).rejects.toThrow();
    expect(download).not.toHaveBeenCalled();
  });
  it('suppresses download after the old workspace unmounts',async()=>{
    const download=vi.fn();
    let calls=0;
    await completeAnalyticsExport(scope,()=>++calls===1,download);
    expect(download).not.toHaveBeenCalled();
  });
  it('downloads only after the same active scope is reverified',async()=>{
    const download=vi.fn();
    await completeAnalyticsExport(scope,()=>true,download);
    expect(download).toHaveBeenCalledOnce();
  });
});
