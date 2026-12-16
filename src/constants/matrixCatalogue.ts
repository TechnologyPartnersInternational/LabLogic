import catalogue from '@/data/environmentalCatalogue.json';
import type { Database } from '@/integrations/supabase/types';
import type { MatrixType } from './matrices';

type LabSection = Database['public']['Enums']['lab_section'];
export type StarterProfile = {
  matrix: MatrixType;
  parameterName: string;
  labSection: LabSection;
  methodCode: string;
  unit: string;
  basis: string;
  resultType?: Database['public']['Enums']['result_type'];
};

export const starterParameters = catalogue.parameters;
export const starterMethods = catalogue.methods;
const parametersByName = new Map(catalogue.parameters.map(p => [p.name, p]));
export const starterProfiles: StarterProfile[] = catalogue.profiles.flatMap(group =>
  group.matrices.flatMap(matrix => group.parameters.map(parameterName => ({
    matrix: matrix as MatrixType,
    parameterName,
    labSection: parametersByName.get(parameterName)!.labSection as LabSection,
    methodCode: group.methodCode,
    unit: group.unit,
    basis: group.basis,
  })))
);

const profileKey = (matrix: MatrixType, name: string, section: string) =>
  JSON.stringify([matrix, name.trim().toLowerCase(), section]);
const byKey = new Map(starterProfiles.map(p => [profileKey(p.matrix, p.parameterName, p.labSection), p]));

export const starterForMatrix = (matrix: MatrixType) => starterProfiles.filter(p => p.matrix === matrix);
export const starterForParameter = (matrix: MatrixType, parameter: {name: string; lab_section: string}) =>
  byKey.get(profileKey(matrix, parameter.name, parameter.lab_section));
