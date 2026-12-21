import { newPasswordError } from '@/lib/newPasswordPolicy';
import { useEffect, useRef, useState } from 'react';
import { Link, useParams, useSearchParams } from 'react-router-dom';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from '@/hooks/useAuth';
import { providerErrorMessage } from '@/lib/errorMessage';
import { Button } from '@/components/ui/button';
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card';
import { Alert, AlertDescription } from '@/components/ui/alert';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { Badge } from '@/components/ui/badge';
import { Loader2 } from 'lucide-react';
import appLogo from '@/assets/lablogic-logo.png';

const roleLabels: Record<string,string> = {
  wet_chemistry_analyst: 'Wet Chemistry Analyst', instrumentation_analyst: 'Instrumentation Analyst',
  microbiology_analyst: 'Microbiology Analyst', lab_supervisor: 'Lab Supervisor',
  qa_officer: 'QA Officer', admin: 'Administrator',
};
type InvitationRole = {role:string; departmentId?:string; departmentName?:string};
type Invitation = {id:string; email:string; roles:InvitationRole[]; organization_id:string; name:string; slug:string};
function invitedRoleLabel(r: InvitationRole): string {
  if (r.departmentId) {
    const role = r.role.endsWith('_analyst') ? 'Analyst' : roleLabels[r.role] || r.role;
    return role + ' (' + (r.departmentName || 'Department unavailable') + ')';
  }
  return roleLabels[r.role] || r.role;
}
const matchingEmail = (a:string|null|undefined,b:string) => a?.trim().toLowerCase() === b.trim().toLowerCase();

export default function JoinOrganization() {
  const { orgSlug } = useParams<{orgSlug:string}>();
  const [params] = useSearchParams();
  const token = params.get('token');
  return <JoinSession key={JSON.stringify([orgSlug,token])} slug={orgSlug} token={token}/>;
}

