import { useState } from 'react';
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { Button } from '@/components/ui/button';
import { Badge } from '@/components/ui/badge';
import { Checkbox } from '@/components/ui/checkbox';
import { useMatrixRegistry } from '@/hooks/useMatrixRegistry';
import { toast } from 'sonner';
import { providerErrorMessage } from '@/lib/errorMessage';

export function StarterPacksDialog({onClose}:{onClose:()=>void}) {
  const registry=useMatrixRegistry();
  const [selected,setSelected]=useState<string[]>([]);
  const [pending,setPending]=useState(false);
  const install=async()=>{
    if(pending || !registry.ready || !selected.length)return;
    setPending(true);
    try{
      const result=await registry.install(selected);
      toast.success(`Catalogue updated: ${result.matrices} matrices, ${result.parameters} parameters, ${result.methods} methods and ${result.configurations} starter tests added.`);
      onClose();
    }catch(error){toast.error(providerErrorMessage(error,'Unable to confirm starter pack installation. Refresh the register before retrying.'));}
    finally{setPending(false);}
  };
  return <Dialog open onOpenChange={open=>{if(!open&&!pending)onClose();}}>
    <DialogContent className="max-w-2xl max-h-[90vh] overflow-y-auto">
      <DialogHeader><DialogTitle>Laboratory starter packs</DialogTitle><DialogDescription>Install one or more industry catalogues. Installed packs can be loaded again to restore missing definitions; existing laboratory settings and results are never overwritten.</DialogDescription></DialogHeader>
      <div className="grid gap-2">
        {registry.packs.map(pack=><label key={pack.id} className="flex gap-3 items-start border rounded-md p-3 hover:bg-muted/30 cursor-pointer">
          <Checkbox checked={selected.includes(pack.id)} disabled={pending} onCheckedChange={checked=>setSelected(previous=>checked===true?[...previous,pack.id]:previous.filter(p=>p!==pack.id))}/>
          <div className="flex-1 min-w-0"><div className="flex flex-wrap items-center gap-2"><span className="font-medium">{pack.name}</span>{pack.installed&&<Badge variant="secondary">Installed</Badge>}</div><p className="text-sm text-muted-foreground">{pack.description}</p><p className="text-xs text-muted-foreground mt-1">{pack.matrixCount} matrices · {pack.profileCount} reference tests</p></div>
        </label>)}
      </div>
      <p className="text-sm text-muted-foreground">Methods and units are references, not accreditation or approved laboratory limits. Configure each test before assigning it to samples. Environmental legacy starter tests are preserved.</p>
      <div className="flex justify-end gap-2"><Button variant="outline" disabled={pending} onClick={onClose}>Cancel</Button><Button disabled={!registry.ready||pending||!selected.length} onClick={()=>void install()}>{pending?'Installing…':`Load ${selected.length} selected pack(s)`}</Button></div>
    </DialogContent>
  </Dialog>;
}
