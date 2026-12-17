import { providerErrorMessage, signInErrorMessage, isAbsentResetAccount } from '@/lib/errorMessage';
import { useState, useEffect } from 'react';
import { useNavigate, useSearchParams, Link, Navigate } from 'react-router-dom';
import { useAuth } from '@/hooks/useAuth';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card';
import { Alert, AlertDescription } from '@/components/ui/alert';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { Shield, AlertCircle, Loader2, Eye, EyeOff, CheckCircle, ArrowLeft } from 'lucide-react';
import { z } from 'zod';
import { toast } from 'sonner';
import '../components/landing/people.css';
import appLogo from '@/assets/lablogic-logo-transparent.png';

// Validation schemas
const emailSchema = z.string().trim().email({ message: "Invalid email address" });
// Password-strength rules apply at creation/reset, not to existing credentials.
const passwordSchema = z.string().min(1, { message: "Enter your password" });

export default function Auth() {
  const [searchParams] = useSearchParams();
  const invitation = searchParams.get('invitation');
  return invitation ? <Navigate to={'/join?'+new URLSearchParams({token: invitation}).toString()} replace /> : <AuthForm />;
}

function AuthForm() {
  const navigate = useNavigate();
  const [searchParams] = useSearchParams();
  const { user, loading, signIn } = useAuth();
  
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [showPassword, setShowPassword] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [isSubmitting, setIsSubmitting] = useState(false);

  // Forgot password state
  const [showForgotPassword, setShowForgotPassword] = useState(() => searchParams.get('reset') === '1');
  const [resetEmailSent, setResetEmailSent] = useState(false);
  
  // Redirect if already logged in
  useEffect(() => {
    if (user && !loading && !showForgotPassword) {
      navigate('/');
    }
  }, [user, loading, navigate, showForgotPassword]);

  const validateInputs = () => {
    try {
      emailSchema.parse(email);
      passwordSchema.parse(password);
      return null;
    } catch (e) {
      if (e instanceof z.ZodError) {
        return e.errors[0].message;
      }
      return 'Validation failed';
    }
  };

  const handleSignIn = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    
    const validationError = validateInputs();
    if (validationError) {
      setError(validationError);
      return;
    }
    
    setIsSubmitting(true);
    
    try {
      const { error } = await signIn(email.trim(), password);
      if (error) setError(signInErrorMessage(error));
    } catch (error) {
      setError(signInErrorMessage(error));
    } finally {
      setIsSubmitting(false);
    }
  };

  const handleForgotPassword = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    
    try {
      emailSchema.parse(email);
    } catch (err) {
      if (err instanceof z.ZodError) {
        setError(err.errors[0].message);
        return;
      }
    }
    
    setIsSubmitting(true);
    
    const fallback = 'Password reset request could not be completed. Check your connection and try again.';
    const showResetReceipt = () => {
      setResetEmailSent(true);
      toast.success('If the address is eligible, a password reset email will arrive shortly.');
    };
    try {
      const { error } = await supabase.auth.resetPasswordForEmail(email.trim(), {
        redirectTo: `${window.location.origin}/auth/reset-password`,
      });
      if (error && !isAbsentResetAccount(error)) {
        setError(providerErrorMessage(error, fallback));
      } else {
        showResetReceipt();
      }
    } catch (error) {
      if (isAbsentResetAccount(error)) showResetReceipt();
      else setError(providerErrorMessage(error, fallback));
    } finally {
      setIsSubmitting(false);
    }
  };

  if (loading) {
    return (
      <div className="min-h-screen flex items-center justify-center bg-background">
        <Loader2 className="w-8 h-8 animate-spin text-primary" />
      </div>
    );
  }

  return (
    <div className="ll-public ll-account min-h-screen flex items-center justify-center p-4">
      <div className="w-full max-w-md">
        {/* Back to landing */}
        <div className="mb-6">
          <Button variant="ghost" size="sm" className="text-muted-foreground hover:text-foreground gap-1.5 -ml-2" asChild>
            <Link to="/landing">
              <ArrowLeft className="h-4 w-4" />
              Back to Home
            </Link>
          </Button>
        </div>

        {/* Logo and Title */}
        <div className="text-center mb-8">
          <img src={appLogo} alt="LabLogic Logo" className="h-14 w-auto mx-auto" />
        </div>

        <Card className="border-border/50 shadow-lg">
          <CardHeader className="pb-4 text-center">
            <CardTitle className="text-lg">
              Welcome
            </CardTitle>
            <CardDescription>
              Sign in to your account
            </CardDescription>
          </CardHeader>
          <CardContent>
            {showForgotPassword ? (
              // Forgot password form
              <div className="space-y-4">
                {resetEmailSent ? (
                  <div className="text-center space-y-4">
                    <div className="p-3 rounded-full bg-success/10 w-fit mx-auto">
                      <CheckCircle className="w-8 h-8 text-success" />
                    </div>
                    <div>
                      <h3 className="font-medium text-foreground">Check your email</h3>
                      <p className="text-sm text-muted-foreground mt-1">
                        If the address is eligible, a password reset link will be sent to <strong>{email}</strong>
                      </p>
                    </div>
                    <Button
                      variant="outline"
                      className="w-full"
                      onClick={() => {
                        setShowForgotPassword(false);
                        setResetEmailSent(false);
                        setEmail('');
                      }}
                    >
                      Back to Sign In
                    </Button>
                  </div>
                ) : (
                  <form onSubmit={handleForgotPassword} className="space-y-4">
                    {error && (
                      <Alert variant="destructive">
                        <AlertCircle className="h-4 w-4" />
                        <AlertDescription>{error}</AlertDescription>
                      </Alert>
                    )}
                    
                    <p className="text-sm text-muted-foreground">
                      Enter your email address and we'll send you a link to reset your password.
                    </p>
                    
                    <div className="space-y-2">
                      <Label htmlFor="reset-email">Email</Label>
                      <Input
                        id="reset-email"
                        type="email"
                        placeholder="you@example.com"
                        value={email}
                        onChange={(e) => setEmail(e.target.value)}
                        required
                        autoComplete="email"
                      />
                    </div>
                    
                    <Button type="submit" className="w-full" disabled={isSubmitting}>
                      {isSubmitting ? (
                        <>
                          <Loader2 className="mr-2 h-4 w-4 animate-spin" />
                          Sending...
                        </>
                      ) : (
                        'Send Reset Link'
                      )}
                    </Button>
                    
                    <Button
                      type="button"
                      variant="ghost"
                      className="w-full"
                      onClick={() => {
                        setShowForgotPassword(false);
                        setError(null);
                      }}
                    >
                      Back to Sign In
                    </Button>
                  </form>
                )}
              </div>
            ) : (
              // Login only (signup requires invitation)
              <form onSubmit={handleSignIn} className="space-y-4">
                {error && (
                  <Alert variant="destructive" className="mb-4">
                    <AlertCircle className="h-4 w-4" />
                    <AlertDescription>{error}</AlertDescription>
                  </Alert>
                )}

                <div className="space-y-2">
                  <Label htmlFor="login-email">Email</Label>
                  <Input
                    id="login-email"
                    type="email"
                    placeholder="you@example.com"
                    value={email}
                    onChange={(e) => setEmail(e.target.value)}
                    required
                    autoComplete="email"
                  />
                </div>
                <div className="space-y-2">
                  <div className="flex items-center justify-between">
                    <Label htmlFor="login-password">Password</Label>
                    <button
                      type="button"
                      onClick={() => {
                        setShowForgotPassword(true);
                        setError(null);
                      }}
                      className="text-xs text-primary hover:underline"
                    >
                      Forgot password?
                    </button>
                  </div>
                  <div className="relative">
                    <Input
                      id="login-password"
                      type={showPassword ? 'text' : 'password'}
                      placeholder="••••••••"
                      value={password}
                      onChange={(e) => setPassword(e.target.value)}
                      required
                      autoComplete="current-password"
                      className="pr-10"
                    />
                    <button
                      type="button"
                      onClick={() => setShowPassword(!showPassword)}
                      className="absolute right-3 top-1/2 -translate-y-1/2 text-muted-foreground hover:text-foreground z-10"
                    >
                      {showPassword ? <EyeOff className="h-4 w-4" /> : <Eye className="h-4 w-4" />}
                    </button>
                  </div>
                </div>
                <Button type="submit" className="w-full" disabled={isSubmitting}>
                  {isSubmitting ? (
                    <>
                      <Loader2 className="mr-2 h-4 w-4 animate-spin" />
                      Signing in...
                    </>
                  ) : (
                    'Sign In'
                  )}
                </Button>
                
                <div className="text-xs text-center text-muted-foreground pt-2 space-y-1">
                  <p>Recently registered? Check your email for a confirmation link if one is required.</p>
                  <p>Need an account? Contact your administrator for an invitation.</p>
                  <p>
                    Setting up a new lab?{' '}
                    <Link to="/register-lab" className="text-primary hover:underline font-medium">Register here</Link>
                  </p>
                </div>
              </form>
            )}

            <div className="pt-4 mt-4 border-t border-border">
              <p className="text-xs text-center text-muted-foreground">
                <Shield className="inline w-3 h-3 mr-1" />
                Passwords are securely hashed and never stored in plain text
              </p>
            </div>
          </CardContent>
        </Card>

        {/* Footer */}
        <p className="mt-6 text-center text-xs text-muted-foreground">
          Powered by Technology Partners International (TPI)
        </p>
      </div>
    </div>
  );
}
