/** Both dashboard and Reports use the same server-derived project classification. */
export function partitionReleaseProjects<T extends {isReadyForRelease: boolean; isFullyReleased: boolean}>(projects: readonly T[] | undefined) {
  if (!projects) return undefined;
  const all = projects.filter(project => !project.isFullyReleased);
  const ready = all.filter(project => project.isReadyForRelease);
  const pending = all.filter(project => !project.isReadyForRelease);
  return {all, ready, pending};
}
