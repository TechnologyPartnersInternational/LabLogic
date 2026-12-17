import {describe,it,expect} from 'vitest';
import {projectTurnaround as assess} from './projectTurnaround';
import {labToday} from './labDates';
const project={status:'active',tat:'24h',sample_receipt_date:'2026-12-15'};
describe('project turnaround from recorded receipt (#21 PRJ-09)',()=>{
  it('does not claim hourly precision from a date-only receipt',()=>{
    expect(assess(project,'2026-12-15')).toEqual({kind:'upcoming',dueDate:'2026-12-16'});
    expect(assess(project,'2026-12-16')).toEqual({kind:'due-today',dueDate:'2026-12-16'});
    expect(assess(project,'2026-12-17')).toEqual({kind:'overdue',dueDate:'2026-12-16'});
  });
  it.each([['24h','2027-01-01'],['48h','2027-01-02'],['72h','2027-01-03'],['5d','2027-01-05'],['7d','2027-01-07'],['10d','2027-01-10'],['14d','2027-01-14'],['21d','2027-01-21'],['30d','2027-01-30']])('interprets the existing %s option across year boundaries',(tat,dueDate)=>{
    expect(assess({...project,tat,sample_receipt_date:'2026-12-31'},dueDate)).toEqual({kind:'due-today',dueDate});
  });
  it('switches at the laboratory calendar boundary, not the browser or UTC boundary',()=>{
    expect(assess(project,labToday(new Date('2026-12-16T22:59:59Z'))).kind).toBe('due-today');
    expect(assess(project,labToday(new Date('2026-12-16T23:00:00Z'))).kind).toBe('overdue');
  });
  it('does not invent a deadline for missing, future, or unsupported values',()=>{
    expect(assess({...project,tat:null},'2026-12-17').kind).toBe('unset');
    expect(assess({...project,sample_receipt_date:null},'2026-12-17').kind).toBe('missing-receipt');
    expect(assess({...project,sample_receipt_date:'2026-12-18'},'2026-12-17').kind).toBe('future-receipt');
    for(const tat of ['2 business days','__proto__','0d'])expect(assess({...project,tat},'2026-12-17').kind).toBe('invalid');
    expect(assess({...project,sample_receipt_date:'2026-02-30'},'2026-12-17').kind).toBe('invalid');
  });
  it('does not flag completed, archived or issued work as overdue',()=>{
    for(const status of ['completed','archived'])expect(assess({...project,status},'2026-12-17').kind).toBe('closed');
    expect(assess({...project,results_issued_date:'2026-12-16'},'2026-12-17').kind).toBe('closed');
  });
});
