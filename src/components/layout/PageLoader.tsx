import { Loader2 } from 'lucide-react';
import { cn } from '@/lib/utils';

export function PageLoader({ fullScreen = false }: { fullScreen?: boolean }) {
  return (
    <div
      className={cn(
        'flex items-center justify-center',
        fullScreen ? 'min-h-screen bg-background' : 'py-24',
      )}
    >
      <Loader2 className="w-8 h-8 animate-spin text-primary" />
    </div>
  );
}
