import { User, HelpCircle, LogOut, Settings, ChevronLeft, RotateCcw } from 'lucide-react';
import { useNavigate, Link, useLocation } from 'react-router-dom';
import { Button } from '@/components/ui/button';
import { GlobalSearchBar } from './GlobalSearchBar';
import { NotificationDropdown } from './NotificationDropdown';
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuLabel,
  DropdownMenuSeparator,
  DropdownMenuTrigger,
} from '@/components/ui/dropdown-menu';
import { Avatar, AvatarFallback, AvatarImage } from '@/components/ui/avatar';
import { useAuth } from '@/hooks/useAuth';

// Route configuration for titles
const routeTitles: Record<string, { title: string; subtitle?: string }> = {
  '/': { title: 'Dashboard' },
  '/projects': { title: 'Projects' },
  '/projects/new': { title: 'Projects', subtitle: 'Create New Project' },
  '/samples': { title: 'Samples' },
  '/results': { title: 'Results Entry' },
  '/results/wet-chemistry': { title: 'Results Entry', subtitle: 'Wet Chemistry' },
  '/results/instrumentation': { title: 'Results Entry', subtitle: 'Instrumentation' },
  '/results/microbiology': { title: 'Results Entry', subtitle: 'Microbiology' },
  '/completed': { title: 'Completed Projects' },
  '/review': { title: 'Review & Approval' },
  '/reports': { title: 'Reports' },
  '/validations': { title: 'Validation Dashboard' },
  '/audit': { title: 'Audit History' },
  '/config/parameters': { title: 'Configuration', subtitle: 'Parameter Library' },
  '/config/methods': { title: 'Configuration', subtitle: 'Methods Library' },
  '/config/validations': { title: 'Configuration', subtitle: 'Validation Rules' },
  '/config/calculations': { title: 'Configuration', subtitle: 'Calculations' },
  '/config/departments': { title: 'Configuration', subtitle: 'Departments' },
  '/config/matrices': { title: 'Configuration', subtitle: 'Matrix Config' },
  '/admin/users': { title: 'Administration', subtitle: 'User Management' },
  '/settings/profile': { title: 'Settings', subtitle: 'Profile' },
};

export function AppHeader({ onReplayTour }: { onReplayTour?: () => void }) {
  const { profile, roles, signOut, isAdmin } = useAuth();
  const navigate = useNavigate();
  const location = useLocation();

  // Get route info, handling dynamic routes like /projects/:id
  const getRouteInfo = () => {
    const path = location.pathname;
    
    // Check for exact match first
    if (routeTitles[path]) {
      return routeTitles[path];
    }
    
    // Handle dynamic project detail route
    if (path.match(/^\/projects\/[^/]+$/)) {
      return { title: 'Projects', subtitle: 'Project Details' };
    }
    
    if (path.startsWith('/results/')) return { title: 'Results Entry' };

    // Default fallback
    return { title: 'LabLogic' };
  };

  const routeInfo = getRouteInfo();
  const canGoBack = location.pathname !== '/';

  const handleBack = () => {
    navigate(-1);
  };

  // ProtectedRoute redirects after the actual session is cleared; a rejected
  // or stale sign-out request must not navigate a still-signed-in account.
  const handleSignOut = () => { void signOut(); };

  const getRoleLabel = () => {
    if (isAdmin) return 'Administrator';
    if (roles.some(r => r.role === 'qa_officer')) return 'QA Officer';
    if (roles.some(r => r.role === 'lab_supervisor')) return 'Lab Supervisor';
    if (roles.some(r => r.role.includes('analyst'))) return 'Lab Analyst';
    return 'Staff';
  };

  const getInitials = (name: string | null | undefined, email: string | undefined) => {
    if (name) {
      return name.split(' ').map(n => n[0]).join('').toUpperCase().slice(0, 2);
    }
    return email?.slice(0, 2).toUpperCase() || 'U';
  };

  return (
    <header className="min-h-[4rem] sm:h-16 border-b border-border bg-card flex flex-wrap sm:flex-nowrap items-center justify-between gap-2 px-3 py-2 sm:py-0 sm:px-6">
      <div className="order-1 flex flex-1 items-center gap-2 sm:gap-3 min-w-0">
        {/* Back Button */}
        {canGoBack && (
          <Button 
            variant="ghost" 
            size="icon" 
            onClick={handleBack}
            aria-label="Go back"
            className="h-8 w-8 text-muted-foreground hover:text-foreground"
          >
            <ChevronLeft className="w-5 h-5" />
          </Button>
        )}
        
        {/* Page Title & Subtitle */}
        <div className="min-w-0">
          <h1 className="text-lg font-semibold text-foreground truncate">{routeInfo.title}</h1>
          {routeInfo.subtitle && (
            <p className="text-sm text-muted-foreground truncate">{routeInfo.subtitle}</p>
          )}
        </div>
      </div>

      <div className="order-3 sm:order-2 w-full sm:w-auto min-w-0">
        <GlobalSearchBar />
      </div>

      <div className="order-2 sm:order-3 flex items-center gap-1 lg:gap-4 shrink-0">
        {/* Notifications */}
        <div id="notifications-btn">
          <NotificationDropdown />
        </div>

        <Button
          id="help-btn"
          variant="ghost"
          size="icon"
          onClick={onReplayTour}
          title="Help: take the welcome tour"
          aria-label="Help: take the welcome tour"
        >
          <HelpCircle className="w-5 h-5" />
        </Button>

        {/* User Menu */}
        <DropdownMenu>
          <DropdownMenuTrigger asChild>
            <Button id="user-menu-btn" variant="ghost" aria-label="My account" className="flex items-center gap-2 px-2">
              <Avatar className="w-8 h-8">
                <AvatarImage src={profile?.avatar_url || undefined} />
                <AvatarFallback className="bg-primary text-primary-foreground text-xs">
                  {getInitials(profile?.full_name, profile?.email)}
                </AvatarFallback>
              </Avatar>
              <div className="text-left hidden lg:block">
                <p className="text-sm font-medium">{profile?.full_name || profile?.email}</p>
                <p className="text-xs text-muted-foreground">{getRoleLabel()}</p>
              </div>
            </Button>
          </DropdownMenuTrigger>
          <DropdownMenuContent align="end">
            <DropdownMenuLabel>My Account</DropdownMenuLabel>
            <DropdownMenuSeparator />
            <DropdownMenuItem asChild>
              <Link to="/settings/profile" className="flex items-center cursor-pointer">
                <Settings className="w-4 h-4 mr-2" />
                Profile Settings
              </Link>
            </DropdownMenuItem>
            {isAdmin && (
              <DropdownMenuItem onClick={() => navigate('/admin/users')}>
                <User className="w-4 h-4 mr-2" />
                User Management
              </DropdownMenuItem>
            )}
            <DropdownMenuItem onClick={onReplayTour}>
              <RotateCcw className="w-4 h-4 mr-2" />
              Replay Welcome Tour
            </DropdownMenuItem>
            <DropdownMenuSeparator />
            <DropdownMenuItem onClick={handleSignOut} className="text-destructive">
              <LogOut className="w-4 h-4 mr-2" />
              Sign Out
            </DropdownMenuItem>
          </DropdownMenuContent>
        </DropdownMenu>
      </div>
    </header>
  );
}