function JoinSession({slug,token}:{slug?:string;token:string|null}) {
  const {user, loading: authLoading} = useAuth();
  const [invite,setInvite] = useState<Invitation|null>(null);
  const [name,setName] = useState('');
  const [loading,setLoading] = useState(true);
  const [error,setError] = useState('');
  const [notice,setNotice] = useState('');
  const [mode,setMode] = useState<'create'|'signin'>('create');
  const [password,setPassword] = useState('');
  const [fullName,setFullName] = useState('');
  const [busy,setBusy] = useState(false);
  const [joined,setJoined] = useState(false);
  const inFlight=useRef(false);
  const active=useRef(false);
  useEffect(()=>{
    active.current=true;
    let cancelled=false;
    async function read(){
      try {
        if (!token) {
          if (slug) {
            const {data,error: lookupError}=await supabase.rpc('get_org_by_slug',{_slug:slug});
            if(lookupError)throw lookupError;
            if (!cancelled) setName(data?.[0]?.name??'');
          }
          if (!cancelled) setError('An invitation link is required to join a laboratory.');
          return;
        }
        const {data,error: lookupError}=await supabase.rpc('get_invitation_context',{_token:token,...(slug?{_slug:slug}:{})});
        if(lookupError)throw lookupError;
        if(cancelled)return;
        const row=data?.[0];
        const invalidInvitation = 'This invitation is invalid, expired, already used or does not belong to this laboratory.';
        if (!row || !Array.isArray(row.roles) || !row.roles.length) {
          setError(invalidInvitation);
          return;
        }
        const roles: Invitation['roles'] = [];
        for (const item of row.roles) {
          if (!item || typeof item !== 'object' || Array.isArray(item) || typeof item.role !== 'string') {
            setError(invalidInvitation);
            return;
          }
          roles.push({
            role: item.role,
            ...(typeof item.department_id === 'string' && item.department_id ? {
              departmentId: item.department_id,
              departmentName: typeof item.department_name === 'string' && item.department_name.trim()
                ? item.department_name : undefined,
            } : {}),
          });
        }
        setInvite({ id: row.id, email: row.email, roles, organization_id: row.organization_id, name: row.name, slug: row.slug });
        setName(row.name);
      } catch {
        if(!cancelled)setError('Invitation could not be loaded. Check the link and try again.');
      } finally { if(!cancelled)setLoading(false); }
    }
    void read();
    return ()=>{cancelled=true;active.current=false;};
  },[slug,token]);

  async function accept(id:string,email:string|undefined) {
    if(!invite || !token || !matchingEmail(email,invite.email)) throw new Error('Use the account named on this invitation.');
    const {data,error:acceptError}=await supabase.rpc('accept_invitation',{_token:token,_user_id:id});
    if(acceptError)throw acceptError;
    if(data!==true)throw new Error('Invitation is no longer available.');
    if(active.current){setJoined(true);setPassword('');}
  }

  async function run(action:()=>Promise<void>,fallback:string) {
    if(inFlight.current || !active.current)return;
    inFlight.current=true;setBusy(true);setError('');setNotice('');
    try {await action();}
    catch(err){if(active.current)setError(providerErrorMessage(err,fallback));}
    finally {inFlight.current=false;if(active.current)setBusy(false);}
  }

  function submit(e:React.FormEvent) {
    e.preventDefault();
    if(!invite || authLoading || user || !password || busy)return;
    if(mode==='create') {
      const passwordError = newPasswordError(password);
      if(passwordError){setError(passwordError);return;}
    }
    void run(async()=>{
      if(mode==='signin'){
        const {data,error:signInError}=await supabase.auth.signInWithPassword({email:invite.email,password});
        if(signInError)throw signInError;
        if(!data.session || !data.user)throw new Error('Sign-in not confirmed.');
        await accept(data.user.id,data.user.email);
      } else {
        const returnPath='/join/'+encodeURIComponent(invite.slug)+'?'+new URLSearchParams({token:token!}).toString();
        const {data,error:signupError}=await supabase.auth.signUp({
          email:invite.email,password,options:{data:{full_name:fullName.trim()||undefined},emailRedirectTo:window.location.origin+returnPath},
        });
        if(signupError)throw signupError;
        // A signup response without a session (including email confirmation
        // and obfuscated existing-account responses) never consumes a token.
        if(!data.session || !data.user){
          if(active.current){setPassword('');setMode('signin');setNotice('Check your email to confirm a new account, then reopen this invitation. If you already have an account, sign in here.');}
          return;
        }
        await accept(data.user.id,data.user.email);
      }
    },'Could not join the laboratory. Check your sign-in details, invitation status, and whether your account already belongs to another laboratory.');
  }

  return <div className="min-h-screen flex items-center justify-center bg-background p-4">
    <div className="w-full max-w-md">
      <img src={appLogo} alt="LabLogic" className="h-20 w-auto mx-auto mb-4 object-contain"/>
      <Card>
        <CardHeader>
          <CardTitle>{name||'Join a laboratory'}</CardTitle>
          <CardDescription>{joined?'Invitation accepted':invite?'Accept the invitation using your own account':'Laboratory invitation'}</CardDescription>
        </CardHeader>
        <CardContent className="space-y-4">
          {(loading||authLoading)&&!joined?<Loader2 aria-label="Loading invitation" className="animate-spin mx-auto"/>:joined?
            <><p role="status">Invitation accepted. Your laboratory workspace is ready.</p><Button asChild className="w-full"><a href="/">Open laboratory</a></Button></>:
            <>
              {error&&<Alert variant="destructive"><AlertDescription>{error}</AlertDescription></Alert>}
              {notice&&<p role="status">{notice}</p>}
              {!invite?<Button asChild variant="outline"><Link to="/auth">Go to sign in</Link></Button>:
                <>
                  <div className="flex flex-wrap gap-1">{invite.roles.map((r,i)=><Badge key={i} variant="secondary">{invitedRoleLabel(r)}</Badge>)}</div>
                  <p className="text-sm">Invited email: <strong>{invite.email}</strong></p>
                  {user ? matchingEmail(user.email,invite.email) ?
                    <Button className="w-full" disabled={busy} onClick={()=>void run(()=>accept(user.id,user.email),
                      'Could not accept this invitation. Check whether your account belongs to another laboratory, or ask your administrator for a new link.')}>Accept invitation</Button> :
                    <><p role="alert">You are signed in with a different account. Sign out to use the invited email address.</p>
                    <Button variant="outline" disabled={busy} onClick={()=>void run(async()=>{
                      const {error:signOutError}=await supabase.auth.signOut({scope:'local'});
                      if(signOutError)throw signOutError;
                    },'Could not sign out. Try again before accepting the invitation.')}>Sign out of this account</Button></>:
                    <form onSubmit={submit} className="space-y-4">
                      {mode==='create'&&<div><Label htmlFor="join-name">Full name</Label><Input id="join-name" autoComplete="name" value={fullName} onChange={e=>setFullName(e.target.value)} disabled={busy}/></div>}
                      <div><Label htmlFor="join-password">Password</Label><Input id="join-password" type="password" autoComplete={mode==='create'?'new-password':'current-password'} required value={password} onChange={e=>setPassword(e.target.value)} disabled={busy}/></div>
                      <Button type="submit" disabled={busy} className="w-full">{mode==='create'?'Create account and join':'Sign in and join'}</Button>
                      <Button type="button" variant="ghost" disabled={busy} className="w-full" onClick={()=>{setPassword('');setError('');setNotice('');setMode(mode==='create'?'signin':'create');}}>{mode==='create'?'Already have an account? Sign in':'Need an account? Register'}</Button>
                    </form>}
                </>}
            </>}
        </CardContent>
      </Card>
    </div>
  </div>;
}
