import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { toast } from 'sonner';
import { useAuth } from '@/hooks/useAuth';

export interface LabSettings {
  lab_name: string;
  lab_short_name: string;
  lab_address: string;
  lab_phone: string;
  lab_email: string;
  lab_accreditation: string;
  lab_tagline: string;
  lab_type: string;
}

const defaultSettings: LabSettings = {
  lab_name: '',
  lab_short_name: '',
  lab_address: '',
  lab_phone: '',
  lab_email: '',
  lab_accreditation: '',
  lab_tagline: '',
  lab_type: '',
};

export function useLabSettings() {
  const { user, profile } = useAuth();
  const orgId = profile?.id === user?.id ? profile?.organization_id : null;
  return useQuery({
    queryKey: ['lab-settings', orgId, user?.id],
    enabled: !!orgId && !!user?.id,
    queryFn: async (): Promise<LabSettings> => {
      if (!orgId || !user?.id) throw new Error('Laboratory session required');
      const { data, error } = await supabase
        .from('lab_settings')
        .select('setting_key, setting_value')
        .eq('organization_id', orgId)
        .in('setting_key', Object.keys(defaultSettings));

      if (error) throw error;

      const settings = { ...defaultSettings };
      data?.forEach((row) => {
        if (Object.prototype.hasOwnProperty.call(settings, row.setting_key)) {
          (settings as Record<string, string>)[row.setting_key] = row.setting_value;
        }
      });

      return settings;
    },
    staleTime: 5 * 60 * 1000, // Cache for 5 minutes
  });
}

export function useUpdateLabSetting() {
  const queryClient = useQueryClient();
  const { user, profile } = useAuth();
  const orgId = profile?.id === user?.id ? profile?.organization_id : null;

  return useMutation({
    mutationFn: async ({ key, value }: { key: string; value: string }) => {
      if (!orgId || !user?.id) throw new Error('Laboratory session required');
      const { error } = await supabase
        .from('lab_settings')
        .update({ setting_value: value })
        .eq('organization_id', orgId)
        .eq('setting_key', key)
        .select('id')
        .single();

      if (error) throw error;
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['lab-settings'] });
      toast.success('Setting updated successfully');
    },
    onError: (error) => {
      console.error('Error updating lab setting:', error);
      toast.error('Failed to update setting');
    },
  });
}

export function useUpsertLabSetting() {
  const queryClient = useQueryClient();
  const { user, profile } = useAuth();
  const orgId = profile?.id === user?.id ? profile?.organization_id : null;

  return useMutation({
    mutationFn: async ({ key, value }: { key: string; value: string }) => {
      if (!orgId || !user?.id) throw new Error('Laboratory session required');
      const { error } = await supabase
        .from('lab_settings')
        .upsert(
          { setting_key: key, setting_value: value, organization_id: orgId },
          { onConflict: 'organization_id,setting_key' }
        );

      if (error) throw error;
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['lab-settings'] });
    },
    onError: (error) => {
      console.error('Error upserting lab setting:', error);
      toast.error('Failed to save setting');
    },
  });
}
