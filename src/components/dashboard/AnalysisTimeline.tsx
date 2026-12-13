import { useState } from 'react';
import { addDays, format, startOfDay } from 'date-fns';
import { Link } from 'react-router-dom';
import { ChevronLeft, ChevronRight } from 'lucide-react';
import { useProjects } from '@/hooks/useProjects';
import { Button } from '@/components/ui/button';

export function AnalysisTimeline() {
  const [offset, setOffset] = useState(0);
  const {data, isLoading, isError} = useProjects();
  const first = addDays(startOfDay(new Date()), offset * 7 - 1);
  const dates = Array.from({ length: 7 }, (_, i) => addDays(first, i));
  const active = (data ?? []).filter(p => p.status === 'active');
  return <section className="min-w-0" aria-label="Project timeline">
    <div className="flex items-center justify-between flex-wrap gap-2 mb-4">
      <h2 className="text-xl font-semibold">Project timeline</h2>
      <div className="flex items-center gap-2 text-xs">
        <Button aria-label="Previous week" variant="outline" size="icon" onClick={() => setOffset(offset-1)}><ChevronLeft /></Button>
        <button onClick={() => setOffset(0)} title="Return to current week">{format(first,'d MMM')} – {format(dates[6],'d MMM yyyy')}</button>
        <Button aria-label="Next week" variant="outline" size="icon" onClick={() => setOffset(offset+1)}><ChevronRight /></Button>
      </div>
    </div>
    {isError ? <p role="alert">Project dates unavailable.</p> : isLoading ? <p>Loading projects…</p> : !active.length ? <p>No active projects.</p> :
      <div className="overflow-auto max-h-96">
        <table className="w-full text-xs min-w-[550px] table-fixed timeline">
          <thead className="sticky top-0 bg-background z-10"><tr><th className="w-[34%] text-left">Analysis dates</th>
            {dates.map(day => <th key={+day}>{format(day,'EEE d')}</th>)}</tr></thead>
          <tbody>{active.map(p => {
            const start = p.analysis_start_date?.slice(0,10);
            const end = p.analysis_end_date?.slice(0,10);
            return <tr key={p.id}>
              <td><Link className="block hover:underline" to={'/projects/'+p.id}><strong>{p.code}</strong><span className="block truncate" title={p.title}>{p.title}</span>
                <span className="block text-muted-foreground">{start || 'Start unset'} – {end || 'End unset'}</span></Link></td>
              {dates.map(day => {
                const key = format(day,'yyyy-MM-dd');
                const marked = start && end ? key >= start && key <= end : key === start || key === end;
                return <td key={key} className={key === format(new Date(),'yyyy-MM-dd') ? 'bg-accent/10' : ''}>
                  {marked && <span className="block h-5 bg-accent/40" />}
                </td>;
              })}
            </tr>;
          })}</tbody>
        </table>
      </div>}
  </section>;
}
