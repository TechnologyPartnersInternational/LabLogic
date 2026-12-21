import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { useCommercialScope, requireCommercialIdentity } from '@/hooks/useCommercialScope';
import { useAuth } from '@/hooks/useAuth';
import { toast } from 'sonner';

export type MatrixDepthsConfig = Record<string, string[]>;

function checkedConfig(value: unknown): MatrixDepthsConfig {
  if (!value || typeof value !== 'object' || Array.isArray(value) ||
      Object.entries(value).some(([key, depths]) =>
        !key || ['__proto__','constructor','prototype'].includes(key) ||
        !Array.isArray(depths) || depths.some(depth => typeof depth !== 'string'))) {
    throw new Error('Matrix depth configuration has an invalid format');
  }
  return value as MatrixDepthsConfig;
}

export function useMatrixDepths() {
  const scope = useCommercialScope();
  const { isAdmin } = useAuth();
  const queryClient = useQueryClient();
  const key = ['matrix-depths-config', ...scope.key];

  const query = useQuery({
    queryKey: key,
    queryFn: async () => {
      const { orgId } = await requireCommercialIdentity(scope);
      const { data, error } = await supabase.from('lab_settings')
        .select('id,setting_value,updated_at,organization_id')
        .eq('organization_id', orgId).eq('setting_key', 'matrix_depths').maybeSingle();
      if (error) throw error;
      await requireCommercialIdentity(scope);
      if (!data) return { id: null, updatedAt: null, config: {} as MatrixDepthsConfig };
      if (data.organization_id !== orgId || !data.id || !data.updated_at)
        throw new Error('Matrix depth configuration identity could not be verified');
      // Malformed stored JSON is an error, not an empty configuration that an
      // administrator could accidentally save over existing settings.
      return { id: data.id, updatedAt: data.updated_at, config: checkedConfig(JSON.parse(data.setting_value)) };
    },
    enabled: scope.enabled,
  });

  // Tie the editor's draft to the exact actor, tenant and observed row version.
  // A background refetch must not silently rebase an older draft onto a new row.
  const revision = query.data ? JSON.stringify([scope.key, query.data.id, query.data.updatedAt]) : null;
  const updateMutation = useMutation({
    mutationFn: async ({ config: newConfig, expectedRevision }: { config: MatrixDepthsConfig; expectedRevision: string | null }) => {
      if (!isAdmin || !query.data || query.isError || query.isFetching || !revision || expectedRevision !== revision)
        throw new Error('Verified administrator and current depth configuration required');
      const { orgId } = await requireCommercialIdentity(scope);
      const baseline = query.data;
      const configString = JSON.stringify(checkedConfig(newConfig));
      // A changed or missing baseline must fail without overwriting another
      // administrator's newer configuration. RLS remains in force.
      if (baseline.id && baseline.updatedAt) {
        const { data, error } = await supabase.from('lab_settings')
          .update({ setting_value: configString, updated_at: new Date().toISOString() })
          .eq('organization_id', orgId).eq('setting_key', 'matrix_depths')
          .eq('id', baseline.id).eq('updated_at', baseline.updatedAt)
          .select('id').single();
        if (error || data?.id !== baseline.id) throw new Error('Matrix depth update not confirmed');
      } else if (baseline.id === null && baseline.updatedAt === null) {
        const { data, error } = await supabase.from('lab_settings')
          .insert({ organization_id: orgId, setting_key: 'matrix_depths', setting_value: configString,
            description: 'Configured depth options for different matrix types' })
          .select('id').single();
        if (error || !data?.id) throw new Error('Matrix depth creation not confirmed');
      } else {
        throw new Error('Matrix depth configuration identity could not be verified');
      }
      await requireCommercialIdentity(scope);
    },
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: key });
      toast.success('Matrix depths configuration saved');
    },
    onError: () => {
      toast.error('Matrix depth save could not be confirmed. Refresh the configuration and compare the saved options before retrying.');
    },
  });

  return { ...query, data: query.data?.config, revision, updateConfig: updateMutation };
}
