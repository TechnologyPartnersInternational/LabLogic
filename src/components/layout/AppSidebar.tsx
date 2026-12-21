import { useEffect, useState } from 'react';
import { useIsMobile } from '@/hooks/use-mobile';
import { Sheet, SheetContent, SheetDescription, SheetTitle, SheetTrigger } from '@/components/ui/sheet';
import { Link, useLocation } from 'react-router-dom';
import {
  LayoutDashboard, FlaskConical, FolderKanban, ClipboardList, Settings,
  Database, FileText, CheckCircle2, Beaker, Microscope, Activity, Users,
  ShieldCheck, Archive, Send, ChevronLeft, ChevronRight, LayoutGrid,
  Package, Gauge, Pill, Wheat, Eye, Fuel, Droplets, Droplet, Flame, Mountain, Leaf, Menu,
} from 'lucide-react';
import { cn } from '@/lib/utils';
import { useAuth } from '@/hooks/useAuth';
import { canAccessRoute, canAccessDepartment } from '@/lib/accessPolicy';
import { useOrganization } from '@/hooks/useOrganization';
import { useDepartments } from '@/hooks/useDepartments';
import { Button } from '@/components/ui/button';
import { HoverCard, HoverCardContent, HoverCardTrigger } from '@/components/ui/hover-card';
import { HoverCardPortal } from '@radix-ui/react-hover-card';
import appLogo from '@/assets/lablogic-logo.png';

const iconMap: Record<string, React.ElementType> = {
  beaker: Beaker, 'flask-conical': FlaskConical, activity: Activity,
  microscope: Microscope, package: Package, gauge: Gauge, pill: Pill,
  wheat: Wheat, eye: Eye, fuel: Fuel, droplets: Droplets, droplet: Droplet,
  flame: Flame, mountain: Mountain, settings: Settings, leaf: Leaf,
};

interface NavigationItem {
  name: string;
  href: string;
  icon: React.ElementType;
  children?: NavigationItem[];
}

