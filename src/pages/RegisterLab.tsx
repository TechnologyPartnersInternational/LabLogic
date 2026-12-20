import { newPasswordError } from '@/lib/newPasswordPolicy';
import { providerErrorMessage } from '@/lib/errorMessage';
import { completeRegistration, RegistrationError, validLabSlug } from '@/lib/registrationFlow';
import { useState, useEffect, useRef } from "react";
import { Link } from "react-router-dom";
import { useNavigate } from "react-router-dom";
import { useAuth } from "@/hooks/useAuth";
import { supabase } from "@/integrations/supabase/client";
import { Button } from "@/components/ui/button";
import {
  Card,
  CardContent,
  CardDescription,
  CardHeader,
  CardTitle,
} from "@/components/ui/card";
import { Alert, AlertDescription } from "@/components/ui/alert";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Badge } from "@/components/ui/badge";
import {
  AlertCircle,
  Loader2,
  Eye,
  EyeOff,
  Upload,
  Check,
  ArrowRight,
  ArrowLeft,
  FlaskConical,
} from "lucide-react";
import { z } from "zod";
import { toast } from "sonner";
import { workspaceLabTemplates } from "@/data/workspaceLabTemplates";
import { decodeDepartmentGroups } from "@/lib/departmentIntegrity";
import '../components/landing/people.css';
import appLogo from "@/assets/lablogic-logo-transparent.png";
import { checkUpload, fileExtension, UPLOAD_RULES } from "@/lib/uploadLimits";

const emailSchema = z.string().trim().email("Invalid email address");

function generateSlug(name: string): string {
  return name
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-|-$/g, "")
    .slice(0, 48);
}

async function uploadLabLogo(orgId: string, file: File): Promise<boolean> {
  const filePath = `${orgId}/logo-${Date.now()}.${fileExtension(file.name)}`;
  const { error: uploadErr } = await supabase.storage
    .from("org-logos")
    .upload(filePath, file, { contentType: file.type });
  if (uploadErr) return false;
  const { data } = supabase.storage.from("org-logos").getPublicUrl(filePath);
  const { data: updated, error: updateErr } = await supabase
    .from("organizations")
    .update({ logo_url: data.publicUrl })
    .eq("id", orgId)
    .select("id");
  return !updateErr && (updated?.length ?? 0) > 0;
}

