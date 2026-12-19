/** Preserve prior selections and apply only an entirely resolved current-matrix package. */
export function mergePackageSelection(selected:readonly string[],ids:readonly string[],matrix:string,configs:readonly {id:string;matrix:string}[]):string[]|null {
  if(!matrix || !ids.length || new Set(ids).size!==ids.length || ids.some(id=>!configs.some(c=>c.id===id&&c.matrix===matrix)))return null;
  const result=[...new Set([...selected,...ids])];
  return result.length<=500?result:null;
}
