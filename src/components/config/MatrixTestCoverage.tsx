import { Link } from 'react-router-dom';
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card';
import { Button } from '@/components/ui/button';
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from '@/components/ui/table';
import { useParameterConfigs } from '@/hooks/useParameterConfigs';
import { useAllDepartments } from '@/hooks/useDepartments';

/** Show actual tenant configurations, not unapproved starter references. */
export function MatrixTestCoverage({ matrix, label }: { matrix: string; label: string }) {
  const configs = useParameterConfigs();
  const departments = useAllDepartments();
  const heading = `${label} — configured tests`;
  const libraryLink = `/config/parameters?matrix=${encodeURIComponent(matrix)}`;
  if (configs.isError || departments.isError) {
    return <Card><CardHeader><CardTitle>{heading}</CardTitle></CardHeader><CardContent>
      <p role="alert">Test or department coverage is unavailable. Do not assume that this matrix has no tests.</p>
      <Button variant="outline" onClick={() => { void configs.refetch(); void departments.refetch(); }}>Retry coverage</Button>
    </CardContent></Card>;
  }
  if (!configs.isSuccess || !departments.isSuccess) {
    return <Card><CardHeader><CardTitle>{heading}</CardTitle></CardHeader><CardContent><p role="status">Loading test and department coverage…</p></CardContent></Card>;
  }
  const rows = configs.data.filter(c => c.matrix === matrix);
  const counts = new Map<string, number>();
  rows.forEach(c => counts.set(c.parameter_id, (counts.get(c.parameter_id) ?? 0) + 1));
  const byId = new Map(departments.data.map(d => [d.id, d]));
  return <Card>
    <CardHeader>
      <CardTitle>{heading}</CardTitle>
      <CardDescription>{counts.size} configured parameters · {rows.length} configuration records. Review conflicting or missing links before assigning tests.</CardDescription>
      <Link className="text-sm underline underline-offset-2 text-primary w-fit" to={libraryLink}>Manage {label} parameters</Link>
    </CardHeader>
    <CardContent>
      {!rows.length ? <p role="status">No tests have been configured for this matrix.</p> :
        <Table aria-label={heading}>
          <TableHeader><TableRow>
            <TableHead>Parameter</TableHead><TableHead>Department</TableHead><TableHead>Method</TableHead><TableHead>Reporting unit</TableHead><TableHead>Configuration</TableHead>
          </TableRow></TableHeader>
          <TableBody>{rows.map(c => {
            const p = c.parameter;
            const department = p?.department_id ? byId.get(p.department_id) : undefined;
            const duplicate = (counts.get(c.parameter_id) ?? 0) > 1;
            const referenceOnly = c.method?.description?.startsWith('Setup reference only.');
            const status = [
              duplicate ? 'Conflicting configurations' : '',
              !p || !c.method || !department ? 'Missing explicit link' : '',
              department && !department.is_active ? 'Inactive department' : '',
              referenceOnly ? 'Reference method only' : '',
            ].filter(Boolean).join('; ');
            return <TableRow key={c.id}>
              <TableCell>{p?.name ?? 'Parameter unavailable'}</TableCell>
              <TableCell>{department?.name ?? (p?.department_id ? 'Department unavailable' : 'Not explicitly assigned')}</TableCell>
              <TableCell>{c.method ? `${c.method.code} — ${c.method.name}` : 'Method unavailable'}</TableCell>
              <TableCell>{c.canonical_unit}</TableCell>
              <TableCell>{status || 'Linked'}</TableCell>
            </TableRow>;
          })}</TableBody>
        </Table>}
    </CardContent>
  </Card>;
}
