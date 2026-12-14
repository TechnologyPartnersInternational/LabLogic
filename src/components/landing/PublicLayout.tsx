import { Suspense, useEffect } from 'react';
import { Outlet, useLocation } from 'react-router-dom';
import { PageLoader } from '@/components/layout/PageLoader';
import { PublicNavbar } from './PublicNavbar';
import { PublicFooter } from './PublicFooter';
import './public.css';

export function PublicLayout() {
  const { pathname } = useLocation();
  useEffect(() => {
    window.scrollTo(0, 0);
  }, [pathname]);

  return (
    <div className="ll-public contour">
      <a className="ll-skip" href="#public-content">Skip to content</a>
      <PublicNavbar />
      <main id="public-content" tabIndex={-1} className="ll-main">
        <Suspense fallback={<PageLoader />}>
          <Outlet />
        </Suspense>
      </main>
      <PublicFooter />
    </div>
  );
}
