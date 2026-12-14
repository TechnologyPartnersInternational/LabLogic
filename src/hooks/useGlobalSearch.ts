import { useState, useMemo } from 'react';
import { useQuery } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { useLocation } from 'react-router-dom';
import { listSearchUrl, toIlikePattern } from '@/lib/search';
import { useDashboardScope } from '@/hooks/useDashboardScope';

export type SearchResultType = 'project' | 'sample' | 'parameter' | 'method' | 'client';

export interface SearchResult {
  id: string;
  type: SearchResultType;
  title: string;
  subtitle?: string;
  url: string;
}

interface UseGlobalSearchResult {
  query: string;
  setQuery: (query: string) => void;
  results: SearchResult[];
  currentPageResults: SearchResult[];
  otherResults: SearchResult[];
  isLoading: boolean;
  isError: boolean;
  isOpen: boolean;
  setIsOpen: (open: boolean) => void;
}

const getPageContext = (pathname: string): SearchResultType | null => {
  if (pathname.includes('/projects')) return 'project';
  if (pathname.includes('/samples')) return 'sample';
  if (pathname.includes('/config/parameters')) return 'parameter';
  if (pathname.includes('/config/methods')) return 'method';
  return null;
};

export function useGlobalSearch(): UseGlobalSearchResult {
  const scope = useDashboardScope();
  const identity = JSON.stringify(scope.key);
  const [input, setInput] = useState({ identity, query: '', open: false });
  const query = scope.enabled && input.identity === identity ? input.query : '';
  const isOpen = scope.enabled && input.identity === identity && input.open;
  const setQuery = (query: string) => setInput(previous => ({ identity, query, open: previous.identity === identity && previous.open }));
  const setIsOpen = (open: boolean) => setInput(previous => ({ identity, query: previous.identity === identity ? previous.query : '', open }));
  const location = useLocation();
  const currentContext = getPageContext(location.pathname);

  const search = useQuery({
    queryKey: ['global-search', ...scope.key, query],
    queryFn: async ({ signal }) => {
      if (!scope.orgId) throw new Error('Laboratory access required');
      const orgId = scope.orgId;
      const searchTerm = toIlikePattern(query);
      if (!searchTerm) return [];
      const results: SearchResult[] = [];

      // Search projects
      const { data: projects, error: projectsError } = await supabase
        .from('projects')
        .select('id, code, title, client:clients(name)')
        .eq('organization_id', orgId)
        .or(`code.ilike.${searchTerm},title.ilike.${searchTerm}`)
        .order('id').limit(5).abortSignal(signal);

      if (projectsError) throw projectsError;
      if (projects) {
        projects.forEach(p => {
          results.push({
            id: p.id,
            type: 'project',
            title: p.code,
            subtitle: [p.title, p.client?.name].filter(Boolean).join(' · '),
            url: `/projects/${p.id}`,
          });
        });
      }

      // Search samples
      const { data: samples, error: samplesError } = await supabase
        .from('samples')
        .select('id, sample_id, field_id, matrix, project:projects(code)')
        .eq('organization_id', orgId)
        .or(`sample_id.ilike.${searchTerm},field_id.ilike.${searchTerm}`)
        .order('id').limit(5).abortSignal(signal);

      if (samplesError) throw samplesError;
      if (samples) {
        samples.forEach(s => {
          results.push({
            id: s.id,
            type: 'sample',
            title: s.sample_id,
            subtitle: [s.project?.code, s.field_id || s.matrix].filter(Boolean).join(' · '),
            url: listSearchUrl('/samples', s.sample_id),
          });
        });
      }

      if (scope.canVisit('/config/parameters')) {
      // Search parameters
      const { data: parameters, error: parametersError } = await supabase
        .from('parameters')
        .select('id, name, abbreviation, analyte_group')
        .eq('organization_id', orgId)
        .or(`name.ilike.${searchTerm},abbreviation.ilike.${searchTerm}`)
        .order('id').limit(5).abortSignal(signal);

      if (parametersError) throw parametersError;
      if (parameters) {
        parameters.forEach(p => {
          results.push({
            id: p.id,
            type: 'parameter',
            title: p.name,
            subtitle: p.abbreviation,
            url: `/config/parameters`,
          });
        });
      }

      }

      if (scope.canVisit('/config/methods')) {
      // Search methods
      const { data: methods, error: methodsError } = await supabase
        .from('methods')
        .select('id, code, name, organization')
        .eq('organization_id', orgId)
        .or(`code.ilike.${searchTerm},name.ilike.${searchTerm}`)
        .order('id').limit(5).abortSignal(signal);

      if (methodsError) throw methodsError;
      if (methods) {
        methods.forEach(m => {
          results.push({
            id: m.id,
            type: 'method',
            title: m.code,
            subtitle: m.name,
            url: `/config/methods`,
          });
        });
      }

      }

      // Search clients
      const { data: clients, error: clientsError } = await supabase
        .from('clients')
        .select('id, name, contact_name')
        .eq('organization_id', orgId)
        .or(`name.ilike.${searchTerm},contact_name.ilike.${searchTerm}`)
        .order('id').limit(5).abortSignal(signal);

      if (clientsError) throw clientsError;
      if (clients) {
        clients.forEach(c => {
          results.push({
            id: c.id,
            type: 'client',
            title: c.name,
            subtitle: c.contact_name || undefined,
            url: listSearchUrl('/projects', c.name),
          });
        });
      }

      return results;
    },
    enabled: scope.enabled && !!toIlikePattern(query),
    staleTime: 0,
    gcTime: 0,
  });
  const searchResults = scope.enabled && !search.isFetching && !search.isError ? search.data ?? [] : [];
  const isLoading = scope.enabled && search.isFetching;
  const isError = scope.enabled && search.isError;

  const { currentPageResults, otherResults } = useMemo(() => {
    if (!currentContext) {
      return { currentPageResults: [], otherResults: searchResults };
    }

    const current = searchResults.filter(r => r.type === currentContext);
    const other = searchResults.filter(r => r.type !== currentContext);

    return { currentPageResults: current, otherResults: other };
  }, [searchResults, currentContext]);

  return {
    query,
    setQuery,
    results: searchResults,
    currentPageResults,
    otherResults,
    isLoading,
    isError,
    isOpen,
    setIsOpen,
  };
}
