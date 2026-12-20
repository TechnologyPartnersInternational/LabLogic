import {afterEach,beforeEach,describe,expect,it,vi} from 'vitest';
import {cleanup,fireEvent,render,screen,waitFor} from '@testing-library/react';
import {webcrypto} from 'node:crypto';
import {AnalyticalAmendmentIntake} from './AnalyticalAmendmentIntake';
const state=vi.hoisted(()=>({rpc:vi.fn(),getUser:vi.fn(),from:vi.fn()}));
vi.mock('@/integrations/supabase/client',()=>({supabase:{rpc:state.rpc,auth:{getUser:state.getUser},from:state.from}}));
const actor='f6300000-0000-4000-8000-000000000005',lab='f6300000-0000-4000-8000-000000000001',projectId='f6300000-0000-4000-8000-000000000010',resultId='f6300000-0000-4000-8000-000000000015',verifiedHash='a'.repeat(64);
const register={actor_id:actor,organization_id:lab,project_id:projectId,version:1,pdf_sha256:verifiedHash,results:[{id:resultId,sample:'S1',parameter:'Calcium',value:'40',unit:'mg/L',calculated:false}],requests:[]};
function mount(){return render(<AnalyticalAmendmentIntake actor={actor} lab={lab} projectId={projectId} verifiedVersion={1} verifiedHash={verifiedHash}/>);}
async function load(){fireEvent.click(screen.getByRole('button',{name:'Load correction register'}));await screen.findByText('S1 — Calcium: 40 mg/L');}
describe('post-issuance amendment intake',()=>{
 beforeEach(()=>{
  state.rpc.mockReset();state.getUser.mockResolvedValue({data:{user:{id:actor}},error:null});
  state.from.mockReturnValue({select:()=>({eq:()=>({single:async()=>({data:{organization_id:lab,deactivated_at:null},error:null})})})});
  vi.stubGlobal('crypto',webcrypto);
 });
 afterEach(()=>{cleanup();vi.unstubAllGlobals();});
 it('requires selected issued evidence, a reason and explicit confirmation; records no revised certificate',async()=>{
  let created:string|undefined;
  state.rpc.mockImplementation(async(name:string,args:Record<string,unknown>)=>{
   if(name==='request_analytical_amendment_for_actor'){created=String(args._request_id);return {data:created,error:null};}
   return {data:created?{...register,requests:[{id:created,source_version:1,source_pdf_sha256:verifiedHash,reason:'Check instrument transcription',result_ids:[resultId],requested_at:'2026-12-20T00:00:00Z',requested_by:actor,cancelled_at:null,cancellation_reason:null}]}:register,error:null};
  });
  mount();await load();
  const button=screen.getByRole('button',{name:'Record correction request'});
  expect(button).toBeDisabled();
  fireEvent.click(screen.getByRole('checkbox',{name:/S1 — Calcium/}));
  fireEvent.change(screen.getByLabelText('Analytical correction reason'),{target:{value:'Check instrument transcription'}});
  expect(button).toBeDisabled();
  fireEvent.click(screen.getByRole('checkbox',{name:/I confirm the selected issued results/}));
  expect(button).not.toBeDisabled();
  fireEvent.click(button);
  expect(await screen.findByText('Correction request recorded. No analytical value or certificate has changed.')).toBeInTheDocument();
  expect(state.rpc).toHaveBeenCalledWith('request_analytical_amendment_for_actor',{_expected_actor:actor,_expected_lab:lab,_project_id:projectId,_request_id:created,_source_version:1,_source_pdf_sha256:verifiedHash,_result_ids:[resultId],_reason:'Check instrument transcription'});
  expect(screen.queryByRole('button',{name:'Record correction request'})).not.toBeInTheDocument();
 });
 it('refuses a stale retrieved version and does not present new request controls',async()=>{
  state.rpc.mockResolvedValue({data:{...register,version:2},error:null});
  mount();fireEvent.click(screen.getByRole('button',{name:'Load correction register'}));
  expect(await screen.findByText(/A different version is now current/)).toBeInTheDocument();
  expect(screen.queryByRole('button',{name:'Record correction request'})).not.toBeInTheDocument();
 });
 it('does not render a foreign register',async()=>{
  state.rpc.mockResolvedValue({data:{...register,organization_id:'foreign'},error:null});
  mount();fireEvent.click(screen.getByRole('button',{name:'Load correction register'}));
  expect(await screen.findByText(/Correction register unavailable/)).toBeInTheDocument();
  expect(screen.queryByText(/S1 — Calcium/)).not.toBeInTheDocument();
 });
 it('requires a cancellation reason and refreshes the durable register',async()=>{
  const id='f6300000-0000-4000-8000-000000000027';
  const request={id,source_version:1,source_pdf_sha256:verifiedHash,reason:'Check transcription',result_ids:[resultId],requested_at:'2026-12-20T00:00:00Z',requested_by:actor,cancelled_at:null,cancellation_reason:null};
  let cancelled=false;
  state.rpc.mockImplementation(async(name:string)=>{
   if(name==='cancel_analytical_amendment_for_actor'){cancelled=true;return {data:id,error:null};}
   return {data:{...register,requests:[cancelled?{...request,cancelled_at:'2026-12-20T01:00:00Z',cancellation_reason:'Not a transcription error'}:request]},error:null};
  });
  mount();fireEvent.click(screen.getByRole('button',{name:'Load correction register'}));
  const button=await screen.findByRole('button',{name:'Cancel correction request'});
  expect(button).toBeDisabled();
  fireEvent.change(screen.getByLabelText('Cancellation reason'),{target:{value:'Not a transcription error'}});
  fireEvent.click(button);
  expect(await screen.findByText(/Correction request cancelled/)).toBeInTheDocument();
  expect(state.rpc).toHaveBeenCalledWith('cancel_analytical_amendment_for_actor',{_expected_actor:actor,_expected_lab:lab,_project_id:projectId,_request_id:id,_reason:'Not a transcription error'});
  await waitFor(()=>expect(screen.getByRole('button',{name:'Record correction request'})).toBeDisabled());
 });
});
