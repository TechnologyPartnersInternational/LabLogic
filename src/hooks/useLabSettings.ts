import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { toast } from 'sonner';
import { useAuth } from '@/hooks/useAuth';
import { analyticalReadScope } from '@/lib/analyticalReadScope';
import { isCertificateLogo } from '../../supabase/functions/_shared/certificateLogo';

import { DEFAULT_PROJECT_NUMBER_FORMAT, isProjectNumberFormat } from '@/lib/projectNumbering';

export interface LabSettings {
  project_number_format?: string;
  lab_name: string;
  lab_short_name: string;
  lab_address: string;
  lab_phone: string;
  lab_email: string;
  lab_accreditation: string;
  lab_tagline: string;
  lab_type: string;
  lab_manager_name?: string;
  lab_qa_contact_name?: string;
  lab_certificate_logo_rgb?: string;
}

const defaultSettings: LabSettings = {
  project_number_format: DEFAULT_PROJECT_NUMBER_FORMAT,
  lab_name: '', lab_short_name: '', lab_address: '', lab_phone: '',
  lab_email: '', lab_accreditation: '', lab_tagline: '', lab_type: '',
  lab_manager_name: '', lab_qa_contact_name: '', lab_certificate_logo_rgb: undefined,
};

export function useLabSettings() {
  const { user, profile, roles, loading } = useAuth();
  const scope = analyticalReadScope(user?.id, profile, roles, loading);
  const orgId = scope.orgId;
  return useQuery({
    queryKey: ['lab-settings', ...scope.key],
    enabled: scope.enabled,
    queryFn: async (): Promise<LabSettings> => {
      if (!orgId || !user?.id) throw new Error('Laboratory session required');
      const [rows, org] = await Promise.all([
        supabase.from('lab_settings').select('setting_key, setting_value')
          .eq('organization_id', orgId).in('setting_key', Object.keys(defaultSettings)),
        supabase.from('organizations').select('id,name,accreditation').eq('id', orgId).single(),
      ]);
      if (rows.error || !rows.data || org.error || org.data?.id !== orgId || !org.data.name.trim())
        throw new Error('Laboratory settings unavailable');
      const settings = { ...defaultSettings };
      rows.data.forEach(row => {
        if (Object.prototype.hasOwnProperty.call(settings, row.setting_key))
          (settings as unknown as Record<string, string>)[row.setting_key] = row.setting_value;
      });
      // Never present a legacy shared-default name as a different laboratory.
      settings.lab_name = org.data.name;
      settings.lab_accreditation = org.data.accreditation ?? settings.lab_accreditation;
      return settings;
    },
    staleTime: 5 * 60 * 1000,
  });
}

export function useUpdateLabSetting() {
  const queryClient = useQueryClient();
  const { user, profile, roles, loading, isAdmin } = useAuth();
  const scope = analyticalReadScope(user?.id, profile, roles, loading);
  return useMutation({
    mutationFn: async ({ key, value }: { key: string; value: string }) => {
      if (!scope.orgId || !user?.id || !isAdmin || !Object.prototype.hasOwnProperty.call(defaultSettings,key))
        throw new Error('Current laboratory administrator required');
      const saved=value.trim();
      if ((key==='lab_certificate_logo_rgb' ? value!=='' && !isCertificateLogo(value) : value.length>2000)
          || (key==='lab_name' && !saved) || (key==='project_number_format' && !isProjectNumberFormat(saved))) throw new Error('Invalid laboratory setting');
      const { data, error } = await supabase.rpc('save_lab_setting_for_actor',{
        _expected_actor:user.id,_expected_lab:scope.orgId,_key:key,_value:value,
      });
      if (error || data!==saved) throw new Error('Laboratory setting not confirmed');
    },
    onSuccess: async () => {
      await Promise.all([
        queryClient.invalidateQueries({ queryKey: ['lab-settings'] }),
        queryClient.invalidateQueries({ queryKey: ['organization'] }),
      ]);
      toast.success('Setting updated successfully');
    },
    onError: () => {
      toast.error('Setting could not be confirmed. Refresh the laboratory settings before retrying.');
    },
  });
}

export const useUpsertLabSetting = useUpdateLabSetting;
