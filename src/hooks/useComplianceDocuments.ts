import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { toast } from 'sonner';
import { differenceInDays, parseISO } from 'date-fns';
import { useOrganization } from '@/hooks/useOrganization';
import { fileExtension } from '@/lib/uploadLimits';

export const COMPLIANCE_BUCKET = 'compliance-documents';

export interface ComplianceDocument {
  id: string;
  document_type: string;
  name: string;
  description: string | null;
  issuing_authority: string | null;
  document_number: string | null;
  issue_date: string;
  expiry_date: string;
  status: string;
  reminder_days: number;
  file_url: string | null;
  notes: string | null;
  created_by: string | null;
  created_at: string;
  updated_at: string;
}

export type ComplianceDocumentInsert = Omit<ComplianceDocument, 'id' | 'created_at' | 'updated_at' | 'status' | 'file_url' | 'created_by'>;

const documentTypeLabels: Record<string, string> = {
  calibration_certificate: 'Calibration Certificate',
  regulatory_permit: 'Regulatory Permit',
  accreditation: 'Accreditation',
  license: 'License',
  other: 'Other',
};

export function getDocumentTypeLabel(type: string): string {
  return documentTypeLabels[type] || type;
}

export function calculateStatus(expiryDate: string, reminderDays: number): 'active' | 'expiring_soon' | 'expired' {
  const today = new Date();
  const expiry = parseISO(expiryDate);
  const daysUntilExpiry = differenceInDays(expiry, today);

  if (daysUntilExpiry < 0) return 'expired';
  if (daysUntilExpiry <= reminderDays) return 'expiring_soon';
  return 'active';
}

export function useComplianceDocuments() {
  return useQuery({
    queryKey: ['compliance-documents'],
    queryFn: async (): Promise<ComplianceDocument[]> => {
      const { data, error } = await supabase
        .from('compliance_documents')
        .select('*')
        .order('expiry_date', { ascending: true });

      if (error) {
        console.error('Error fetching compliance documents:', error);
        throw error;
      }

      // Calculate computed status for each document
      return (data || []).map(doc => ({
        ...doc,
        reminder_days: doc.reminder_days ?? 30,
        status: calculateStatus(doc.expiry_date, doc.reminder_days ?? 30),
      }));
    },
  });
}

export function isFullUrl(fileUrl: string): boolean {
  return /^https?:\/\//i.test(fileUrl);
}

export async function openComplianceFile(fileUrl: string): Promise<void> {
  if (isFullUrl(fileUrl)) {
    window.open(fileUrl, '_blank', 'noopener,noreferrer');
    return;
  }
  const tab = window.open('about:blank', '_blank');
  const { data, error } = await supabase.storage.from(COMPLIANCE_BUCKET).createSignedUrl(fileUrl, 300);
  if (error || !data?.signedUrl) {
    tab?.close();
    toast.error('Could not open the file. You may not have access to it.');
    return;
  }
  if (tab) {
    tab.opener = null;
    tab.location.href = data.signedUrl;
  } else {
    window.location.assign(data.signedUrl);
  }
}

export function useAddComplianceDocument() {
  const queryClient = useQueryClient();
  const { organization } = useOrganization();

  return useMutation({
    mutationFn: async ({ document, file }: { document: ComplianceDocumentInsert; file?: File | null }) => {
      const orgId = organization?.id;
      if (!orgId) throw new Error('Your account is not linked to a laboratory.');
      const { data: userData } = await supabase.auth.getUser();

      let filePath: string | null = null;
      if (file) {
        filePath = `${orgId}/${crypto.randomUUID()}.${fileExtension(file.name)}`;
        const { error: uploadError } = await supabase.storage
          .from(COMPLIANCE_BUCKET)
          .upload(filePath, file, { contentType: file.type });
        if (uploadError) throw new Error(`The file could not be uploaded: ${uploadError.message}`);
      }

      const { error } = await supabase
        .from('compliance_documents')
        .insert({
          ...document,
          file_url: filePath,
          organization_id: orgId,
          created_by: userData.user?.id,
        });

      if (error) {
        if (filePath) await supabase.storage.from(COMPLIANCE_BUCKET).remove([filePath]);
        throw error;
      }
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['compliance-documents'] });
      toast.success('Document added successfully');
    },
    onError: (error) => {
      console.error('Error adding compliance document:', error);
      toast.error(`Failed to add document. ${error.message}`);
    },
  });
}

export function useUpdateComplianceDocument() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: async ({ id, updates }: { id: string; updates: Partial<ComplianceDocument> }) => {
      const { error } = await supabase
        .from('compliance_documents')
        .update(updates)
        .eq('id', id);

      if (error) throw error;
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['compliance-documents'] });
      toast.success('Document updated successfully');
    },
    onError: (error) => {
      console.error('Error updating compliance document:', error);
      toast.error('Failed to update document');
    },
  });
}

export function useDeleteComplianceDocument() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: async (document: Pick<ComplianceDocument, 'id' | 'file_url'>) => {
      const { error } = await supabase
        .from('compliance_documents')
        .delete()
        .eq('id', document.id);

      if (error) throw error;

      if (document.file_url && !isFullUrl(document.file_url)) {
        await supabase.storage.from(COMPLIANCE_BUCKET).remove([document.file_url]);
      }
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['compliance-documents'] });
      toast.success('Document deleted');
    },
    onError: (error) => {
      console.error('Error deleting compliance document:', error);
      toast.error('Failed to delete document');
    },
  });
}
