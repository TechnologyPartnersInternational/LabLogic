function object(value:unknown):Record<string,unknown>{
  if(!value || typeof value!=='object' || Array.isArray(value)) throw new Error('Workspace receipt unavailable');
  return value as Record<string,unknown>;
}
export function verifyWorkspaceSetupReceipt(value:unknown,lab:string,pack:string,slugs:string[],settings:Record<string,string>):void{
  const result=object(value), saved=object(result.settings);
  const expected={...settings,lab_type:pack};
  const actualSlugs=result.department_slugs;
  if(result.lab_id!==lab || result.pack!==pack || !Array.isArray(actualSlugs) ||
     actualSlugs.length!==slugs.length || new Set(actualSlugs).size!==slugs.length ||
     !slugs.every(slug=>actualSlugs.includes(slug)) ||
     Object.keys(saved).length!==Object.keys(expected).length ||
     !Object.entries(expected).every(([key,entry])=>saved[key]===entry))
    throw new Error('Workspace configuration not confirmed');
}
