import { useProjectSamplesProgress } from '@/hooks/useSampleProgress';

export function SampleMap({projectId}: {projectId:string}) {
  const {data,isLoading,isError}=useProjectSamplesProgress(projectId);
  if (isLoading) return <p className="p-4">Loading sample progress…</p>;
  if (isError || !data) return <p role="alert" className="p-4">Sample progress unavailable.</p>;
  return <div className="grid grid-cols-[repeat(auto-fill,minmax(165px,1fr))] gap-3 p-4">
    {data.map(sample => <div key={sample.sampleId} className="rounded-lg border p-4 text-sm">
      <strong className="break-words">{sample.sampleLabId}</strong>
      <div className="relative my-3 mx-auto size-20">
        <svg aria-hidden="true" className="-rotate-90" viewBox="0 0 80 80" fill="none" strokeWidth="5">
          <circle cx="40" cy="40" r="36" className="stroke-muted"/>
          <circle cx="40" cy="40" r="36" pathLength="100" className="stroke-accent"
            strokeDasharray={`${sample.totalResults ? 100*sample.approvedResults/sample.totalResults : 0} 100`}/>
        </svg>
        <span className="absolute inset-0 grid place-items-center">{sample.approvedResults}/{sample.totalResults}</span>
      </div>
      <p className="text-center text-xs text-muted-foreground">Approved · {sample.enteredResults} entered</p>
    </div>)}
  </div>;
}
