// Industry-standard laboratory templates for quick department setup

export interface AnalyteGroupTemplate {
  key: string;
  label: string;
}

export interface DepartmentTemplate {
  name: string;
  slug: string;
  icon: string;
  analyteGroups: AnalyteGroupTemplate[];
}

export interface LabTemplate {
  id: string;
  name: string;
  description: string;
  standard: string;
  departments: DepartmentTemplate[];
}

import industry from './industryStarterPacks.json';

function buildLabTemplates(sharedStarterDepartments: boolean): LabTemplate[] {
return [
  {
    id: 'environmental',
    name: 'Environmental Laboratory',
    description: 'Water, wastewater, soil, and air quality testing following ISO 17025 and EPA methods.',
    standard: 'ISO 17025 / EPA',
    departments: [
      {
        name: 'Wet Chemistry',
        slug: 'wet-chemistry',
        icon: 'beaker',
        analyteGroups: [
          { key: 'physico_chemical', label: 'Physico-Chemical' },
          { key: 'anions', label: 'Anions' },
          { key: 'cations', label: 'Cations' },
        ],
      },
      {
        name: 'Instrumentation',
        slug: 'instrumentation',
        icon: 'activity',
        analyteGroups: [
          { key: 'heavy_metals', label: 'Heavy Metals (ICP-OES/MS)' },
          { key: 'hydrocarbons', label: 'Hydrocarbons (GC-FID/MS)' },
          { key: 'organics', label: 'Organics (HPLC/LC-MS)' },
        ],
      },
      {
        name: 'Microbiology',
        slug: 'microbiology',
        icon: 'microscope',
        analyteGroups: [
          { key: 'indicator_organisms', label: 'Indicator Organisms' },
          { key: 'pathogens', label: 'Pathogens' },
          { key: 'microbial_counts', label: 'Microbial Counts' },
        ],
      },
    ],
  },
  ...industry.packs.map(pack => ({
    id: pack.id,
    name: pack.name + ' Laboratory',
    description: pack.description,
    standard: 'Laboratory-approved methods',
    departments: ([
      ['wet_chemistry', 'Physical & Chemical Testing', 'beaker'],
      ['instrumentation', 'Instrumental Analysis', 'activity'],
      ['microbiology', 'Microbiology', 'microscope'],
    ] as const).flatMap(([section, name, icon]) => {
      const groups = [...new Set(pack.profiles.filter(p => p.labSection === section).map(p => p.analyteGroup))];
      return groups.length ? [{
        name: sharedStarterDepartments ? ({wet_chemistry:'Wet Chemistry',instrumentation:'Instrumentation',microbiology:'Microbiology'} as const)[section] : name + ' — ' + pack.name,
        slug: (sharedStarterDepartments ? '' : pack.id.replace(/_/g, '-') + '-') + section.replace(/_/g, '-'),
        icon,
        analyteGroups: groups.map(label => ({ key: label.toLowerCase().replace(/[^a-z0-9]+/g, '_').replace(/_$/, ''), label })),
      }] : [];
    }),
  })),
];

}
// The department-only template selector retains its custom industry departments.
export const labTemplates=buildLabTemplates(false);
// Starter catalogue parameters are owned by the stable standard sections.
export const workspaceLabTemplates=buildLabTemplates(true);
