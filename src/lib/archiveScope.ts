/** Validate scope; download the original server text to retain exact numeric literals. */
export function assertArchiveScope(text: string, actor: string, lab: string, project?: string): void {
  const value: unknown = JSON.parse(text);
  if (!value || typeof value !== 'object' || Array.isArray(value)) throw new Error('Invalid archive');
  const row = value as Record<string, unknown>;
  if (row.schema_version !== 1 || row.exported_by !== actor || row.organization_id !== lab ||
      row.archive_type !== (project ? 'released_project_records' : 'laboratory_operational_records'))
    throw new Error('Archive identity changed');
  if (project) {
    const p = row.project;
    if (!p || typeof p !== 'object' || Array.isArray(p) ||
        (p as Record<string, unknown>).id !== project ||
        (p as Record<string, unknown>).organization_id !== lab)
      throw new Error('Archive project changed');
  }
}
