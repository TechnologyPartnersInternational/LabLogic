import {describe,it,expect} from 'vitest';
import {bulkCellAction,bulkPreviewStillCurrent,bulkPreviewPage,type BulkPreviewRow} from './bulkPreview';
const patch={id:'r',expectedUpdatedAt:'v1',entered_value:'ND',entered_unit:'mg/L',canonical_value:null,canonical_unit:'mg/L',qualifier:'ND',is_below_mdl:true};
const row:BulkPreviewRow={rowNumber:3,sampleId:'s',sampleLabel:'S-1',configId:'c',parameter:'Calcium',method:'M1',prior:'3',priorUnit:'mg/L',patch};
const current={id:'r',updated_at:'v1',entered_value:'3',entered_unit:'mg/L'};
describe('bulk preview',()=>{
  it('skips blanks and generated unavailable placeholders, but never silently skips an editable N/A entry',()=>{
    expect(bulkCellAction(null,true)).toBe('skip');
    expect(bulkCellAction('',true)).toBe('skip');
    expect(bulkCellAction('N/A',false)).toBe('skip');
    expect(bulkCellAction('N/A',true)).toBe('parse');
    expect(bulkCellAction(0,true)).toBe('parse');
    expect(bulkCellAction('ND',true)).toBe('parse');
    expect(bulkCellAction(1,false)).toBe('reject');
    expect(bulkCellAction({formula:'1'},false)).toBe('reject');
  });
  it('rejects stale, replaced, changed and noneditable results before saving the preview patch',()=>{
    expect(bulkPreviewStillCurrent(row,current,true)).toBe(true);
    for(const changed of [{id:'other'},{updated_at:'v2'},{entered_value:'4'},{entered_unit:'g/L'}]){
      expect(bulkPreviewStillCurrent(row,{...current,...changed},true)).toBe(false);
    }
    expect(bulkPreviewStillCurrent(row,current,false)).toBe(false);
    expect(bulkPreviewStillCurrent(row,undefined,true)).toBe(false);
    expect(bulkPreviewStillCurrent({...row,patch:{...patch,expectedUpdatedAt:''}},current,true)).toBe(false);
  });
  it('makes every entry reviewable without rendering the entire workbook',()=>{
    const rows=Array.from({length:101},(_,i)=>({...row,rowNumber:i+3,patch:{...patch,id:String(i)}}));
    expect(bulkPreviewPage(rows,0).rows).toEqual(rows.slice(0,50));
    expect(bulkPreviewPage(rows,1).rows).toEqual(rows.slice(50,100));
    expect(bulkPreviewPage(rows,10).rows).toEqual(rows.slice(100));
    expect(bulkPreviewPage(rows,-1).index).toBe(0);
    expect(bulkPreviewPage([],0).pages).toBe(1);
    expect(()=>bulkPreviewPage(rows,0,0)).toThrow();
  });
});
