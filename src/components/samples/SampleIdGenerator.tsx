import { useState } from 'react';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
} from '@/components/ui/dialog';
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from '@/components/ui/select';
import { ListPlus } from 'lucide-react';
import { generateFieldIds } from '@/lib/sampleRegistration';

interface SampleIdGeneratorProps {
  onGenerate: (fieldIds: string[]) => void;
}

type NumberFormat = 'none' | 'two' | 'three';

const NUMBER_FORMAT_OPTIONS: { value: NumberFormat; label: string; example: string }[] = [
  { value: 'none', label: 'No padding', example: '1, 2, 3...' },
  { value: 'two', label: '2 digits', example: '01, 02, 03...' },
  { value: 'three', label: '3 digits', example: '001, 002, 003...' },
];

export function SampleIdGenerator({ onGenerate }: SampleIdGeneratorProps) {
  const [open, setOpen] = useState(false);
  const [prefix, setPrefix] = useState('');
  const [startNumber, setStartNumber] = useState('1');
  const [count, setCount] = useState('5');
  const [numberFormat, setNumberFormat] = useState<NumberFormat>('three');

  const generated = generateFieldIds(prefix, startNumber, count, numberFormat === 'none' ? 0 : numberFormat === 'two' ? 2 : 3);
  const handleGenerate = () => {
    if (!generated.length) return;
    onGenerate(generated);
    setOpen(false);
  };
  const previewIds = () => generated.length > 1
    ? `${generated[0]} to ${generated[generated.length - 1]}`
    : generated[0] ?? 'Enter a whole start number and count from 1 to 100.';

  return (
    <Dialog open={open} onOpenChange={setOpen}>
      <DialogTrigger asChild>
        <Button type="button" variant="outline" size="sm">
          <ListPlus className="w-4 h-4 mr-1" />
          Generate Series
        </Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-md">
        <DialogHeader>
          <DialogTitle>Generate Sample IDs</DialogTitle>
          <DialogDescription>
            Quickly add multiple samples with sequential Field IDs
          </DialogDescription>
        </DialogHeader>

        <div className="space-y-4 pt-2">
          <div className="space-y-2">
            <Label>Prefix (optional)</Label>
            <Input
              value={prefix}
              onChange={(e) => setPrefix(e.target.value.toUpperCase())}
              placeholder="e.g. SW, GW, WW, SL, SD"
              maxLength={10}
            />
          </div>

          <div className="space-y-2">
            <Label>Number Format</Label>
            <Select value={numberFormat} onValueChange={(v) => setNumberFormat(v as NumberFormat)}>
              <SelectTrigger>
                <SelectValue />
              </SelectTrigger>
              <SelectContent>
                {NUMBER_FORMAT_OPTIONS.map((opt) => (
                  <SelectItem key={opt.value} value={opt.value}>
                    <span className="flex items-center gap-2">
                      <span>{opt.label}</span>
                      <span className="text-muted-foreground text-xs">({opt.example})</span>
                    </span>
                  </SelectItem>
                ))}
              </SelectContent>
            </Select>
          </div>

          <div className="grid grid-cols-2 gap-4">
            <div className="space-y-2">
              <Label>Start Number</Label>
              <Input
                type="text"
                inputMode="numeric"
                value={startNumber}
                onChange={(e) => setStartNumber(e.target.value)}
              />
            </div>
            <div className="space-y-2">
              <Label htmlFor="sample-series-count">Count</Label>
              <Input id="sample-series-count"
                type="text"
                inputMode="numeric"
                value={count}
                onChange={(e) => setCount(e.target.value)}
              />
            </div>
          </div>

          <div className="p-3 bg-muted rounded-md text-sm">
            <span className="text-muted-foreground">Preview: </span>
            <span className="font-medium">{previewIds()}</span>
          </div>

          <Button type="button" className="w-full" onClick={handleGenerate} disabled={!generated.length}>
            Generate {generated.length} Sample{generated.length !== 1 ? 's' : ''}
          </Button>
        </div>
      </DialogContent>
    </Dialog>
  );
}
