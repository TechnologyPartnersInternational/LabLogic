import { providerErrorMessage } from '@/lib/errorMessage';
import { useForm } from 'react-hook-form';
import { zodResolver } from '@hookform/resolvers/zod';
import { z } from 'zod';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Textarea } from '@/components/ui/textarea';
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle,
} from '@/components/ui/dialog';
import {
  Form,
  FormControl,
  FormField,
  FormItem,
  FormLabel,
  FormMessage,
} from '@/components/ui/form';
import { useCreateMethod } from '@/hooks/useMethods';
import { isDuplicateKeyError } from '@/lib/supabaseErrors';
import { MethodBodyField } from './MethodBodyField';
import { toast } from 'sonner';
import { Loader2 } from 'lucide-react';

const methodSchema = z.object({
  code: z.string().min(2, 'Code must be at least 2 characters').max(50),
  name: z.string().min(2, 'Name must be at least 2 characters').max(200),
  organization: z.string().trim().min(1, 'Standards body is required').max(50),
  description: z.string().max(500).optional(),
});

type MethodFormData = z.infer<typeof methodSchema>;

interface AddMethodDialogProps {
  open: boolean;
  onOpenChange: (open: boolean) => void;
}

export function AddMethodDialog({ open, onOpenChange }: AddMethodDialogProps) {
  const createMethod = useCreateMethod();
  
  const form = useForm<MethodFormData>({
    resolver: zodResolver(methodSchema),
    defaultValues: {
      code: '',
      name: '',
      organization: 'APHA',
      description: '',
    },
  });

  const onSubmit = async (data: MethodFormData) => {
    try {
      await createMethod.mutateAsync({
        code: data.code,
        name: data.name,
        organization: data.organization,
        description: data.description || null,
      });
      toast.success('Method created successfully');
      form.reset();
      onOpenChange(false);
    } catch (error: unknown) {
      toast.error(
        isDuplicateKeyError(error)
          ? `A method with code ${data.code} already exists in your laboratory`
          : providerErrorMessage(error, 'Unable to confirm method creation. Refresh the register before retrying.')
      );
    }
  };

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="max-w-lg">
        <DialogHeader>
          <DialogTitle>Add New Method</DialogTitle>
          <DialogDescription>
            Define a standard analytical method from any standards body, or an internal method.
          </DialogDescription>
        </DialogHeader>
        
        <Form {...form}>
          <form onSubmit={form.handleSubmit(onSubmit)} className="space-y-4">
            <FormField
              control={form.control}
              name="code"
              render={({ field }) => (
                <FormItem>
                  <FormLabel>Method Code</FormLabel>
                  <FormControl>
                    <Input placeholder="e.g., APHA-4500-H+" {...field} />
                  </FormControl>
                  <FormMessage />
                </FormItem>
              )}
            />

            <FormField
              control={form.control}
              name="name"
              render={({ field }) => (
                <FormItem>
                  <FormLabel>Method Name</FormLabel>
                  <FormControl>
                    <Input placeholder="e.g., pH Value - Electrometric Method" {...field} />
                  </FormControl>
                  <FormMessage />
                </FormItem>
              )}
            />

            <FormField
              control={form.control}
              name="organization"
              render={({ field }) => (
                <FormItem>
                  <FormLabel>Standards Body</FormLabel>
                  <MethodBodyField value={field.value} onChange={field.onChange} />
                  <FormMessage />
                </FormItem>
              )}
            />

            <FormField
              control={form.control}
              name="description"
              render={({ field }) => (
                <FormItem>
                  <FormLabel>Description (Optional)</FormLabel>
                  <FormControl>
                    <Textarea 
                      placeholder="Brief description of the method..."
                      className="resize-none"
                      rows={3}
                      {...field} 
                    />
                  </FormControl>
                  <FormMessage />
                </FormItem>
              )}
            />

            <div className="flex justify-end gap-2 pt-4">
              <Button type="button" variant="outline" onClick={() => onOpenChange(false)}>
                Cancel
              </Button>
              <Button type="submit" disabled={createMethod.isPending}>
                {createMethod.isPending && <Loader2 className="w-4 h-4 mr-2 animate-spin" />}
                Create Method
              </Button>
            </div>
          </form>
        </Form>
      </DialogContent>
    </Dialog>
  );
}
