import {cleanup,fireEvent,render,screen} from '@testing-library/react';
import {afterEach,describe,expect,it,vi} from 'vitest';
import {AnalystNoteEditor} from './AnalystNoteEditor';
afterEach(cleanup);
describe('analyst comment editor',()=>{
  it('renders saved text separately, edits a draft and exposes an explicit save control',()=>{
    const onChange=vi.fn(),onSave=vi.fn();
    const {rerender}=render(<AnalystNoteEditor savedNote="Earlier comment" draftNote="" onChange={onChange} onSave={onSave} editable saving={false}/>);
    expect(screen.getByText('Earlier comment')).toBeInTheDocument();
    expect(screen.getByRole('button',{name:'Save All changes'})).toBeDisabled();
    fireEvent.change(screen.getByRole('textbox',{name:'Analyst comment'}),{target:{value:'New note'}});
    expect(onChange).toHaveBeenCalledWith('New note');
    rerender(<AnalystNoteEditor savedNote="Earlier comment" draftNote="New note" onChange={onChange} onSave={onSave} editable saving={false}/>);
    fireEvent.click(screen.getByRole('button',{name:'Save All changes'}));expect(onSave).toHaveBeenCalledTimes(1);
    rerender(<AnalystNoteEditor savedNote="New note" draftNote="" onChange={onChange} onSave={onSave} editable={false} saving={false}/>);
    expect(screen.getByText('New note')).toBeInTheDocument();
    expect(screen.queryByRole('textbox')).not.toBeInTheDocument();
    expect(screen.queryByRole('button')).not.toBeInTheDocument();
  });
  it('labels a rejection response and disables saving during the transaction',()=>{
    render(<AnalystNoteEditor savedNote={null} draftNote="Response" onChange={vi.fn()} onSave={vi.fn()} editable saving returned/>);
    expect(screen.getByRole('textbox',{name:'Analyst response'})).toBeDisabled();
    expect(screen.getByRole('button',{name:'Save All changes'})).toBeDisabled();
  });
});

it('renders hostile note markup and formula-like text literally (#44 SEC-10)',()=>{
  const note='<script data-note-fixture="yes">alert(1)</script> =1+2';
  const {container}=render(<AnalystNoteEditor savedNote={note} draftNote="" onChange={vi.fn()} onSave={vi.fn()} editable={false} saving={false}/>);
  expect(screen.getByText(note)).toBeInTheDocument();
  expect(container.querySelector('script[data-note-fixture]')).toBeNull();
});
