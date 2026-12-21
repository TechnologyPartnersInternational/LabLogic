import industry from '@/data/industryStarterPacks.json';

export type MatrixType = string;
export const matrixCodePattern = /^[a-z][a-z0-9_]{1,63}$/;

export const matrices: { value: MatrixType; label: string }[] = [
  { value: 'surface_water', label: 'Surface Water' },
  { value: 'seawater', label: 'Seawater' },
  { value: 'groundwater', label: 'Groundwater' },
  { value: 'stormwater', label: 'Stormwater' },
  { value: 'borehole_water', label: 'Borehole Water' },
  { value: 'wastewater', label: 'Wastewater' },
  { value: 'sediment', label: 'Sediment' },
  { value: 'soil', label: 'Soil' },
  { value: 'sludge', label: 'Sludge' },
  { value: 'air', label: 'Air' },
  { value: 'vegetation', label: 'Vegetation' },
  { value: 'fish', label: 'Fish' },
];

export const matrixLabels: Record<string, string> = Object.fromEntries(
  [...matrices.map((m) => [m.value, m.label]), ...industry.packs.flatMap(p=>p.matrices.map(m=>[m.code,m.label])), ['water','Water (legacy)']]
);

export const matrixLabel = (code: string) => matrixLabels[code] ?? code.replace(/_/g,' ').replace(/\b\w/g, c => c.toUpperCase());
