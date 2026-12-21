import { lazy, Suspense } from "react";
import { Toaster } from "@/components/ui/toaster";
import { Toaster as Sonner } from "@/components/ui/sonner";
import { TooltipProvider } from "@/components/ui/tooltip";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { createBrowserRouter, createRoutesFromElements, RouterProvider, Route } from "react-router-dom";
import { AuthProvider } from "@/hooks/useAuth";
import "@/hooks/usePasswordRecovery"; // subscribe before lazy recovery route loads
import { OrganizationProvider } from "@/hooks/useOrganization";
import { MatrixRegistryProvider } from "@/hooks/useMatrixRegistry";
import { ProtectedRoute } from "@/components/auth/ProtectedRoute";
import { MainLayout } from "@/components/layout/MainLayout";
import { SetupGuard } from "@/components/auth/SetupGuard";
import { PublicLayout } from "@/components/landing/PublicLayout";
import { PageLoader } from "@/components/layout/PageLoader";
const Dashboard = lazy(() => import("./pages/Dashboard"));
const Analytics = lazy(() => import("./pages/Analytics"));
const LabSetupWizard = lazy(() => import("./pages/LabSetupWizard"));
const Projects = lazy(() => import("./pages/Projects"));
const ProjectDetail = lazy(() => import("./pages/ProjectDetail"));
const CreateProject = lazy(() => import("./pages/CreateProject"));
const Samples = lazy(() => import("./pages/Samples"));
const ResultsEntry = lazy(() => import("./pages/ResultsEntry"));
const ParameterConfig = lazy(() => import("./pages/ParameterConfig"));
const MethodsConfig = lazy(() => import("./pages/MethodsConfig"));
const ValidationConfig = lazy(() => import("./pages/ValidationConfig"));
const CalculationsConfig = lazy(() => import("./pages/CalculationsConfig"));
const MatrixConfig = lazy(() => import("./pages/MatrixConfig"));
const ValidationDashboard = lazy(() => import("./pages/ValidationDashboard"));
const AuditHistoryPage = lazy(() => import("./pages/AuditHistory"));
const ReviewQueue = lazy(() => import("./pages/ReviewQueue"));
const Reports = lazy(() => import("./pages/Reports"));
const CompletedProjects = lazy(() => import("./pages/CompletedProjects"));
const UserManagement = lazy(() => import("./pages/UserManagement"));
const DepartmentManagement = lazy(() => import("./pages/DepartmentManagement"));
const Auth = lazy(() => import("./pages/Auth"));
const ResetPassword = lazy(() => import("./pages/ResetPassword"));
const ProfileSettings = lazy(() => import("./pages/ProfileSettings"));
const RegisterLab = lazy(() => import("./pages/RegisterLab"));
const JoinOrganization = lazy(() => import("./pages/JoinOrganization"));
const Landing = lazy(() => import("./pages/Landing"));
const Features = lazy(() => import("./pages/Features"));
const Pricing = lazy(() => import("./pages/Pricing"));
const Contact = lazy(() => import("./pages/Contact"));
const NotFound = lazy(() => import("./pages/NotFound"));

const queryClient = new QueryClient();
const clearSessionCache = () => queryClient.clear();

// The data router supports a real navigation blocker for unsaved analytical entry,
// including browser history navigation. The route definitions and guards are unchanged.
const router = createBrowserRouter(createRoutesFromElements(
  <>
    {/* Public marketing pages */}
    <Route element={<PublicLayout />}>
      <Route path="/landing" element={<Landing />} />
      <Route path="/features" element={<Features />} />
      <Route path="/pricing" element={<Pricing />} />
      <Route path="/contact" element={<Contact />} />
    </Route>

    {/* Auth routes */}
    <Route path="/auth" element={<Auth />} />
    <Route path="/auth/reset-password" element={<ResetPassword />} />
    <Route path="/register-lab" element={<RegisterLab />} />
    <Route path="/join" element={<JoinOrganization />} />
    <Route path="/join/:orgSlug" element={<JoinOrganization />} />
              
    {/* Setup wizard */}
    <Route path="/setup" element={<ProtectedRoute><LabSetupWizard /></ProtectedRoute>} />

    {/* Protected routes */}
    <Route element={<ProtectedRoute><SetupGuard><MainLayout /></SetupGuard></ProtectedRoute>}>
      <Route path="/" element={<Dashboard />} />
      <Route path="/analytics" element={<Analytics />} />
      <Route path="/projects" element={<Projects />} />
      <Route path="/projects/:id" element={<ProjectDetail />} />
      <Route path="/projects/new" element={<CreateProject />} />
      <Route path="/samples" element={<Samples />} />
      <Route path="/results" element={<ResultsEntry />} />
      <Route path="/results/:departmentSlug" element={<ResultsEntry />} />
      <Route path="/completed" element={<CompletedProjects />} />
      <Route path="/settings/profile" element={<ProfileSettings />} />
    </Route>

    {/* Supervisor routes */}
    <Route element={<ProtectedRoute><SetupGuard><MainLayout /></SetupGuard></ProtectedRoute>}>
      <Route path="/review" element={<ReviewQueue />} />
      <Route path="/reports" element={<Reports />} />
    </Route>

    {/* QA Officer routes */}
    <Route element={<ProtectedRoute><SetupGuard><MainLayout /></SetupGuard></ProtectedRoute>}>
      <Route path="/validations" element={<ValidationDashboard />} />
      <Route path="/audit" element={<AuditHistoryPage />} />
    </Route>

    {/* Admin routes */}
    <Route element={<ProtectedRoute><SetupGuard><MainLayout /></SetupGuard></ProtectedRoute>}>
      <Route path="/config/parameters" element={<ParameterConfig />} />
      <Route path="/config/methods" element={<MethodsConfig />} />
      <Route path="/config/validations" element={<ValidationConfig />} />
      <Route path="/config/calculations" element={<CalculationsConfig />} />
      <Route path="/config/matrices" element={<MatrixConfig />} />
      <Route path="/config/departments" element={<DepartmentManagement />} />
      <Route path="/admin/users" element={<UserManagement />} />
    </Route>

    {/* Catch-all */}
    <Route path="*" element={<NotFound />} />
  </>
));

const App = () => (
  <QueryClientProvider client={queryClient}>
    <AuthProvider clearSessionCache={clearSessionCache}>
      <OrganizationProvider>
        <MatrixRegistryProvider>
        <TooltipProvider>
          <Toaster />
          <Sonner />
          <Suspense fallback={<PageLoader fullScreen />}>
            <RouterProvider router={router} />
          </Suspense>
        </TooltipProvider>
        </MatrixRegistryProvider>
      </OrganizationProvider>
    </AuthProvider>
  </QueryClientProvider>
);

export default App;