export function AppSidebar() {
  const location = useLocation();
  const { isAdmin, isQaOfficer, isLabSupervisor, roles } = useAuth();
  const access = { isAdmin, isQaOfficer, isLabSupervisor };
  const { organization } = useOrganization();
  const { data: departments } = useDepartments();
  const [expanded, setExpanded] = useState<Record<string,boolean>>({});
  const compact = useIsMobile(1024);
  const [desktopCollapsed, setCollapsed] = useState(false);
  const [mobileOpen, setMobileOpen] = useState(false);
  const collapsed = !compact && desktopCollapsed;
  // Close only after the router commits a location, not on a blocked link.
  useEffect(() => { setMobileOpen(false); }, [location.key, compact]);

  const resultsChildren = (departments || []).filter(dept => canAccessDepartment(dept.id, access, roles)).map(dept => ({
    name: dept.name, href: `/results/${dept.slug}`, icon: iconMap[dept.icon] || FlaskConical,
  }));

  const navigation: NavigationItem[] = [
    { name: 'Dashboard', href: '/', icon: LayoutDashboard },
    { name: 'Analytics', href: '/analytics', icon: Activity },
    { name: 'Projects', href: '/projects', icon: FolderKanban },
    { name: 'Samples', href: '/samples', icon: ClipboardList },
    { name: 'Results Entry', href: resultsChildren.length > 0 ? resultsChildren[0].href : '/results', icon: FlaskConical, children: resultsChildren.length > 0 ? resultsChildren : undefined },
    { name: 'Review & Approval', href: '/review', icon: CheckCircle2 },
    { name: 'Validation Dashboard', href: '/validations', icon: ShieldCheck },
    { name: 'Audit History', href: '/audit', icon: ClipboardList },
    { name: 'Reports', href: '/reports', icon: FileText, children: [
      { name: 'Reports & Release', href: '/reports', icon: Send },
      { name: 'Completed Projects', href: '/completed', icon: Archive },
    ]},
    { name: 'Configuration', href: '/config/departments', icon: Settings, children: [
      { name: 'Departments', href: '/config/departments', icon: LayoutGrid },
      { name: 'Parameter Library', href: '/config/parameters', icon: Database },
      { name: 'Methods Library', href: '/config/methods', icon: FlaskConical },
      { name: 'Validation Rules', href: '/config/validations', icon: ShieldCheck },
      { name: 'Calculations', href: '/config/calculations', icon: Activity },
      { name: 'Matrix Config', href: '/config/matrices', icon: Database },
    ]},
    { name: 'User Management', href: '/admin/users', icon: Users },
  ];

  const filteredNavigation = navigation
    .filter(item => canAccessRoute(item.href, access) && (item.name !== 'Results Entry' || resultsChildren.length > 0))
    .map(item => ({ ...item, children: item.children?.filter(child => canAccessRoute(child.href, access)) }));

  const displayLogo = organization?.logo_url || appLogo;
  const displayName = organization?.name || 'LabLogic';

  const navigationBody = (
    <>
      <nav className="flex-1 px-2 py-4 space-y-1 overflow-y-auto">
        {filteredNavigation.map((item) => {
          const isActive = location.pathname === item.href || (item.children && item.children.some(c => location.pathname === c.href));
          const open = expanded[item.name] ?? (isActive || item.name === 'Results Entry');
          const group = item.name === 'Dashboard' ? 'Workspace' : item.name === 'Review & Approval' ? 'Quality' : item.name === 'Configuration' ? 'Administration' : '';
          const navId = `nav-${item.name.toLowerCase().replace(/[^a-z0-9]+/g, '-')}`;
          const linkContent = (
            <Link aria-label={item.name} id={navId} to={item.href} className={cn(
              'flex flex-1 items-center gap-3 rounded-lg text-sm font-medium transition-colors',
              collapsed ? 'justify-center px-2 py-2.5' : 'px-3 py-2.5',
              isActive ? 'bg-sidebar-accent text-sidebar-primary' : 'text-sidebar-foreground/80 hover:bg-sidebar-accent/50 hover:text-sidebar-foreground'
            )}>
              <item.icon className="w-5 h-5 flex-shrink-0" />
              {!collapsed && <span>{item.name}</span>}
            </Link>
          );
          return (
            <div key={item.name}>
              {!collapsed && group && <p className="px-3 pt-3 pb-2 text-[10px] font-semibold uppercase tracking-widest text-sidebar-foreground/70">{group}</p>}
              {collapsed ? (
                <HoverCard openDelay={100} closeDelay={150}>
                  <HoverCardTrigger asChild>{linkContent}</HoverCardTrigger>
                  <HoverCardPortal>
                    <HoverCardContent side="right" align="start" sideOffset={8} className="w-56 p-1">
                      <Link to={item.href} className="block px-3 py-2 text-sm font-semibold rounded-sm hover:bg-accent/10">
                        {item.name}
                      </Link>
                      {item.children?.map(child => (
                        <Link key={child.name} to={child.href} className={cn(
                          'flex items-center gap-2 px-3 py-2 text-sm rounded-sm hover:bg-accent/10',
                          location.pathname === child.href ? 'text-primary font-medium' : 'text-muted-foreground hover:text-foreground'
                        )}>
                          <child.icon className="w-4 h-4" />{child.name}
                        </Link>
                      ))}
                    </HoverCardContent>
                  </HoverCardPortal>
                </HoverCard>
              ) : <div className="flex items-center">
                {linkContent}
                {!!item.children?.length && <button className="p-2" aria-label={item.name+' menu'} aria-expanded={!!open}
                  onClick={() => setExpanded(current => ({...current,[item.name]:!open}))}>
                  <ChevronRight className={cn("size-4",open && "rotate-90")} />
                </button>}
              </div>}
              {item.children && open && !collapsed && (
                <div className="ml-8 mt-1 space-y-1">
                  {item.children.map(child => (
                    <Link key={child.name} to={child.href} className={cn(
                      'flex items-center gap-2 px-3 py-2 rounded-md text-sm transition-colors',
                      location.pathname === child.href ? 'text-sidebar-primary bg-sidebar-accent/50' : 'text-sidebar-foreground/60 hover:text-sidebar-foreground hover:bg-sidebar-accent/30'
                    )}>
                      <child.icon className="w-4 h-4" />{child.name}
                    </Link>
                  ))}
                </div>
              )}
            </div>
          );
        })}
      </nav>

      {!collapsed && organization?.accreditation && (
        <div className="p-4 border-t border-sidebar-border">
          <p className="px-3 py-2 text-xs text-sidebar-foreground/50">{organization.accreditation}</p>
        </div>
      )}
    </>
  );

  if (compact) {
    return (
      <aside id="app-sidebar" className="flex items-center justify-between gap-3 bg-sidebar text-sidebar-foreground border-b border-sidebar-border px-3 py-2 shrink-0">
        <div className="flex items-center gap-2 min-w-0">
          <img src={displayLogo} alt={organization?.logo_url ? displayName : 'LabLogic'} className={organization?.logo_url ? 'h-9 w-9 object-contain shrink-0' : 'h-9 w-auto rounded bg-white'} />
          {organization?.logo_url && <span className="text-sm font-semibold truncate">{displayName}</span>}
        </div>
        <Sheet open={mobileOpen} onOpenChange={setMobileOpen}>
          <SheetTrigger asChild>
            <Button variant="ghost" className="min-h-11 shrink-0 gap-2" aria-label="Open laboratory navigation">
              <Menu className="size-5" aria-hidden="true" /> Menu
            </Button>
          </SheetTrigger>
          <SheetContent side="left" className="flex flex-col h-dvh w-[min(20rem,90vw)] max-w-full p-0 bg-sidebar text-sidebar-foreground">
            <div className="px-4 py-4 pr-12 border-b border-sidebar-border">
              <SheetTitle className="text-sidebar-foreground">Laboratory navigation</SheetTitle>
              <SheetDescription className="sr-only">Open a permitted workspace, quality or administration page.</SheetDescription>
            </div>
            {navigationBody}
          </SheetContent>
        </Sheet>
      </aside>
    );
  }

  return (
    <aside id="app-sidebar" className={cn(
      "shrink-0 bg-sidebar text-sidebar-foreground flex flex-col h-dvh min-h-dvh sticky top-0 overflow-y-auto transition-all duration-300",
      collapsed ? "w-16" : "w-64"
    )}>
      {/* Logo & Collapse Toggle */}
      <div className={cn(
        "flex items-center border-b border-sidebar-border",
        collapsed ? "h-16 justify-center px-2" : "h-20 justify-between px-4"
      )}>
        {!collapsed && (
          <div className="flex items-center gap-3 overflow-hidden">
            <img src={displayLogo} alt={organization?.logo_url ? displayName : 'LabLogic'} className={organization?.logo_url ? "h-10 w-10 object-contain shrink-0" : "w-44 h-16 object-contain rounded bg-white"} />
            {organization?.logo_url && <span className="text-sm font-semibold truncate">{displayName}</span>}
          </div>
        )}
        <Button variant="ghost" size="icon" aria-label={collapsed ? "Expand navigation" : "Collapse navigation"} onClick={() => setCollapsed(!collapsed)}
          className="h-8 w-8 text-sidebar-foreground/70 hover:text-sidebar-foreground hover:bg-sidebar-accent flex-shrink-0">
          {collapsed ? <ChevronRight className="w-4 h-4" /> : <ChevronLeft className="w-4 h-4" />}
        </Button>
      </div>

      {navigationBody}
    </aside>
  );
}
