import { providerErrorMessage } from '@/lib/errorMessage';
import { newPasswordError } from '@/lib/newPasswordPolicy';
import { useState } from 'react';
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from '@/hooks/useAuth';
import { toast } from 'sonner';

export interface Profile {
  id: string;
  email: string;
  full_name: string | null;
  avatar_url: string | null;
  created_at: string;
  updated_at: string;
}

export interface UserRole {
  id: string;
  role: string;
  lab_section: string | null;
  department_id: string | null;
  created_at: string;
}

export function useProfile() {
  const { user } = useAuth();
  const queryClient = useQueryClient();
  const [uploading, setUploading] = useState(false);

  const { data: profile, isLoading: profileLoading } = useQuery({
    queryKey: ['profile', user?.id],
    queryFn: async () => {
      if (!user?.id) return null;
      
      const { data, error } = await supabase
        .from('profiles')
        .select('*')
        .eq('id', user.id)
        .single();
      
      if (error) throw error;
      return data as Profile;
    },
    enabled: !!user?.id,
  });

  const { data: roles, isLoading: rolesLoading } = useQuery({
    queryKey: ['userRoles', user?.id],
    queryFn: async () => {
      if (!user?.id) return [];
      
      const { data, error } = await supabase
        .from('user_roles')
        .select('id, role, lab_section, department_id, created_at')
        .eq('user_id', user.id);
      
      if (error) throw error;
      return data as UserRole[];
    },
    enabled: !!user?.id,
  });

  const updateProfile = useMutation({
    mutationFn: async (updates: Partial<Pick<Profile, 'full_name' | 'avatar_url'>>) => {
      if (!user?.id) throw new Error('Not authenticated');
      
      const { error } = await supabase
        .from('profiles')
        .update(updates)
        .eq('id', user.id);
      
      if (error) throw error;
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['profile', user?.id] });
      toast.success('Profile updated successfully');
    },
    onError: (error) => {
      toast.error(providerErrorMessage(error, 'Profile could not be updated. Check your session and try again.'));
    },
  });

  const uploadAvatar = async (file: File): Promise<string | null> => {
    if (!user?.id) return null;
    
    setUploading(true);
    try {
      const fileExt = file.name.split('.').pop();
      const fileName = `${user.id}/avatar.${fileExt}`;
      
      await supabase.storage
        .from('avatars')
        .remove([fileName]);
      
      const { error: uploadError } = await supabase.storage
        .from('avatars')
        .upload(fileName, file, { upsert: true });
      
      if (uploadError) throw uploadError;
      
      const { data: { publicUrl } } = supabase.storage
        .from('avatars')
        .getPublicUrl(fileName);
      
      await updateProfile.mutateAsync({ avatar_url: publicUrl });
      
      return publicUrl;
    } catch (error) {
      toast.error(providerErrorMessage(error, 'Avatar could not be uploaded. Check the file and your connection.'));
      return null;
    } finally {
      setUploading(false);
    }
  };

  const removeAvatar = async () => {
    if (!user?.id || !profile?.avatar_url) return;
    
    setUploading(true);
    try {
      const urlParts = profile.avatar_url.split('/avatars/');
      if (urlParts.length > 1) {
        await supabase.storage
          .from('avatars')
          .remove([urlParts[1]]);
      }
      
      await updateProfile.mutateAsync({ avatar_url: null });
    } catch (error) {
      toast.error(providerErrorMessage(error, 'Avatar could not be removed. Refresh your profile and try again.'));
    } finally {
      setUploading(false);
    }
  };

  const requirePasswordActor = async () => {
    const { data, error } = await supabase.auth.getSession();
    if (error) throw error;
    if (!user?.id || data.session?.user.id !== user.id) {
      throw new Error('Sign in again to change your password.');
    }
    return user.id;
  };

  const requestPasswordVerification = async () => {
    await requirePasswordActor();
    const { error } = await supabase.auth.reauthenticate();
    if (error) throw error;
  };

  const updatePassword = async (newPassword: string, nonce?: string) => {
    const validationError = newPasswordError(newPassword);
    if (validationError) throw new Error(validationError);
    const actor = await requirePasswordActor();
    const { data, error } = await supabase.auth.updateUser({
      password: newPassword,
      ...(nonce ? { nonce } : {}),
    });
    if (error) throw error;
    if (data.user?.id !== actor) throw new Error('Password change could not be confirmed.');
    toast.success('Password updated successfully');
  };

  return {
    profile,
    roles,
    isLoading: profileLoading || rolesLoading,
    uploading,
    updateProfile: updateProfile.mutate,
    uploadAvatar,
    removeAvatar,
    updatePassword,
    requestPasswordVerification,
    isUpdating: updateProfile.isPending,
  };
}
