import { providerErrorMessage } from '@/lib/errorMessage';
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { toast } from 'sonner';
import { differenceInDays, parseISO } from 'date-fns';
import { useCommercialScope, requireCommercialIdentity } from '@/hooks/useCommercialScope';
import { useAuth } from '@/hooks/useAuth';
import { readReportPages } from '@/lib/reportIntegrity';
import { checkUpload, fileExtension } from '@/lib/uploadLimits';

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
  const scope = useCommercialScope();
  const { isAdmin, isLabSupervisor } = useAuth();
  const canRead = scope.enabled && (isAdmin || isLabSupervisor);
  return useQuery({
    queryKey: ['compliance-documents', ...scope.key, canRead],
    enabled: canRead,
    queryFn: async (): Promise<ComplianceDocument[]> => {
      if (!canRead) throw new Error('Laboratory compliance access required.');
      const { orgId } = await requireCommercialIdentity(scope);
      const data = await readReportPages((from, to) => supabase
        .from('compliance_documents')
        .select('*', { count: 'exact' })
        .eq('organization_id', orgId)
        .order('expiry_date', { ascending: true }).order('id').range(from, to));
      await requireCommercialIdentity(scope);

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
  let tab: Window | null = null;
  try {
    tab = window.open('about:blank', '_blank');
    if (tab) tab.opener = null;
    const { data, error } = await supabase.storage.from(COMPLIANCE_BUCKET).createSignedUrl(fileUrl, 300);
    if (error || !data?.signedUrl) throw new Error('Document access not confirmed');
    if (tab) tab.location.href = data.signedUrl;
    else window.location.assign(data.signedUrl);
  } catch {
    tab?.close();
    toast.error('Document could not be opened. Verify access and your connection, then retry.');
  }
}

export function useAddComplianceDocument() {
  const queryClient = useQueryClient();
  const scope = useCommercialScope();
  const { isAdmin } = useAuth();

  return useMutation({
    mutationFn: async ({ document, file }: { document: ComplianceDocumentInsert; file?: File | null }) => {
      if (!isAdmin) throw new Error('Laboratory administrator required.');
      const { orgId, userId } = await requireCommercialIdentity(scope);
      if (document.issue_date > document.expiry_date) throw new Error('Expiry date cannot precede issue date.');
      if (file) {
        const problem = checkUpload(file, 'complianceDocument');
        if (problem) throw new Error(problem);
      }

      let filePath: string | null = null;
      if (file) {
        filePath = `${orgId}/${crypto.randomUUID()}.${fileExtension(file.name)}`;
        const { error: uploadError } = await supabase.storage
          .from(COMPLIANCE_BUCKET)
          .upload(filePath, file, { contentType: file.type });
        if (uploadError) throw uploadError;
      }

      // Recheck after the upload: never attach a document under a switched session.
      await requireCommercialIdentity(scope);
      const { error } = await supabase
        .from('compliance_documents')
        .insert({
          ...document,
          file_url: filePath,
          organization_id: orgId,
          created_by: userId,
        });

      // Do not delete on an ambiguous insertion failure: the server may have
      // committed the record before the response was lost. Preserve the object.
      if (error) throw error;
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['compliance-documents'] });
      toast.success('Document added successfully');
    },
    onError: (error) => {
      console.error('Error adding compliance document:', error);
      toast.error(providerErrorMessage(error, 'Document could not be added. Check the issue and expiry dates, file type and size, and laboratory access. Refresh the list before retrying.'));
    },
  });
}

export function useUpdateComplianceDocument() {
  const queryClient = useQueryClient();
  const scope = useCommercialScope();
  const { isAdmin } = useAuth();

  return useMutation({
    mutationFn: async ({ id, updates }: { id: string; updates: Partial<ComplianceDocumentInsert> }) => {
      if (!isAdmin) throw new Error('Laboratory administrator required.');
      const { orgId } = await requireCommercialIdentity(scope);
      const { data, error } = await supabase
        .from('compliance_documents')
        .update(updates)
        .eq('organization_id', orgId).eq('id', id).select('id').single();

      if (error || data?.id !== id) throw new Error('Document update not confirmed');
      await requireCommercialIdentity(scope);
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['compliance-documents'] });
      toast.success('Document updated successfully');
    },
    onError: (error) => {
      console.error('Error updating compliance document:', error);
      toast.error('Document update could not be confirmed. Refresh the record and check the saved details before retrying.');
    },
  });
}

export function useDeleteComplianceDocument() {
  const queryClient = useQueryClient();
  const scope = useCommercialScope();
  const { isAdmin } = useAuth();

  return useMutation({
    mutationFn: async (document: Pick<ComplianceDocument, 'id' | 'updated_at'>) => {
      if (!isAdmin) throw new Error('Laboratory administrator required.');
      const { orgId } = await requireCommercialIdentity(scope);
      const { data, error } = await supabase
        .from('compliance_documents')
        .delete()
        .eq('organization_id', orgId).eq('id', document.id)
        .eq('updated_at', document.updated_at).select('id').single();

      if (error || data?.id !== document.id) throw new Error('Document removal not confirmed');
      await requireCommercialIdentity(scope);
      // Retain uploaded objects until an approved retention/disposal process
      // exists; a stale caller path or a shared object must not destroy evidence.
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['compliance-documents'] });
      toast.success('Document tracking record removed. Any uploaded file was retained.');
    },
    onError: (error) => {
      console.error('Error deleting compliance document:', error);
      toast.error('Document removal could not be confirmed. Refresh the register before retrying; any uploaded file is retained.');
    },
  });
}
