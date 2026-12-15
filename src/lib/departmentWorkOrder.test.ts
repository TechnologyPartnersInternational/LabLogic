import {describe,it,expect} from 'vitest';
import {parseDepartmentWorkOrder,workOrderCounts} from './departmentWorkOrder';
const identity={actor_id:'a',organization_id:'lab',project_id:'p',department_id:'d'};
const row={sample_id:'s',lab_id:'S1',field_id:null,matrix:'water',collection_date:'2026-12-15',config_id:'c1',parameter_name:'Hardness',abbreviation:'TH',method_code:'M1',unit:'mg/L'};
const raw={...identity,project_code:'P1',project_title:'Pilot',department_name:'Wet Chemistry',generated_at:'2026-12-15T00:00:00Z',assignments:[row,{...row,config_id:'c2',method_code:'M2'},{...row,sample_id:'s2',lab_id:'S2'}]};
describe('department work order',()=>{
  it('retains distinct configurations and counts assigned sample tests',()=>{
    const order=parseDepartmentWorkOrder(raw,identity);
    expect(workOrderCounts(order)).toEqual({samples:2,tests:3});
    expect(order.assignments.map(r=>r.method_code)).toEqual(['M1','M2','M1']);
  });
  it('rejects wrong identity, duplicate assignment and incomplete metadata',()=>{
    for(const v of [{...raw,actor_id:'b'},{...raw,organization_id:'other'},{...raw,project_id:'other'},{...raw,department_id:'other'},
      {...raw,assignments:[row,row]},{...raw,assignments:[{...row,method_code:null}]},{...raw,assignments:[{...row,unit:''}]}])
      expect(()=>parseDepartmentWorkOrder(v,identity)).toThrow();
  });
  it('only emits assignment metadata, stripping extra fields',()=>{
    const order=parseDepartmentWorkOrder({...raw,assignments:[{...row,entered_value:123,analyst_notes:'private'}]},identity);
    expect(order.assignments[0]).toEqual(row);
    expect(workOrderCounts(parseDepartmentWorkOrder({...raw,assignments:[]},identity))).toEqual({samples:0,tests:0});
  });
});
