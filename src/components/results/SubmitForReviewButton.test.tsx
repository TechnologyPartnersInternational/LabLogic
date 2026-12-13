import {afterEach,describe,expect,it,vi} from 'vitest';
import {cleanup,fireEvent,render,screen,waitFor,within} from '@testing-library/react';
import {SubmitForReviewButton} from './SubmitForReviewButton';
const mock=vi.hoisted(()=>({mutate:vi.fn(),rows:[
  {id:'wet',status:'draft',entered_value:'40.0',parameter_config:{parameter:{department_id:'wet',lab_section:'wet_chemistry'}}},
  {id:'instrument',status:'draft',entered_value:'0.5',parameter_config:{parameter:{department_id:'instrument',lab_section:'instrumentation'}}},
  {id:'micro',status:'draft',entered_value:'12',parameter_config:{parameter:{department_id:'micro',lab_section:'microbiology'}}},
  {id:'custom',status:'draft',entered_value:'1',parameter_config:{parameter:{department_id:'custom',lab_section:'wet_chemistry'}}}
]}));
vi.mock('@/hooks/useResults',()=>({useResultsByProject:()=>({data:mock.rows}),useUpdateResultsBatch:()=>({mutateAsync:mock.mutate,isPending:false})}));
vi.mock('sonner',()=>({toast:{info:vi.fn(),success:vi.fn(),error:vi.fn()}}));
afterEach(()=>{cleanup();mock.mutate.mockReset();});
describe('department submission user entry point',()=>{
 it.each([['wet','wet_chemistry'],['instrument','instrumentation'],['micro','microbiology'],['custom','custom_department']])('submits only %s rows',async(department,section)=>{
   mock.mutate.mockResolvedValue([]);
   render(<SubmitForReviewButton projectId="synthetic" departmentId={department} labSection={section} labLabel={department}/>);
   fireEvent.click(screen.getByRole('button',{name:/Submit for Review/}));
   const dialog=screen.getByRole('alertdialog');
   fireEvent.click(within(dialog).getByRole('button',{name:'Submit for Review'}));
   await waitFor(()=>expect(mock.mutate).toHaveBeenCalledWith([{id:department,status:'pending_review',requireDraft:true}]));
 });
});
