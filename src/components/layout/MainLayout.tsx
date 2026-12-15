import { Outlet, useLocation } from 'react-router-dom';
import { PageLoader } from '@/components/layout/PageLoader';
import { Suspense, useState } from 'react';
import { AppSidebar } from './AppSidebar';
import { AppHeader } from './AppHeader';
import { WelcomeTour } from '@/components/tour/WelcomeTour';

export function MainLayout() {
  const [forceRunTour, setForceRunTour] = useState(false);
  const location = useLocation();

  const handleReplayTour = () => {
    setForceRunTour(true);
  };

  return (
    <div className={`contour flex min-h-screen bg-background${location.pathname === '/' ? ' workflow-control-shell' : ''}`}>
      <WelcomeTour forceRun={forceRunTour} onFinish={() => setForceRunTour(false)} />
      <AppSidebar />
      <div className="flex-1 flex flex-col min-w-0">
        <AppHeader onReplayTour={handleReplayTour} />
        <main className="flex-1 p-3 sm:p-6 overflow-y-auto overflow-x-hidden">
          <div className="max-w-full">
            <Suspense fallback={<PageLoader />}>
              <Outlet />
            </Suspense>
          </div>
        </main>
      </div>
    </div>
  );
}
