import { useState } from 'react';
import { Input } from '@/components/ui/input';
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from '@/components/ui/select';
import { METHOD_BODIES, isListedBody } from '@/lib/methodBodies';

const OTHER = '__other__';

interface MethodBodyFieldProps {
  value: string;
  onChange: (value: string) => void;
}

export function MethodBodyField({ value, onChange }: MethodBodyFieldProps) {
  const [otherChosen, setOtherChosen] = useState(false);
  const showOther = otherChosen || (value !== '' && !isListedBody(value));

  return (
    <div className="space-y-2">
      <Select
        value={showOther ? OTHER : value}
        onValueChange={(next) => {
          setOtherChosen(next === OTHER);
          onChange(next === OTHER ? '' : next);
        }}
      >
        <SelectTrigger>
          <SelectValue placeholder="Select standards body" />
        </SelectTrigger>
        <SelectContent>
          {METHOD_BODIES.map((body) => (
            <SelectItem key={body.value} value={body.value}>
              {body.label}
            </SelectItem>
          ))}
          <SelectItem value={OTHER}>Other body…</SelectItem>
        </SelectContent>
      </Select>
      {showOther && (
        <Input
          aria-label="Other standards body"
          placeholder="e.g., USP"
          value={value}
          onChange={(e) => onChange(e.target.value)}
        />
      )}
    </div>
  );
}
