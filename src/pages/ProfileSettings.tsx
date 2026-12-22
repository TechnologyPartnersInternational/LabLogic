import { providerErrorMessage } from '@/lib/errorMessage';
import { newPasswordError } from '@/lib/newPasswordPolicy';
import { useState } from 'react';

import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { Avatar, AvatarFallback, AvatarImage } from '@/components/ui/avatar';
import { Badge } from '@/components/ui/badge';
import { Separator } from '@/components/ui/separator';
import { useProfile } from '@/hooks/useProfile';
import { useAuth } from '@/hooks/useAuth';
import { useDepartments } from '@/hooks/useDepartments';
import { Camera, Loader2, Save, Trash2, User, Shield, Key, Mail } from 'lucide-react';
import { toast } from 'sonner';
import { z } from 'zod';
import { checkUpload, UPLOAD_RULES } from '@/lib/uploadLimits';

const passwordSchema = z.object({
  newPassword: z.string().superRefine((value, ctx) => {
    const error = newPasswordError(value);
    if (error) ctx.addIssue({ code: z.ZodIssueCode.custom, message: error });
  }),
  confirmPassword: z.string(),
}).refine((data) => data.newPassword === data.confirmPassword, {
  message: "Passwords don't match",
  path: ["confirmPassword"],
});

const roleLabels: Record<string, string> = {
  wet_chemistry_analyst: 'Analyst',
  instrumentation_analyst: 'Analyst',
  microbiology_analyst: 'Analyst',
  lab_supervisor: 'Lab Supervisor',
  qa_officer: 'QA Officer',
  admin: 'Administrator',
};

