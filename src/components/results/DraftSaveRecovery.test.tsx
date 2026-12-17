import {afterEach,describe,expect,it,vi} from 'vitest';
import {cleanup,fireEvent,render,screen,waitFor,within} from '@testing-library/react';
import {DraftSaveRecovery} from './DraftSaveRecovery';
import {compareDraftSave,type StoredDraft} from '@/lib/draftSaveRecovery';

const attempts=[{label:'S-01 / Ca',patch:{id:'a',expectedUpdatedAt:'v1',entered_value:'25.00',canonical_value:25,qualifier:null,analyst_notes:'Check <literal>'}},
  {label:'S-02 / Ca',patch:{id:'b',expectedUpdatedAt:'v2',entered_value:'ND',canonical_value:null,qualifier:'ND'}}];
const original:StoredDraft[]=[{id:'a',updated_at:'v1',status:'draft',entered_value:'3',canonical_value:3,qualifier:null,analyst_notes:null},
  {id:'b',updated_at:'v2',status:'draft',entered_value:'2',canonical_value:2,qualifier:null}];
afterEach(cleanup);
describe('uncertain atomic save recovery (#27, #28)',()=>{
  it('uses exact values, including precision, qualifiers and notes, without treating missing fields as null',()=>{
    const after:StoredDraft[]=[{id:'a',updated_at:'v3',status:'draft',entered_value:'25.00',canonical_value:25,qualifier:null,analyst_notes:'Check <literal>'},
      {id:'b',updated_at:'v4',status:'draft',entered_value:'ND',qualifier:'ND'}];
    const rows=compareDraftSave(attempts,after);
    expect(rows.map(r=>[r.matches,r.unchanged,r.visible])).toEqual([[true,false,true],[false,false,true]]);
    expect(compareDraftSave(attempts,[after[0]]).map(r=>r.visible)).toEqual([true,false]);
  });
  it('does not allow resume before an explicit fresh read or after a failed read',async()=>{
    const resume=vi.fn(),refresh=vi.fn().mockRejectedValueOnce(new Error('offline')).mockResolvedValueOnce(original);
    render(<DraftSaveRecovery attempts={attempts} refresh={refresh} onResume={resume}/>);
    expect(screen.queryByRole('button',{name:'Resume editing'})).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole('button',{name:'Check stored values'}));
    await screen.findByText(/Stored values could not be verified/);
    expect(screen.queryByRole('button',{name:'Resume editing'})).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole('button',{name:'Check stored values'}));
    await screen.findByText('0 of 2 rows currently match the proposed fields. 0 rows are unavailable.');
    expect(within(screen.getByRole('table',{name:'Save outcome comparison'})).getByText('25.00')).toBeInTheDocument();
    expect(resume).not.toHaveBeenCalled();
    fireEvent.click(screen.getByRole('button',{name:'Resume editing'}));
    expect(resume).toHaveBeenCalledTimes(1);
  });
  it('blocks retry for changed, approved, or inaccessible rows, including matching saved values',async()=>{
    const refresh=vi.fn().mockResolvedValue([{id:'a',updated_at:'v3',status:'approved',entered_value:'25.00',canonical_value:25,qualifier:null,analyst_notes:'Check <literal>'}]);
    render(<DraftSaveRecovery attempts={attempts} refresh={refresh} onResume={vi.fn()}/>);
    fireEvent.click(screen.getByRole('button',{name:'Check stored values'}));
    await screen.findByText('1 of 2 rows currently match the proposed fields. 1 rows are unavailable.');
    expect(screen.queryByRole('button',{name:'Resume editing'})).not.toBeInTheDocument();
  });
});
