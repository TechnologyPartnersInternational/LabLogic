import { describe,it,expect } from 'vitest';
import {canSelectReview,reviewCompleteness,selectedVersions} from '../reviewBatch';
const r={id:'r',sample_id:'s',status:'pending_review',entered_value:'0',entered_by:'analyst',reviewed_by:null,updated_at:'v1',parameter_config:{id:'c',parameter:{department_id:'A',lab_section:'wet_chemistry'}}};
const role={role:'lab_supervisor',department_id:'A',lab_section:null};
describe('selective review',()=>{
 it('requires department and independent reviewer',()=>{
  expect(canSelectReview(r,'pending_review','supervisor',[role])).toBe(true);
  expect(canSelectReview(r,'pending_review','supervisor',[{...role,department_id:'B',lab_section:'wet_chemistry'}])).toBe(false);
  expect(canSelectReview(r,'pending_review','analyst',[role])).toBe(false);
  expect(canSelectReview(r,'pending_review','admin',[{...role,role:'admin'}])).toBe(false);
 });
 it('requires independent QA',()=>{
  const row={...r,status:'reviewed',reviewed_by:'supervisor'};
  const qa=[{...role,role:'qa_officer'}];
  expect(canSelectReview(row,'reviewed','qa',qa)).toBe(true);
  expect(canSelectReview(row,'reviewed','supervisor',qa)).toBe(false);
 });
 it('counts zero, missing tests, draft and blank rows correctly',()=>{
  expect(reviewCompleteness([{id:'s'},{id:'x'}],[r],'pending_review')).toEqual({complete:1,incomplete:1});
  expect(reviewCompleteness([{id:'s'}],[r,{...r,id:'r2',status:'draft'}],'pending_review').incomplete).toBe(1);
  expect(reviewCompleteness([{id:'s'}],[{...r,entered_value:' '}],'pending_review').incomplete).toBe(1);
  expect(reviewCompleteness([{id:'s'}],[r],'reviewed').incomplete).toBe(1);
 });
 it('never silently accepts refreshed or missing selected rows',()=>{
  expect(selectedVersions([r],new Map([['r','v1']]))).toEqual([r]);
  expect(selectedVersions([r],new Map([['r','v0']]))).toBeNull();
  expect(selectedVersions([],new Map([['r','v1']]))).toBeNull();
 });
});
