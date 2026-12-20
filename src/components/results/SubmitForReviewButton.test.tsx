import {afterEach,beforeEach,describe,expect,it,vi} from 'vitest';
import {act,cleanup,fireEvent,render,screen,waitFor,within} from '@testing-library/react';
import {SubmitForReviewButton} from './SubmitForReviewButton';
const mock=vi.hoisted(()=>({mutate:vi.fn(),refetch:vi.fn(),readWarnings:vi.fn(),isFetching:false,isError:false,actor:'analyst',rows:[
  {id:'wet',status:'draft',entered_by:'analyst',entered_value:'40.0',updated_at:'v-wet',parameter_config:{parameter:{department_id:'wet',lab_section:'wet_chemistry'}}},
  {id:'instrument',status:'draft',entered_by:'analyst',entered_value:'0.5',updated_at:'v-inst',parameter_config:{parameter:{department_id:'instrument',lab_section:'instrumentation'}}},
  {id:'micro',status:'draft',entered_by:'analyst',entered_value:'12',updated_at:'v-micro',parameter_config:{parameter:{department_id:'micro',lab_section:'microbiology'}}},
  {id:'custom',status:'draft',entered_by:'analyst',entered_value:'1',updated_at:'v-custom',parameter_config:{parameter:{department_id:'custom',lab_section:'wet_chemistry'}}},
  {id:'colleague',status:'draft',entered_by:'other',entered_value:'15',updated_at:'v-other',parameter_config:{parameter:{department_id:'wet',lab_section:'wet_chemistry'}}},
  {id:'blank',status:'draft',entered_by:'analyst',entered_value:'',updated_at:'v-blank',parameter_config:{parameter:{department_id:'wet',lab_section:'wet_chemistry'}}}
]}));
vi.mock('@/hooks/useAuth',()=>({useAuth:()=>({user:{id:mock.actor},profile:{id:mock.actor,organization_id:'lab'},isAnalyst:true})}));
vi.mock('@/hooks/useResults',()=>({useResultsByProject:()=>({data:mock.rows,isSuccess:!mock.isError,isFetching:mock.isFetching,isError:mock.isError,refetch:mock.refetch}),readDraftSubmissionWarnings:mock.readWarnings,useSubmitDraftResults:()=>({mutateAsync:mock.mutate,isPending:false})}));
vi.mock('@/hooks/useSamples',()=>({useSamplesByProject:()=>({data:[],isSuccess:true,isFetching:false,isError:false,refetch:async()=>({data:[],isSuccess:true,isError:false})})}));
vi.mock('@/hooks/useScientificValidation',()=>({useScientificValidation:()=>({readiness:'ready',validationsBySample:new Map()})}));
vi.mock('sonner',()=>({toast:{info:vi.fn(),success:vi.fn(),error:vi.fn()}}));
beforeEach(()=>{mock.readWarnings.mockImplementation(async(_actor,_lab,_project,_department,ids:string[])=>Object.fromEntries(ids.map(id=>[id,[]])));mock.refetch.mockImplementation(async()=>({isSuccess:true,isError:false,data:mock.rows}));});
afterEach(()=>{cleanup();mock.mutate.mockReset();mock.refetch.mockReset();mock.readWarnings.mockReset();mock.actor='analyst';mock.isFetching=false;mock.isError=false;mock.rows[0].updated_at='v-wet';mock.rows[5].entered_value='';});
describe('department submission user entry point',()=>{
 it.each([['wet','wet_chemistry','v-wet'],['instrument','instrumentation','v-inst'],['micro','microbiology','v-micro'],['custom','custom_department','v-custom']])('submits only own %s rows',async(department,section,revision)=>{
   mock.mutate.mockResolvedValue(1);
   render(<SubmitForReviewButton projectId="synthetic" departmentId={department} labSection={section} labLabel={department}/>);
   fireEvent.click(screen.getByRole('button',{name:/Submit for Review/}));
   const dialog=await screen.findByRole('alertdialog');
   if(department==='wet') expect(dialog).toHaveTextContent(/Visible blank drafts: 1.*Visible filled drafts owned by other users: 1/);
   fireEvent.click(within(dialog).getByRole('button',{name:'Submit for Review'}));
   await waitFor(()=>expect(mock.mutate).toHaveBeenCalledWith([{id:department,expectedUpdatedAt:revision}]));
 });
 it('requires an explanation for exact recorded warnings and submits it with the selected revision',async()=>{
   mock.readWarnings.mockResolvedValue({wet:[{id:'flag-one',code:'SYN',message:'Check synthetic value'}]});
   mock.mutate.mockResolvedValue(1);
   render(<SubmitForReviewButton projectId="synthetic" departmentId="wet" labSection="wet_chemistry" labLabel="Wet"/>);
   fireEvent.click(screen.getByRole('button',{name:/Submit for Review/}));
   const dialog=await screen.findByRole('alertdialog');
   const confirm=within(dialog).getByRole('button',{name:'Submit for Review'});
   expect(dialog).toHaveTextContent('SYN: Check synthetic value');
   expect(confirm).toBeDisabled();
   fireEvent.change(within(dialog).getByLabelText('Warning explanation (required)'),{target:{value:'  Confirmed instrument reading  '}});
   fireEvent.click(confirm);
   await waitFor(()=>expect(mock.mutate).toHaveBeenCalledWith([{id:'wet',expectedUpdatedAt:'v-wet',warningExplanation:{reason:'Confirmed instrument reading',sourceRevision:'v-wet',flagIds:['flag-one'],advisories:[]}}]));
 });
 it('does not open a confirmation when recorded warning retrieval fails',async()=>{
   mock.readWarnings.mockRejectedValue(new Error('unavailable'));
   render(<SubmitForReviewButton projectId="synthetic" departmentId="wet" labSection="wet_chemistry" labLabel="Wet"/>);
   fireEvent.click(screen.getByRole('button',{name:/Submit for Review/}));
   await waitFor(()=>expect(mock.readWarnings).toHaveBeenCalled());
   await waitFor(()=>expect(screen.getByRole('button',{name:/Submit for Review/})).toBeEnabled());
   expect(screen.queryByRole('alertdialog')).not.toBeInTheDocument();
   expect(mock.mutate).not.toHaveBeenCalled();
 });
 it('discards a confirmation even after switching accounts and returning',async()=>{
   const element=<SubmitForReviewButton projectId="synthetic" departmentId="wet" labSection="wet_chemistry" labLabel="Wet"/>;
   const view=render(element);
   fireEvent.click(screen.getByRole('button',{name:/Submit for Review/}));
   await screen.findByRole('alertdialog');
   mock.actor='other';view.rerender(<SubmitForReviewButton projectId="synthetic" departmentId="wet" labSection="wet_chemistry" labLabel="Wet"/>);
   mock.actor='analyst';view.rerender(<SubmitForReviewButton projectId="synthetic" departmentId="wet" labSection="wet_chemistry" labLabel="Wet"/>);
   expect(screen.queryByRole('alertdialog')).not.toBeInTheDocument();
   expect(mock.mutate).not.toHaveBeenCalled();
 });
 it('serializes rapid submissions of the same confirmation',async()=>{
   let resolve!: (n:number)=>void;
   mock.mutate.mockReturnValue(new Promise(r=>{resolve=r;}));
   render(<SubmitForReviewButton projectId="synthetic" departmentId="wet" labSection="wet_chemistry" labLabel="Wet"/>);
   fireEvent.click(screen.getByRole('button',{name:/Submit for Review/}));
   const button=within(await screen.findByRole('alertdialog')).getByRole('button',{name:'Submit for Review'});
   act(()=>{button.click();button.click();});
   expect(mock.mutate).toHaveBeenCalledTimes(1);
   await act(async()=>{resolve(1);});
   await waitFor(()=>expect(screen.queryByRole('alertdialog')).not.toBeInTheDocument());
 });
 it('refuses a changed revision and requires a new confirmation',async()=>{
   mock.mutate.mockResolvedValue(1);
   const element=<SubmitForReviewButton projectId="synthetic" departmentId="wet" labSection="wet_chemistry" labLabel="Wet"/>;
   const view=render(element);
   fireEvent.click(screen.getByRole('button',{name:/Submit for Review/}));
   await screen.findByRole('alertdialog');
   mock.rows[0].updated_at='newer';
   view.rerender(<SubmitForReviewButton projectId="synthetic" departmentId="wet" labSection="wet_chemistry" labLabel="Wet"/>);
   const dialog=await screen.findByRole('alertdialog');
   expect(within(dialog).getByRole('button',{name:'Submit for Review'})).toBeDisabled();
   expect(dialog).toHaveTextContent('The draft selection changed');
   expect(mock.mutate).not.toHaveBeenCalled();
   fireEvent.click(within(dialog).getByRole('button',{name:'Cancel'}));
   await waitFor(()=>expect(screen.queryByRole('alertdialog')).not.toBeInTheDocument());
   fireEvent.click(screen.getByRole('button',{name:/Submit for Review/}));
   fireEvent.click(within(await screen.findByRole('alertdialog')).getByRole('button',{name:'Submit for Review'}));
   await waitFor(()=>expect(mock.mutate).toHaveBeenCalledWith([{id:'wet',expectedUpdatedAt:'newer'}]));
 });
 it('does not open a confirmation when a refresh fails despite cached drafts',async()=>{
   mock.refetch.mockResolvedValue({isSuccess:false,isError:true,data:mock.rows});
   render(<SubmitForReviewButton projectId="synthetic" departmentId="wet" labSection="wet_chemistry" labLabel="Wet"/>);
   fireEvent.click(screen.getByRole('button',{name:/Submit for Review/}));
   await waitFor(()=>expect(mock.refetch).toHaveBeenCalledTimes(1));
   await waitFor(()=>expect(screen.getByRole('button',{name:/Submit for Review/})).toBeEnabled());
   expect(screen.queryByRole('alertdialog')).not.toBeInTheDocument();
   expect(mock.mutate).not.toHaveBeenCalled();
 });
 it('blocks a confirmation during an unsuccessful background read',async()=>{
   const element=<SubmitForReviewButton projectId="synthetic" departmentId="wet" labSection="wet_chemistry" labLabel="Wet"/>;
   const view=render(element);
   fireEvent.click(screen.getByRole('button',{name:/Submit for Review/}));
   const dialog=await screen.findByRole('alertdialog');
   mock.isFetching=true;view.rerender(<SubmitForReviewButton projectId="synthetic" departmentId="wet" labSection="wet_chemistry" labLabel="Wet"/>);
   expect(within(dialog).getByRole('button',{name:'Submit for Review'})).toBeDisabled();
   mock.isFetching=false;mock.isError=true;view.rerender(<SubmitForReviewButton projectId="synthetic" departmentId="wet" labSection="wet_chemistry" labLabel="Wet"/>);
   expect(within(dialog).getByRole('button',{name:'Submit for Review'})).toBeDisabled();
   expect(mock.mutate).not.toHaveBeenCalled();
 });
 it('requires new confirmation when the visible draft counts change',async()=>{
   const element=<SubmitForReviewButton projectId="synthetic" departmentId="wet" labSection="wet_chemistry" labLabel="Wet"/>;
   const view=render(element);
   fireEvent.click(screen.getByRole('button',{name:/Submit for Review/}));
   const dialog=await screen.findByRole('alertdialog');
   mock.rows[5].entered_value='2';view.rerender(<SubmitForReviewButton projectId="synthetic" departmentId="wet" labSection="wet_chemistry" labLabel="Wet"/>);
   expect(within(dialog).getByRole('button',{name:'Submit for Review'})).toBeDisabled();
   expect(mock.mutate).not.toHaveBeenCalled();
 });
 it('does not submit stale cached rows before any successful refresh',()=>{
   mock.isError=true;
   render(<SubmitForReviewButton projectId="synthetic" departmentId="wet" labSection="wet_chemistry" labLabel="Wet"/>);
   expect(screen.getByRole('button',{name:/Submit for Review/})).toBeDisabled();
   expect(screen.getByRole('button',{name:'Refresh drafts'})).toBeEnabled();
   expect(mock.mutate).not.toHaveBeenCalled();
 });
});
