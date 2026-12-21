import { MetricStrip } from '@/components/workspace/Workspace';
import { MatrixTestCoverage } from '@/components/config/MatrixTestCoverage';
import { useState, useEffect } from 'react';
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs';
import { Loader2, Plus, X, Save } from 'lucide-react';
import { useMatrixDepths, MatrixDepthsConfig } from '@/hooks/useMatrixDepths';
import { matrixCodePattern } from '@/constants/matrices';
import { useMatrixRegistry } from '@/hooks/useMatrixRegistry';
import { useAuth } from '@/hooks/useAuth';
import { toast } from 'sonner';
import { providerErrorMessage } from '@/lib/errorMessage';
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from '@/components/ui/dialog';

export default function MatrixConfig() {
  const registry=useMatrixRegistry();
  const {matrices,defaultMatrix}=registry;
  const {isAdmin}=useAuth();
  const [newMatrixOpen,setNewMatrixOpen]=useState(false);
  const { data: matrixDepths, revision, isLoading, isError, isFetching, updateConfig } = useMatrixDepths();
  const [config, setConfig] = useState<MatrixDepthsConfig>({});
  const [draftRevision, setDraftRevision] = useState<string | null>(null);
  const [newDepthName, setNewDepthName] = useState('');
  const [activeTab, setActiveTab] = useState<string>(defaultMatrix);

  useEffect(()=>{setConfig(matrixDepths??{});setDraftRevision(revision);},[matrixDepths,revision]);
  useEffect(()=>{if(!matrices.some(m=>m.value===activeTab))setActiveTab(defaultMatrix);},[activeTab,defaultMatrix,matrices]);

  const handleAddDepth = (matrix: string) => {
    const trimmedVal = newDepthName.trim();
    if (!trimmedVal) return;

    setConfig((prev) => {
      const currentList = prev[matrix] || [];
      if (!currentList.includes(trimmedVal)) {
        return {
          ...prev,
          [matrix]: [...currentList, trimmedVal],
        };
      }
      return prev;
    });
    setNewDepthName('');
  };

  const handleRemoveDepth = (matrix: string, oldDepth: string) => {
    setConfig((prev) => {
      const currentList = prev[matrix] || [];
      return {
        ...prev,
        [matrix]: currentList.filter((d) => d !== oldDepth),
      };
    });
  };

  const handleSave = async () => {
    if (!isAdmin || isFetching || updateConfig.isPending || !revision || draftRevision !== revision) return;
    // Removing an existing depth changes future sample registration. Draft-only
    // edits do not remove a saved option, and historical sample depths are retained.
    const removed = Object.entries(matrixDepths ?? {}).flatMap(([matrix, depths]) =>
      depths.filter(depth => !config[matrix]?.includes(depth))
        .map(depth => registry.label(matrix) + ': ' + depth)
    );
    if (removed.length > 0 && !window.confirm(
      'Remove ' + removed.length + ' saved depth option(s) from future sample registration? Existing samples retain their recorded depth. Save these changes?'
    )) return;
    try { await updateConfig.mutateAsync({ config, expectedRevision: draftRevision }); } catch { /* Hook reports the safe error; retain the draft for inspection. */ }
  };

  if (registry.error) return <p role="alert" className="text-destructive">Matrix registry unavailable. <Button variant="link" onClick={()=>registry.refresh()}>Retry</Button></p>;
  if (isError) return <p role="alert" className="text-destructive">Matrix depth configuration is unavailable. Reload before editing.</p>;
  if (isLoading || !registry.ready) {
    return (
      <div className="flex items-center justify-center p-8">
        <Loader2 className="w-8 h-8 animate-spin text-muted-foreground" />
      </div>
    );
  }

  return (
    <div className="lab-workspace">
      <div className="flex flex-wrap gap-3 items-center justify-between">
        <div>
          <h1 className="text-2xl font-bold tracking-tight">Matrix Registry</h1>
          <p className="text-muted-foreground">
            Manage laboratory matrices and optional depth values for sample registration.
          </p>
        </div>
        <div className="flex flex-wrap gap-2">{isAdmin && <Button variant="outline" onClick={()=>setNewMatrixOpen(true)}><Plus className="w-4 h-4 mr-2"/>Add Matrix</Button>}<Button onClick={handleSave} disabled={!isAdmin || isFetching || updateConfig.isPending || !revision || draftRevision !== revision}>
          {updateConfig.isPending ? (
            <Loader2 className="w-4 h-4 mr-2 animate-spin" />
          ) : (
            <Save className="w-4 h-4 mr-2" />
          )}
          Save Changes
        </Button></div>
      </div>

      {newMatrixOpen && <CreateMatrixDialog onClose={()=>setNewMatrixOpen(false)} onCreated={code=>setActiveTab(code)}/>}
      <MetricStrip label="Matrix depth options (including unsaved edits)" metrics={[
        {label:'Matrix types', value:matrices.length},
        {label:'Matrix types with depths', value:matrices.filter(m=>config[m.value]?.length).length},
        {label:'Depth options', value:matrices.reduce((sum,m)=>sum+(config[m.value]?.length ?? 0),0)},
      ]}/>
      {activeTab && matrices.some(m => m.value === activeTab) && <MatrixTestCoverage matrix={activeTab} label={registry.label(activeTab)} />}
      <Card className="shadow-none">
        <CardHeader>
          <CardTitle>Depth Options by Matrix Type</CardTitle>
          <CardDescription>
            These depth options will be presented as checkboxes when an analyst is registering samples.
          </CardDescription>
        </CardHeader>
        <CardContent>
          <Tabs value={activeTab} onValueChange={setActiveTab} className="w-full">
            <TabsList className="workspace-tabs flex w-full mb-3 overflow-x-auto justify-start">
              {matrices.map((m) => (
                <TabsTrigger key={m.value} value={m.value} className="shrink-0">
                  {m.label}
                </TabsTrigger>
              ))}
            </TabsList>
            {matrices.map((m) => (
              <TabsContent key={m.value} value={m.value}>
                <div className="space-y-4">
                  <div className="flex gap-2 max-w-sm">
                    <Input
                      placeholder={`Add new depth for ${m.label} (e.g. Top)`}
                      value={newDepthName}
                      onChange={(e) => setNewDepthName(e.target.value)}
                      onKeyDown={(e) => {
                        if (e.key === 'Enter') handleAddDepth(m.value);
                      }}
                    />
                    <Button type="button" onClick={() => handleAddDepth(m.value)} variant="secondary">
                      <Plus className="w-4 h-4" />
                    </Button>
                  </div>

                  <div className="space-y-2 mt-4">
                    <Label className="text-sm font-medium text-muted-foreground">Configured Depths ({config[m.value]?.length || 0})</Label>
                    {!config[m.value] || config[m.value].length === 0 ? (
                      <div className="p-4 border border-dashed rounded-md text-center text-sm text-muted-foreground bg-muted/20">
                        No depths configured for this matrix. Analysts will only see a custom input format.
                      </div>
                    ) : (
                      <div className="grid grid-cols-1 sm:grid-cols-2 md:grid-cols-3 lg:grid-cols-4 gap-2">
                        {config[m.value].map((depth) => (
                          <div
                            key={depth}
                            className="flex items-center justify-between p-2 pl-3 border rounded-md bg-background group"
                          >
                            <span className="text-sm font-medium">{depth}</span>
                            <Button
                              type="button"
                              variant="ghost"
                              size="icon"
                              className="h-6 w-6 opacity-50 group-hover:opacity-100 text-destructive hover:text-destructive hover:bg-destructive/10"
                              aria-label={'Remove depth ' + depth}
                              onClick={() => handleRemoveDepth(m.value, depth)}
                            >
                              <X className="w-3 h-3" />
                            </Button>
                          </div>
                        ))}
                      </div>
                    )}
                  </div>
                </div>
              </TabsContent>
            ))}
          </Tabs>
        </CardContent>
      </Card>
    </div>
  );
}

