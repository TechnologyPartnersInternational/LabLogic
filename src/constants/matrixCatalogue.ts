import type { MatrixType } from './matrices';

export const starterMatrixCoverage = ['surface_water','wastewater','sediment','soil'] as const;

// Candidate analytes are not approved test methods, units or detection limits.
export const matrixCandidateNames: Partial<Record<MatrixType, readonly string[]>> = {
  groundwater: ['pH','Temperature','Conductivity','Total Dissolved Solids','Turbidity','Total Hardness','Alkalinity','Chloride','Sulphate','Nitrate','Calcium','Magnesium','Iron','Manganese','Arsenic','Lead','Escherichia Coli'],
  borehole_water: ['pH','Temperature','Conductivity','Total Dissolved Solids','Turbidity','Total Hardness','Chloride','Nitrate','Iron','Manganese','Arsenic','Lead','Escherichia Coli'],
  stormwater: ['pH','Temperature','Conductivity','Turbidity','Total Suspended Solids','Chemical Oxygen Demand','Oil and Grease','Total Petroleum Hydrocarbon','Copper','Zinc','Lead','Escherichia Coli'],
  sludge: ['pH','Conductivity','Total Organic Carbon','Total Petroleum Hydrocarbon','Cadmium','Chromium','Copper','Lead','Mercury','Nickel','Zinc'],
  air: ['Particulate Matter (PM2.5)','Particulate Matter (PM10)','Sulphur Dioxide','Nitrogen Dioxide','Carbon Monoxide','Volatile Organic Compounds'],
  vegetation: ['Cadmium','Lead','Mercury','Arsenic','Chromium','Copper','Zinc','Total Petroleum Hydrocarbon'],
  fish: ['Cadmium','Lead','Mercury','Arsenic','Chromium','Copper','Zinc','Polycyclic Aromatic Hydrocarbons'],
};
