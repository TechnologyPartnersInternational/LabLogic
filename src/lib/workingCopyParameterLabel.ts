/** Keep derived and measured values in distinct working-copy matrix columns.
 * All exporters key columns by abbreviation. This is a display identity only;
 * it neither changes the parameter catalogue nor authorizes certificate issue.
 */
export function workingCopyParameterLabel(abbreviation: string, isCalculated: boolean): string {
  const label = abbreviation.trim();
  if (!label) throw new Error('Missing parameter abbreviation in working copy');
  return isCalculated ? `${label} (calculated)` : label;
}
