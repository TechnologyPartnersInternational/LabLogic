import { describe, expect, it } from 'vitest';
import { isCurrentReportQuery, isCurrentReportUpdate, reportReadScope } from './reportRefreshScope';
const profile={id:'actor',organization_id:'lab-a'};
const qa={role:'qa_officer',department_id:null};
const supervisor={role:'lab_supervisor',department_id:'wet'};
describe('report refresh identity (#8/#36)',()=>{
  it('waits for authorized, resolved laboratory identity',()=>{
    for(const roles of [[qa],[supervisor],[{role:'admin',department_id:null}]]) expect(reportReadScope('actor',profile,roles,false).enabled).toBe(true);
    for(const scope of [
      reportReadScope('actor',profile,[qa],true),reportReadScope('other',profile,[qa],false),
      reportReadScope('actor',null,[qa],false),reportReadScope('actor',{...profile,organization_id:null},[qa],false),
      reportReadScope('actor',profile,[{role:'wet_chemistry_analyst',department_id:'wet'}],false),
      reportReadScope(undefined,profile,[qa],false),
    ]){
      expect(scope.enabled).toBe(false);
      expect(isCurrentReportUpdate({organization_id:'lab-a'},scope)).toBe(false);
      expect(isCurrentReportQuery(['releasable-projects',scope.orgId,scope.userId,scope.roleKey],scope)).toBe(false);
    }
  });
  it('invalidates only current actor, tenant and role keys',()=>{
    const scope=reportReadScope('actor',profile,[qa,supervisor],false);
    expect(reportReadScope('actor',profile,[supervisor,qa],false).roleKey).toBe(scope.roleKey);
    for(const prefix of [['releasable-projects'],['project-report','project']]){
      expect(isCurrentReportQuery([...prefix,'lab-a','actor',scope.roleKey],scope)).toBe(true);
      expect(isCurrentReportQuery([...prefix,'lab-b','actor',scope.roleKey],scope)).toBe(false);
      expect(isCurrentReportQuery([...prefix,'lab-a','other',scope.roleKey],scope)).toBe(false);
      expect(isCurrentReportQuery([...prefix,'lab-a','actor','qa_officer:'],scope)).toBe(false);
      expect(isCurrentReportQuery([...prefix,'lab-a','actor',scope.roleKey,'extra'],scope)).toBe(false);
    }
    expect(isCurrentReportQuery(['results','lab-a','actor',scope.roleKey],scope)).toBe(false);
  });
  it('rejects foreign and incomplete event payloads',()=>{
    const scope=reportReadScope('actor',profile,[qa],false);
    expect(isCurrentReportUpdate({organization_id:'lab-a'},scope)).toBe(true);
    for(const row of [{organization_id:'lab-b'},{},null,{organization_id:null},'lab-a']) expect(isCurrentReportUpdate(row,scope)).toBe(false);
  });
});