export default function RegisterLab() {
  const navigate = useNavigate();
  const { user, profile, loading, signOut } = useAuth();
  const [step, setStep] = useState(user ? 2 : 1);
  const [isSubmitting, setIsSubmitting] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [showPassword, setShowPassword] = useState(false);
  const [confirmationPending, setConfirmationPending] = useState(false);
  const [registered, setRegistered] = useState(false);
  const submitting = useRef(false);

  // Existing tenant members should never remain on the register flow
  useEffect(() => {
    if (!loading && user && profile?.organization_id && !isSubmitting && !registered) {
      navigate('/', { replace: true });
    }
  }, [loading, user, profile?.organization_id, navigate, isSubmitting, registered]);

  // Auto-skip step 1 if user becomes available later (e.g. after refresh)
  useEffect(() => {
    if (user && step === 1) {
      setStep(2);
    }
  }, [user, step]);

  // Step 1
  const [fullName, setFullName] = useState("");
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");

  // Step 2
  const [labName, setLabName] = useState("");
  const [slug, setSlug] = useState("");
  const [logoFile, setLogoFile] = useState<File | null>(null);
  const [logoPreview, setLogoPreview] = useState<string | null>(null);

  // Step 3
  const [selectedSuites, setSelectedSuites] = useState<string[]>([]);

  const handleLabNameChange = (val: string) => {
    setLabName(val);
    setSlug(generateSlug(val));
  };

  const handleLogoChange = (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    e.target.value = "";
    if (file) {
      const problem = checkUpload(file, "logo");
      if (problem) {
        setError(problem);
        return;
      }
      setError(null);
      setLogoFile(file);
      setLogoPreview(URL.createObjectURL(file));
    }
  };

  const validateStep1 = () => {
    setError(null);
    if (!fullName.trim() || fullName.trim().length < 2) {
      setError("Name must be at least 2 characters");
      return false;
    }
    try {
      emailSchema.parse(email);
    } catch {
      setError("Invalid email address");
      return false;
    }
    const passwordError = newPasswordError(password);
    if (passwordError) {
      setError(passwordError);
      return false;
    }
    return true;
  };

  const validateStep2 = () => {
    setError(null);
    if (!labName.trim() || labName.trim().length < 2) {
      setError("Lab name must be at least 2 characters");
      return false;
    }
    if (!validLabSlug(slug)) {
      setError("Enter 2–48 letters, numbers or hyphens, without a leading or trailing hyphen.");
      return false;
    }
    return true;
  };

  const handleSubmit = async () => {
    if (submitting.current || loading || registered || (confirmationPending && !user)) return;
    if (!selectedSuites.length) {
      setError("Please select a laboratory suite");
      return;
    }
    if (!validateStep2() || (!user && !validateStep1())) return;
    if (user && confirmationPending && user.email?.trim().toLowerCase() !== email.trim().toLowerCase()) {
      setError("Sign in with the email used to start this registration.");
      return;
    }
    submitting.current = true;
    setError(null);
    setIsSubmitting(true);
    try {
      const templates = workspaceLabTemplates.filter(t => selectedSuites.includes(t.id));
      if (templates.length !== selectedSuites.length) throw new RegistrationError("Select available starter packs.");
      const grouped = new Map<string, (typeof templates)[number]['departments'][number]>();
      for (const template of templates) for (const department of template.departments) {
        const previous=grouped.get(department.slug);
        const groups=[...(previous?.analyteGroups ?? []),...department.analyteGroups];
        grouped.set(department.slug,{...department,analyteGroups:[...new Map(groups.map(group=>[group.key,group])).values()]});
      }
      const departments = [...grouped.values()]
        .map(d => ({name:d.name,slug:d.slug,icon:d.icon,analyte_groups:decodeDepartmentGroups(d.analyteGroups)}));
      const outcome = await completeRegistration({
        actor:user?.id,email,password,fullName,labName,slug,
      }, {
        slugTaken:async (value) => {
          const {data,error:lookupError}=await supabase.rpc('get_org_by_slug',{_slug:value});
          if(lookupError || !data) throw new RegistrationError("Could not check the laboratory web name. Check your connection and retry.");
          return data.length>0;
        },
        signUp:async (address,secret,name) => {
          const {data,error:signupError}=await supabase.auth.signUp({
            email:address,password:secret,
            options:{data:{full_name:name},emailRedirectTo:window.location.origin+'/register-lab'},
          });
          if(signupError)throw signupError;
          return {userId:data.user?.id??null,sessionUserId:data.session?.user.id??null};
        },
        currentUser:async()=>{
          const {data,error:authError}=await supabase.auth.getUser();
          if(authError)throw authError;
          return data.user?.id??null;
        },
        register:async(actor,name,value)=>{
          const {data,error:rpcError}=await supabase.rpc('register_laboratory_workspace',{
            _user_id:actor,_org_name:name,_org_slug:value,_packs:selectedSuites,_departments:departments,
          });
          if(rpcError)throw rpcError;
          return data;
        },
      });
      setPassword("");
      if(outcome.kind==='confirm'){
        setConfirmationPending(true);
        return;
      }
      setRegistered(true);
      // Branding is optional and outside the atomic registration transaction.
      if(logoFile){
        try {
          if(!(await uploadLabLogo(outcome.organizationId,logoFile))) throw new Error('Logo upload incomplete');
        } catch {
          toast.warning("Your laboratory was created, but the logo could not be uploaded. Add it later in Profile Settings.");
        }
      }
      toast.success("Laboratory registered successfully!");
    } catch (err: unknown) {
      setError(err instanceof RegistrationError ? err.message : providerErrorMessage(err,
        "Laboratory registration was not confirmed. If your account was created, sign in again to check your workspace before retrying."));
    } finally {
      submitting.current = false;
      setIsSubmitting(false);
    }
  };

  return (
    <div className="ll-public ll-account min-h-screen flex items-center justify-center p-4">
      <div className="w-full max-w-lg">
        <div className="text-center mb-6">
          <img
            src={appLogo}
            alt="LabLogic"
            className="h-14 w-auto mx-auto mb-2"
          />
          <p className="text-sm text-muted-foreground">
            Register your laboratory
          </p>
          {user && (
            <div className="mt-4 p-3 bg-muted/50 rounded-lg border text-sm flex items-center justify-between">
              <span className="text-muted-foreground">
                Signed in as{" "}
                <strong className="text-foreground">{user.email}</strong>
              </span>
              <Button variant="outline" size="sm" disabled={isSubmitting} onClick={() => signOut()}>
                Sign Out
              </Button>
            </div>
          )}
        </div>

        {/* Step indicator */}
        <div className="flex items-center justify-center gap-2 mb-6">
          {[1, 2, 3].map((s) => (
            <div key={s} className="flex items-center gap-2">
              <div
                className={`w-8 h-8 rounded-full flex items-center justify-center text-sm font-medium transition-colors ${
                  step === s
                    ? "bg-primary text-primary-foreground"
                    : step > s
                      ? "bg-primary/20 text-primary"
                      : "bg-muted text-muted-foreground"
                }`}
              >
                {step > s ? <Check className="w-4 h-4" /> : s}
              </div>
              {s < 3 && (
                <div
                  className={`w-8 h-0.5 ${step > s ? "bg-primary" : "bg-muted"}`}
                />
              )}
            </div>
          ))}
        </div>

        <Card className="shadow-lg">
          <CardHeader className="pb-4">
            <CardTitle className="text-lg">
              {step === 1
                ? "Your Details"
                : step === 2
                  ? "Lab Details"
                  : "Choose Starter Packs"}
            </CardTitle>
            <CardDescription>
              {step === 1
                ? "Create your administrator account"
                : step === 2
                  ? "Set up your laboratory identity"
                  : "Select one or more industries. You can install additional packs later."}
            </CardDescription>
          </CardHeader>
          <CardContent>
            {error && (
              <Alert variant="destructive" className="mb-4">
                <AlertCircle className="h-4 w-4" />
                <AlertDescription>{error}</AlertDescription>
              </Alert>
            )}

            {registered ? (
              <div className="space-y-4">
                <p role="status">Your laboratory and selected starter departments have been created. Open your workspace to continue.</p>
                <Button asChild className="w-full" disabled={isSubmitting}><a href="/">Open laboratory</a></Button>
              </div>
            ) : <>
            {confirmationPending && !user && <Alert className="mb-4"><AlertDescription>Check your email to confirm your account, then return to registration. If you already have an account, sign in. No laboratory has been created yet. You can resume with that account.</AlertDescription><Link to="/auth" className="underline text-sm">Sign in</Link></Alert>}
            {step === 1 && (
              <div className="space-y-4">
                <div className="space-y-2">
                  <Label htmlFor="register-full-name">Full Name</Label>
                  <Input
                    id="register-full-name"
                    placeholder="Dr. Jane Smith"
                    value={fullName}
                    onChange={(e) => setFullName(e.target.value)}
                  />
                </div>
                <div className="space-y-2">
                  <Label htmlFor="register-email">Work Email</Label>
                  <Input
                    id="register-email"
                    type="email"
                    placeholder="jane@lab.com"
                    value={email}
                    onChange={(e) => setEmail(e.target.value)}
                  />
                </div>
                <div className="space-y-2">
                  <Label htmlFor="register-password">Password</Label>
                  <div className="relative">
                    <Input
                      id="register-password"
                    type={showPassword ? "text" : "password"}
                      placeholder="••••••••"
                      value={password}
                      onChange={(e) => setPassword(e.target.value)}
                      className="pr-10"
                    />
                    <button
                      type="button"
                      onClick={() => setShowPassword(!showPassword)}
                      className="absolute right-3 top-1/2 -translate-y-1/2 text-muted-foreground hover:text-foreground"
                    >
                      {showPassword ? (
                        <EyeOff className="h-4 w-4" />
                      ) : (
                        <Eye className="h-4 w-4" />
                      )}
                    </button>
                  </div>
                  <p className="text-xs text-muted-foreground">
                    At least 8 characters; avoid common passwords
                  </p>
                </div>
                <Button
                  className="w-full"
                  onClick={() => validateStep1() && setStep(2)}
                >
                  Next <ArrowRight className="w-4 h-4 ml-2" />
                </Button>
              </div>
            )}

            {step === 2 && (
              <div className="space-y-4">
                <div className="space-y-2">
                  <Label htmlFor="register-lab-name">Laboratory Name</Label>
                  <Input
                    id="register-lab-name"
                    placeholder="Acme Environmental Labs"
                    value={labName}
                    onChange={(e) => handleLabNameChange(e.target.value)}
                  />
                </div>
                <div className="space-y-2">
                  <Label htmlFor="register-slug">URL Slug</Label>
                  <div className="flex items-center gap-1 text-sm text-muted-foreground">
                    <span>/join/</span>
                    <Input
                      id="register-slug"
                    value={slug}
                      onChange={(e) =>
                        setSlug(
                          e.target.value
                            .toLowerCase()
                            .replace(/[^a-z0-9-]/g, ""),
                        )
                      }
                      className="flex-1"
                    />
                  </div>
                </div>
                <div className="space-y-2">
                  <Label>Logo (optional)</Label>
                  <div className="flex items-center gap-4">
                    {logoPreview ? (
                      <img
                        src={logoPreview}
                        alt="Logo preview"
                        className="w-16 h-16 object-contain rounded border"
                      />
                    ) : (
                      <div className="w-16 h-16 rounded border border-dashed flex items-center justify-center text-muted-foreground">
                        <FlaskConical className="w-6 h-6" />
                      </div>
                    )}
                    <label className="cursor-pointer">
                      <input
                        type="file"
                        accept={UPLOAD_RULES.logo.accept}
                        onChange={handleLogoChange}
                        className="hidden"
                      />
                      <div className="flex items-center gap-2 px-3 py-2 border rounded-md text-sm hover:bg-muted transition-colors">
                        <Upload className="w-4 h-4" /> Upload
                      </div>
                    </label>
                  </div>
                </div>
                <div className="flex gap-2">
                  {!user && (
                    <Button
                      variant="outline"
                      onClick={() => setStep(1)}
                      className="flex-1"
                    >
                      <ArrowLeft className="w-4 h-4 mr-2" /> Back
                    </Button>
                  )}
                  <Button
                    className="flex-1"
                    onClick={() => validateStep2() && setStep(3)}
                  >
                    Next <ArrowRight className="w-4 h-4 ml-2" />
                  </Button>
                </div>
              </div>
            )}

            {step === 3 && (
              <div className="space-y-4">
                <div className="grid gap-3 max-h-[55vh] overflow-y-auto pr-1">
                  {workspaceLabTemplates.map((t) => (
                    <button
                      key={t.id}
                      type="button"
                      disabled={isSubmitting}
                      aria-pressed={selectedSuites.includes(t.id)}
                      onClick={() => setSelectedSuites(prev => prev.includes(t.id) ? prev.filter(id => id !== t.id) : [...prev,t.id])}
                      className={`w-full text-left p-4 rounded-lg border-2 transition-colors ${
                        selectedSuites.includes(t.id)
                          ? "border-primary bg-primary/5"
                          : "border-border hover:border-primary/40"
                      }`}
                    >
                      <div className="flex items-center justify-between mb-1">
                        <span className="font-medium text-sm">{t.name}</span>
                        <Badge variant="secondary" className="text-xs">
                          {selectedSuites.includes(t.id) ? "Selected" : "Select"}
                        </Badge>
                      </div>
                      <p className="text-xs text-muted-foreground">
                        {t.description}
                      </p>
                      <div className="flex flex-wrap gap-1 mt-2">
                        {t.departments.map((d) => (
                          <Badge
                            key={d.slug}
                            variant="outline"
                            className="text-xs"
                          >
                            {d.name}
                          </Badge>
                        ))}
                      </div>
                    </button>
                  ))}
                </div>
                <div className="flex gap-2">
                  <Button
                    variant="outline"
                    onClick={() => setStep(2)}
                    disabled={isSubmitting}
                    className="flex-1"
                  >
                    <ArrowLeft className="w-4 h-4 mr-2" /> Back
                  </Button>
                  <Button
                    className="flex-1"
                    onClick={handleSubmit}
                    disabled={loading || isSubmitting || !selectedSuites.length || (confirmationPending && !user)}
                  >
                    {isSubmitting ? (
                      <>
                        <Loader2 className="w-4 h-4 mr-2 animate-spin" />{" "}
                        Creating...
                      </>
                    ) : (
                      "Register Laboratory"
                    )}
                  </Button>
                </div>
              </div>
            )}

            {step === 1 && (
              <p className="text-center text-sm text-muted-foreground mt-4">
                Already have an account?{" "}
                <Link to="/auth" className="text-primary hover:underline">
                  Sign in
                </Link>
              </p>
            )}
            </>}
          </CardContent>
        </Card>
      </div>
    </div>
  );
}
