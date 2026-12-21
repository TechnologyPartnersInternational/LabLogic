import { useState } from 'react';
import { useAuth } from '@/hooks/useAuth';
import { analyticalReadScope } from '@/lib/analyticalReadScope';
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { Separator } from '@/components/ui/separator';
import { Building2, Save, Loader2, Pencil, X, Phone, Mail, MapPin } from 'lucide-react';
import { useLabSettings, useUpdateLabSetting } from '@/hooks/useLabSettings';
import { DEFAULT_PROJECT_NUMBER_FORMAT, isProjectNumberFormat } from '@/lib/projectNumbering';
import { LabCertificateLogo } from './LabCertificateLogo';

export function LabSettingsCard() {
  const { user,profile,roles,loading,isAdmin }=useAuth();
  const scope=analyticalReadScope(user?.id,profile,roles,loading);
  if(!scope.enabled || !isAdmin)return null;
  return <LabSettingsSession key={JSON.stringify(scope.key)}/>;
}

function LabSettingsSession() {
  const { data: settings, isLoading, isError, isFetching, refetch } = useLabSettings();
  const updateSetting = useUpdateLabSetting();
  const [editingField, setEditingField] = useState<string | null>(null);
  const [editValue, setEditValue] = useState('');

  const handleStartEdit = (key: string, currentValue: string) => {
    setEditingField(key);
    setEditValue(currentValue);
  };

  const handleSave = () => {
    if (!editingField || updateSetting.isPending || isFetching || isError || !settings || editValue.length>2000 || (editingField==='lab_name'&&!editValue.trim()) || (editingField==='project_number_format'&&!isProjectNumberFormat(editValue.trim()))) return;
    
    updateSetting.mutate(
      { key: editingField, value: editValue },
      {
        onSuccess: () => {
          setEditingField(null);
          setEditValue('');
        },
      }
    );
  };

  const handleCancel = () => {
    setEditingField(null);
    setEditValue('');
  };

  const renderField = (key: string, label: string, currentValue: string, icon?: React.ReactNode) => {
    const isEditing = editingField === key;

    return (
      <div className="flex items-center gap-3">
        {icon && <div className="text-muted-foreground">{icon}</div>}
        <div className="flex-1 min-w-0">
          <Label htmlFor={isEditing?'lab-setting-'+key:undefined} className="text-xs text-muted-foreground">{label}</Label>
          {isEditing ? (
            <div className="flex gap-2 mt-1">
              <Input
                id={'lab-setting-'+key}
                maxLength={2000}
                disabled={updateSetting.isPending}
                value={editValue}
                onChange={(e) => setEditValue(e.target.value)}
                className="flex-1 h-8"
                autoFocus
              />
              <Button
                size="sm"
                className="h-8"
                aria-label={'Save '+label}
                onClick={handleSave}
                disabled={updateSetting.isPending||isFetching||isError||(key==='lab_name'&&!editValue.trim())||(key==='project_number_format'&&!isProjectNumberFormat(editValue.trim()))}
              >
                {updateSetting.isPending ? (
                  <Loader2 className="w-3 h-3 animate-spin" />
                ) : (
                  <Save className="w-3 h-3" />
                )}
              </Button>
              <Button
                size="sm"
                variant="ghost"
                className="h-8"
                aria-label={'Cancel '+label}
                disabled={updateSetting.isPending}
                onClick={handleCancel}
              >
                <X className="w-3 h-3" />
              </Button>
            </div>
          ) : (
            <div className="flex items-center gap-2 group">
              <span className="text-sm">
                {currentValue || <span className="text-muted-foreground italic">Not set</span>}
              </span>
              <Button
                size="sm"
                variant="ghost"
                className="h-6 w-6 p-0 text-muted-foreground hover:text-foreground"
                aria-label={'Edit '+label}
                disabled={updateSetting.isPending||isFetching||!!editingField}
                onClick={() => handleStartEdit(key, currentValue)}
              >
                <Pencil className="w-3 h-3" />
              </Button>
            </div>
          )}
        </div>
      </div>
    );
  };

  if (isError || (!isLoading && !settings)) {
    return <Card><CardHeader><CardTitle>Laboratory Settings</CardTitle></CardHeader><CardContent><p role="alert">Laboratory settings unavailable. Refresh before editing.</p><Button variant="outline" disabled={isFetching} onClick={()=>void refetch()}>Refresh</Button></CardContent></Card>;
  }

  if (isLoading) {
    return (
      <Card>
        <CardHeader>
          <CardTitle className="flex items-center gap-2">
            <Building2 className="w-5 h-5" />
            Laboratory Settings
          </CardTitle>
        </CardHeader>
        <CardContent>
          <div className="flex items-center justify-center h-32">
            <Loader2 className="w-6 h-6 animate-spin text-muted-foreground" />
          </div>
        </CardContent>
      </Card>
    );
  }

  return (
    <Card>
      <CardHeader>
        <CardTitle className="flex items-center gap-2">
          <Building2 className="w-5 h-5" />
          Laboratory Settings
        </CardTitle>
        <CardDescription>
          Configure registered laboratory identity and recorded contact information. The laboratory name is used on new certificates; previously issued documents are unchanged.
        </CardDescription>
      </CardHeader>
      <CardContent className="space-y-6">
        {/* Identity Section */}
        <div className="space-y-4">
          <h3 className="text-sm font-semibold text-foreground">Identity</h3>
          <div className="grid gap-4 md:grid-cols-2">
            <div className="p-3 rounded-lg bg-muted/50 space-y-3">
              {renderField('lab_name', 'Laboratory Name', settings?.lab_name || '')}
            </div>
            <div className="p-3 rounded-lg bg-muted/50 space-y-3">
              {renderField('lab_short_name', 'Short Name', settings?.lab_short_name || '')}
            </div>
          </div>
          <div className="grid gap-4 md:grid-cols-2">
            <div className="p-3 rounded-lg bg-muted/50 space-y-3">
              {renderField('lab_tagline', 'Tagline', settings?.lab_tagline || '')}
            </div>
            <div className="p-3 rounded-lg bg-muted/50 space-y-3">
              {renderField('lab_accreditation', 'Accreditation', settings?.lab_accreditation || '')}
            </div>
          </div>
        </div>

        <div className="space-y-2">
          <h3 className="text-sm font-semibold text-foreground">Project numbering</h3>
          <p className="text-xs text-muted-foreground">Use {'{YYYY}'} for the UTC year and {'{SEQ:4}'} for the sequence (3–8 minimum digits). Letters, numbers, hyphens, underscores, dots and slashes may surround the tokens. Existing references remain unchanged.</p>
          {renderField('project_number_format', 'Project number format', settings?.project_number_format ?? DEFAULT_PROJECT_NUMBER_FORMAT)}
          {editingField==='project_number_format'&&!isProjectNumberFormat(editValue.trim())&&<p role="alert" className="text-xs text-destructive">Enter a valid format, for example {'LAB/{YYYY}/{SEQ:3}'}.</p>}
        </div>
        <Separator />

        <LabCertificateLogo value={settings?.lab_certificate_logo_rgb ?? ''}
          disabled={updateSetting.isPending || isFetching || !!editingField}
          save={value => updateSetting.mutateAsync({key:'lab_certificate_logo_rgb',value})}/>
        <Separator />

        <div className="space-y-4">
          <h3 className="text-sm font-semibold text-foreground">Recorded laboratory contacts</h3>
          <p className="text-xs text-muted-foreground">Informational designations only. These names do not grant permissions or authorize or sign a certificate.</p>
          <div className="grid gap-4 md:grid-cols-2">
            <div className="p-3 rounded-lg bg-muted/50">
              {renderField('lab_manager_name', 'Laboratory Manager', settings?.lab_manager_name || '')}
            </div>
            <div className="p-3 rounded-lg bg-muted/50">
              {renderField('lab_qa_contact_name', 'QA Contact', settings?.lab_qa_contact_name || '')}
            </div>
          </div>
        </div>
        <Separator />

        {/* Contact Information Section */}
        <div className="space-y-4">
          <h3 className="text-sm font-semibold text-foreground">Contact Information</h3>
          <div className="p-3 rounded-lg bg-muted/50 space-y-4">
            {renderField('lab_address', 'Address', settings?.lab_address || '', <MapPin className="w-4 h-4" />)}
            <Separator className="my-2" />
            <div className="grid gap-4 md:grid-cols-2">
              <div>
                {renderField('lab_phone', 'Phone', settings?.lab_phone || '', <Phone className="w-4 h-4" />)}
              </div>
              <div>
                {renderField('lab_email', 'Email', settings?.lab_email || '', <Mail className="w-4 h-4" />)}
              </div>
            </div>
          </div>
        </div>
      </CardContent>
    </Card>
  );
}
