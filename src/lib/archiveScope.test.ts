import { describe, expect, it } from 'vitest';
import { assertArchiveScope } from './archiveScope';
const scope={schema_version:1,exported_by:'actor',organization_id:'lab'};
const lab={...scope,archive_type:'laboratory_operational_records'};
const project={...scope,archive_type:'released_project_records',project:{id:'p',organization_id:'lab'}};
describe('confidential archive download scope',()=>{
  it('accepts the exact intended actor, laboratory and project',()=>{
    expect(()=>assertArchiveScope(JSON.stringify(lab),'actor','lab')).not.toThrow();
    expect(()=>assertArchiveScope(JSON.stringify(project),'actor','lab','p')).not.toThrow();
  });
  it('rejects stale identity, wrong laboratory and wrong archive kind',()=>{
    for(const row of [{...lab,exported_by:'other'},{...lab,organization_id:'other'},project,{...lab,schema_version:2}])
      expect(()=>assertArchiveScope(JSON.stringify(row),'actor','lab')).toThrow();
  });
  it('rejects a mismatched project even when the envelope matches',()=>{
    for(const row of [{...project,project:{id:'other',organization_id:'lab'}},{...project,project:{id:'p',organization_id:'other'}},{...project,project:null}])
      expect(()=>assertArchiveScope(JSON.stringify(row),'actor','lab','p')).toThrow();
  });
  it('rejects malformed and non-object responses',()=>{
    for(const row of ['{','null','[]','"text"'])
      expect(()=>assertArchiveScope(row,'actor','lab')).toThrow();
  });
});