export default function ProfileSettings() {
  const { user } = useAuth();
  const { 
    profile, 
    roles, 
    isLoading, 
    uploading, 
    updateProfile, 
    uploadAvatar, 
    removeAvatar,
    updatePassword,
    requestPasswordVerification,
    isUpdating 
  } = useProfile();
  const { data: departments } = useDepartments();
  
  const [fullName, setFullName] = useState('');
  const [isEditingName, setIsEditingName] = useState(false);
  const [newPassword, setNewPassword] = useState('');
  const [confirmPassword, setConfirmPassword] = useState('');
  const [isChangingPassword, setIsChangingPassword] = useState(false);
  const [passwordErrors, setPasswordErrors] = useState<Record<string, string>>({});
  const [verificationRequired, setVerificationRequired] = useState(false);
  const [verificationCode, setVerificationCode] = useState('');
  const [isSendingCode, setIsSendingCode] = useState(false);

  const handleRequestVerification = async () => {
    if (isChangingPassword || isSendingCode) return;
    setIsSendingCode(true);
    try {
      await requestPasswordVerification();
      setVerificationCode('');
      toast.success('Verification code sent. Check your email.');
    } catch (error) {
      toast.error(providerErrorMessage(error, 'Could not send a verification code. Check your session and try again.'));
    } finally {
      setIsSendingCode(false);
    }
  };

  // Initialize fullName when profile loads
  useState(() => {
    if (profile?.full_name) {
      setFullName(profile.full_name);
    }
  });

  const getDepartmentName = (departmentId: string | null): string | null => {
    if (!departmentId || !departments) return null;
    return departments.find(d => d.id === departmentId)?.name || null;
  };

  const handleAvatarChange = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (!file) return;
    
    e.target.value = '';
    const problem = checkUpload(file, 'avatar');
    if (problem) {
      toast.error(problem);
      return;
    }
    
    await uploadAvatar(file);
  };

  const handleSaveName = () => {
    if (fullName.trim().length < 2) {
      toast.error('Name must be at least 2 characters');
      return;
    }
    updateProfile({ full_name: fullName.trim() });
    setIsEditingName(false);
  };

  const handlePasswordChange = async () => {
    setPasswordErrors({});
    
    try {
      passwordSchema.parse({ newPassword, confirmPassword });
      
      setIsChangingPassword(true);
      if (verificationRequired && !verificationCode.trim()) return;
      await updatePassword(newPassword, verificationRequired ? verificationCode.trim() : undefined);
      setNewPassword('');
      setConfirmPassword('');
      setVerificationCode('');
      setVerificationRequired(false);
    } catch (error) {
      if (error instanceof z.ZodError) {
        const errors: Record<string, string> = {};
        error.errors.forEach((err) => {
          if (err.path[0]) {
            errors[err.path[0].toString()] = err.message;
          }
        });
        setPasswordErrors(errors);
      } else {
        const code = error && typeof error === 'object' ? (error as { code?: string }).code : undefined;
        if (code === 'reauthentication_needed' || code === 'reauthentication_not_valid') {
          setVerificationRequired(true);
          setVerificationCode('');
        }
        toast.error(providerErrorMessage(error, 'Password could not be updated. Check your session and try again.'));
      }
    } finally {
      setIsChangingPassword(false);
    }
  };

  const getInitials = (name: string | null, email: string) => {
    if (name) {
      return name.split(' ').map(n => n[0]).join('').toUpperCase().slice(0, 2);
    }
    return email.slice(0, 2).toUpperCase();
  };

  if (isLoading) {
    return (
      <div className="flex items-center justify-center h-64">
        <Loader2 className="h-8 w-8 animate-spin text-primary" />
      </div>
    );
  }

  return (
    <>
      <div className="max-w-3xl mx-auto space-y-6">
        <div>
          <h1 className="text-3xl font-bold tracking-tight">Profile Settings</h1>
          <p className="text-muted-foreground">Manage your account settings and preferences</p>
        </div>

        {/* Profile Picture Section */}
        <Card>
          <CardHeader>
            <CardTitle className="flex items-center gap-2">
              <User className="h-5 w-5" />
              Profile Picture
            </CardTitle>
            <CardDescription>
              Upload a profile picture to personalize your account
            </CardDescription>
          </CardHeader>
          <CardContent className="flex items-center gap-6">
            <div className="relative">
              <Avatar className="h-24 w-24">
                <AvatarImage src={profile?.avatar_url || undefined} />
                <AvatarFallback className="text-2xl bg-primary text-primary-foreground">
                  {getInitials(profile?.full_name || null, user?.email || '')}
                </AvatarFallback>
              </Avatar>
              {uploading && (
                <div className="absolute inset-0 flex items-center justify-center bg-black/50 rounded-full">
                  <Loader2 className="h-6 w-6 animate-spin text-white" />
                </div>
              )}
            </div>
            <div className="flex flex-col gap-2">
              <div className="flex gap-2">
                <Button variant="outline" size="sm" asChild disabled={uploading}>
                  <label className="cursor-pointer">
                    <Camera className="h-4 w-4 mr-2" />
                    Upload Photo
                    <input
                      type="file"
                      accept={UPLOAD_RULES.avatar.accept}
                      className="hidden"
                      onChange={handleAvatarChange}
                      disabled={uploading}
                    />
                  </label>
                </Button>
                {profile?.avatar_url && (
                  <Button 
                    variant="outline" 
                    size="sm" 
                    onClick={() => {
                      if (window.confirm('Remove your profile photo?')) void removeAvatar();
                    }}
                    disabled={uploading}
                  >
                    <Trash2 className="h-4 w-4 mr-2" />
                    Remove
                  </Button>
                )}
              </div>
              <p className="text-xs text-muted-foreground">
                JPEG, PNG or WebP. Max size 2 MB.
              </p>
            </div>
          </CardContent>
        </Card>

        {/* Basic Info Section */}
        <Card>
          <CardHeader>
            <CardTitle className="flex items-center gap-2">
              <Mail className="h-5 w-5" />
              Basic Information
            </CardTitle>
            <CardDescription>
              Your personal information and email address
            </CardDescription>
          </CardHeader>
          <CardContent className="space-y-4">
            <div className="grid gap-2">
              <Label htmlFor="email">Email Address</Label>
              <Input 
                id="email" 
                value={user?.email || ''} 
                disabled 
                className="bg-muted"
              />
              <p className="text-xs text-muted-foreground">
                Email cannot be changed. Contact an administrator if needed.
              </p>
            </div>
            
            <Separator />
            
            <div className="grid gap-2">
              <Label htmlFor="fullName">Full Name</Label>
              <div className="flex gap-2">
                <Input
                  id="fullName"
                  value={isEditingName ? fullName : (profile?.full_name || '')}
                  onChange={(e) => setFullName(e.target.value)}
                  disabled={!isEditingName}
                  placeholder="Enter your full name"
                  className={!isEditingName ? 'bg-muted' : ''}
                />
                {isEditingName ? (
                  <div className="flex gap-2">
                    <Button 
                      size="sm" 
                      onClick={handleSaveName}
                      disabled={isUpdating}
                    >
                      {isUpdating ? (
                        <Loader2 className="h-4 w-4 animate-spin" />
                      ) : (
                        <Save className="h-4 w-4" />
                      )}
                    </Button>
                    <Button 
                      size="sm" 
                      variant="outline"
                      onClick={() => {
                        setIsEditingName(false);
                        setFullName(profile?.full_name || '');
                      }}
                    >
                      Cancel
                    </Button>
                  </div>
                ) : (
                  <Button 
                    size="sm" 
                    variant="outline"
                    onClick={() => {
                      setFullName(profile?.full_name || '');
                      setIsEditingName(true);
                    }}
                  >
                    Edit
                  </Button>
                )}
              </div>
            </div>
          </CardContent>
        </Card>

        {/* Roles Section */}
        <Card>
          <CardHeader>
            <CardTitle className="flex items-center gap-2">
              <Shield className="h-5 w-5" />
              Assigned Roles
            </CardTitle>
            <CardDescription>
              Your roles and permissions in the system (managed by administrators)
            </CardDescription>
          </CardHeader>
          <CardContent>
            {roles && roles.length > 0 ? (
              <div className="flex flex-wrap gap-2">
                {roles.map((role) => {
                  const deptName = getDepartmentName(role.department_id || null);
                  return (
                    <Badge 
                      key={role.id} 
                      variant={role.role === 'admin' ? 'default' : 'secondary'}
                      className="py-1.5 px-3"
                    >
                      {roleLabels[role.role] || role.role}
                      {deptName && (
                        <span className="ml-1 opacity-75">
                          ({deptName})
                        </span>
                      )}
                      {!deptName && role.lab_section && (
                        <span className="ml-1 opacity-75">
                          ({role.lab_section.replace(/_/g, ' ')})
                        </span>
                      )}
                    </Badge>
                  );
                })}
              </div>
            ) : (
              <p className="text-muted-foreground text-sm">No roles assigned</p>
            )}
            <p className="text-xs text-muted-foreground mt-3">
              Contact an administrator to request role changes.
            </p>
          </CardContent>
        </Card>

        {/* Password Section */}
        <Card>
          <CardHeader>
            <CardTitle className="flex items-center gap-2">
              <Key className="h-5 w-5" />
              Change Password
            </CardTitle>
            <CardDescription>
              Update your password to keep your account secure
            </CardDescription>
          </CardHeader>
          <CardContent className="space-y-4">
            <div className="grid gap-2">
              <Label htmlFor="newPassword">New Password</Label>
              <p className="text-xs text-muted-foreground">At least 15 characters; use a unique passphrase.</p>
              <Input
                id="newPassword"
                type="password"
                value={newPassword}
                onChange={(e) => setNewPassword(e.target.value)}
                placeholder="Enter new password"
              />
              {passwordErrors.newPassword && (
                <p className="text-xs text-destructive">{passwordErrors.newPassword}</p>
              )}
            </div>
            
            <div className="grid gap-2">
              <Label htmlFor="confirmPassword">Confirm New Password</Label>
              <Input
                id="confirmPassword"
                type="password"
                value={confirmPassword}
                onChange={(e) => setConfirmPassword(e.target.value)}
                placeholder="Confirm new password"
              />
              {passwordErrors.confirmPassword && (
                <p className="text-xs text-destructive">{passwordErrors.confirmPassword}</p>
              )}
            </div>
            
            {verificationRequired && (
              <div className="grid gap-2">
                <p role="status" className="text-sm text-muted-foreground">
                  Verify your identity before changing your password.
                </p>
                <Button type="button" variant="outline" onClick={handleRequestVerification}
                  disabled={isSendingCode || isChangingPassword}>
                  {isSendingCode ? 'Sending...' : 'Send verification code'}
                </Button>
                <Label htmlFor="password-verification-code">Email verification code</Label>
                <Input id="password-verification-code" autoComplete="one-time-code"
                  value={verificationCode} onChange={(e) => setVerificationCode(e.target.value)}
                  disabled={isSendingCode || isChangingPassword} />
              </div>
            )}
            <Button 
              onClick={handlePasswordChange}
              disabled={isChangingPassword || isSendingCode || !newPassword || !confirmPassword ||
                (verificationRequired && !verificationCode.trim())}
            >
              {isChangingPassword ? (
                <>
                  <Loader2 className="h-4 w-4 mr-2 animate-spin" />
                  Updating...
                </>
              ) : (
                'Update Password'
              )}
            </Button>
          </CardContent>
        </Card>

        {/* Account Info */}
        <Card>
          <CardHeader>
            <CardTitle>Account Information</CardTitle>
          </CardHeader>
          <CardContent className="text-sm text-muted-foreground space-y-1">
            <p>Account created: {profile?.created_at ? new Date(profile.created_at).toLocaleDateString() : 'N/A'}</p>
            <p>Last updated: {profile?.updated_at ? new Date(profile.updated_at).toLocaleDateString() : 'N/A'}</p>
          </CardContent>
        </Card>
      </div>
    </>
  );
}
