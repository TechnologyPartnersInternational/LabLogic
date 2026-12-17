import { providerErrorMessage } from '@/lib/errorMessage';
import { useState, useEffect } from 'react';
import { useNavigate } from 'react-router-dom';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from '@/hooks/useAuth';
import { usePasswordRecovery, currentPasswordRecovery, consumePasswordRecovery } from '@/hooks/usePasswordRecovery';
import { Button } from '@/components/ui/button';
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card';
import { Alert, AlertDescription } from '@/components/ui/alert';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { AlertCircle, Loader2, Eye, EyeOff, CheckCircle, Shield } from 'lucide-react';
import { z } from 'zod';
import { toast } from 'sonner';
import appLogo from '@/assets/lablogic-logo.png';

const passwordSchema = z.string().min(8, { message: "Password must be at least 8 characters" });

export default function ResetPassword() {
  const navigate = useNavigate();
  const { loading: authLoading } = useAuth();
  const recoveryActor = usePasswordRecovery();
  
  const [password, setPassword] = useState('');
  const [confirmPassword, setConfirmPassword] = useState('');
  const [showPassword, setShowPassword] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [isSubmitting, setIsSubmitting] = useState(false);
  const [completedActor, setCompletedActor] = useState<string | null>(null);
  const [verifiedActor, setVerifiedActor] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);
  const isSuccess = completedActor !== null;
  const isValidSession = recoveryActor !== null && verifiedActor === recoveryActor;
  const invalidLink = 'Invalid or expired reset link. Please request a new password reset.';

  useEffect(() => {
    let active = true;
    setVerifiedActor(null);
    if (!recoveryActor) {
      setLoading(false);
      return;
    }
    setLoading(true);
    setError(null);
    const checkSession = async () => {
      try {
        const { data: { session }, error } = await supabase.auth.getSession();
        if (!active) return;
        if (session?.user.id === recoveryActor && !error && currentPasswordRecovery() === recoveryActor) {
          setVerifiedActor(recoveryActor);
        } else {
          setError('Invalid or expired reset link. Please request a new password reset.');
        }
      } catch {
        if (active) setError('Recovery session unavailable. Please request a new password reset.');
      } finally {
        if (active) setLoading(false);
      }
    };

    void checkSession();
    return () => { active = false; };
  }, [recoveryActor]);

  const handleResetPassword = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    if (!isValidSession || !recoveryActor || currentPasswordRecovery() !== recoveryActor) {
      setError(invalidLink);
      return;
    }
    
    // Validate password
    try {
      passwordSchema.parse(password);
    } catch (err) {
      if (err instanceof z.ZodError) {
        setError(err.errors[0].message);
        return;
      }
    }
    
    // Check password match
    if (password !== confirmPassword) {
      setError('Passwords do not match');
      return;
    }
    
    setIsSubmitting(true);
    
    const fallback = 'Password could not be updated. Request a new reset link or try again.';
    try {
      const { data: { session }, error: sessionError } = await supabase.auth.getSession();
      if (sessionError || session?.user.id !== recoveryActor || currentPasswordRecovery() !== recoveryActor) {
        setVerifiedActor(null);
        setError(invalidLink);
        return;
      }
      const { data, error } = await supabase.auth.updateUser({ password });
      if (error) {
        setError(providerErrorMessage(error, fallback));
      } else if (data.user?.id === recoveryActor) {
        consumePasswordRecovery(recoveryActor);
        setCompletedActor(recoveryActor);
        setPassword('');
        setConfirmPassword('');
        toast.success('Password updated successfully!');
      } else {
        setError('Password update could not be confirmed for this account. Request a new reset link.');
      }
    } catch (error) {
      setError(providerErrorMessage(error, fallback));
    } finally {
      setIsSubmitting(false);
    }
  };

  const continueToSignIn = async () => {
    setIsSubmitting(true);
    setError(null);
    try {
      const { data: { session }, error } = await supabase.auth.getSession();
      if (error) throw error;
      if (session && session.user.id !== completedActor) {
        setError('A different account is now signed in. Sign out of that account before signing in again.');
        return;
      }
      if (session) {
        // End only this recovery session; no new cross-device revocation policy.
        const { error: signOutError } = await supabase.auth.signOut({ scope: 'local' });
        if (signOutError) throw signOutError;
      }
      navigate('/auth', { replace: true });
    } catch {
      setError('Password was updated, but sign-out could not be confirmed. Try again.');
    } finally {
      setIsSubmitting(false);
    }
  };

  if (!isSuccess && (loading || authLoading)) {
    return (
      <div className="min-h-screen flex items-center justify-center bg-background">
        <Loader2 className="w-8 h-8 animate-spin text-primary" />
      </div>
    );
  }

  return (
    <div className="min-h-screen flex items-center justify-center bg-gradient-to-br from-background via-background to-muted/30 p-4">
      <div className="w-full max-w-md">
        {/* Logo */}
        <div className="text-center mb-8">
          <img src={appLogo} alt="LabLogic Logo" className="h-36 w-auto mx-auto" />
        </div>

        <Card className="border-border/50 shadow-lg">
          <CardHeader className="pb-4 text-center">
            <CardTitle className="text-lg">
              {isSuccess ? 'Password Updated' : 'Reset Your Password'}
            </CardTitle>
            <CardDescription>
              {isSuccess 
                ? 'Your password has been successfully updated'
                : 'Enter your new password below'
              }
            </CardDescription>
          </CardHeader>
          <CardContent>
            {isSuccess ? (
              <div className="text-center space-y-4">
                <div className="p-3 rounded-full bg-success/10 w-fit mx-auto">
                  <CheckCircle className="w-8 h-8 text-success" />
                </div>
                <p className="text-sm text-muted-foreground">
                  Sign in again using your new password.
                </p>
                {error && <Alert variant="destructive"><AlertDescription>{error}</AlertDescription></Alert>}
                <Button className="w-full" onClick={continueToSignIn} disabled={isSubmitting}>
                  {isSubmitting ? 'Signing out…' : 'Continue to Sign In'}
                </Button>
              </div>
            ) : !isValidSession ? (
              <div className="space-y-4">
                <Alert variant="destructive">
                  <AlertCircle className="h-4 w-4" />
                  <AlertDescription>{error ?? invalidLink}</AlertDescription>
                </Alert>
                <Button
                  className="w-full"
                  onClick={() => navigate('/auth?reset=1', { replace: true })}
                >
                  Request a new reset link
                </Button>
              </div>
            ) : (
              <form onSubmit={handleResetPassword} className="space-y-4">
                {error && (
                  <Alert variant="destructive">
                    <AlertCircle className="h-4 w-4" />
                    <AlertDescription>{error}</AlertDescription>
                  </Alert>
                )}
                
                <div className="space-y-2">
                  <Label htmlFor="new-password">New Password</Label>
                  <div className="relative">
                    <Input
                      id="new-password"
                      type={showPassword ? 'text' : 'password'}
                      placeholder="••••••••"
                      value={password}
                      onChange={(e) => setPassword(e.target.value)}
                      required
                      autoComplete="new-password"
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
                  <p className="text-xs text-muted-foreground">Must be at least 8 characters</p>
                </div>
                
                <div className="space-y-2">
                  <Label htmlFor="confirm-password">Confirm Password</Label>
                  <Input
                    id="confirm-password"
                    type={showPassword ? 'text' : 'password'}
                    placeholder="••••••••"
                    value={confirmPassword}
                    onChange={(e) => setConfirmPassword(e.target.value)}
                    required
                    autoComplete="new-password"
                  />
                </div>
                
                <Button type="submit" className="w-full" disabled={isSubmitting}>
                  {isSubmitting ? (
                    <>
                      <Loader2 className="mr-2 h-4 w-4 animate-spin" />
                      Updating password...
                    </>
                  ) : (
                    'Update Password'
                  )}
                </Button>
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