function CreateMatrixDialog({onClose,onCreated}:{onClose:()=>void;onCreated:(code:string)=>void}){
  const registry=useMatrixRegistry();
  const [label,setLabel]=useState('');
  const [code,setCode]=useState('');
  const [saving,setSaving]=useState(false);
  const changeLabel=(value:string)=>{setLabel(value);setCode(value.toLowerCase().replace(/[^a-z0-9]+/g,'_').replace(/^_+|_+$/g,'').slice(0,64));};
  const save=async()=>{
    if(saving||!registry.ready||!matrixCodePattern.test(code)||label.trim().length<2)return;
    setSaving(true);
    try{const added=await registry.create(code,label);onCreated(added);toast.success('Matrix added to this laboratory.');onClose();}
    catch(e){toast.error(providerErrorMessage(e,'Matrix creation could not be confirmed. Refresh the registry and check the unique code before retrying.'));}
    finally{setSaving(false);}
  };
  return <Dialog open onOpenChange={open=>{if(!open&&!saving)onClose();}}><DialogContent>
    <DialogHeader><DialogTitle>Add laboratory matrix</DialogTitle><DialogDescription>New matrices are private to your laboratory. The unique code is permanent so historical samples and results remain traceable.</DialogDescription></DialogHeader>
    <div className="space-y-2"><Label htmlFor="matrix-label">Matrix name</Label><Input id="matrix-label" value={label} maxLength={100} onChange={e=>changeLabel(e.target.value)} placeholder="e.g. Hydraulic Fluid"/><Label htmlFor="matrix-code">Matrix code</Label><Input id="matrix-code" value={code} maxLength={64} onChange={e=>setCode(e.target.value)} placeholder="hydraulic_fluid"/></div>
    <div className="flex justify-end gap-2"><Button variant="outline" disabled={saving} onClick={onClose}>Cancel</Button><Button disabled={saving||!registry.ready||label.trim().length<2||!matrixCodePattern.test(code)||['all','custom','water'].includes(code)} onClick={()=>void save()}>{saving?'Creating…':'Create matrix'}</Button></div>
  </DialogContent></Dialog>;
}
