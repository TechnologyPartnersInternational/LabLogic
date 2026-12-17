import { describe, expect, it, vi } from 'vitest';
import { completeRegistration, validLabSlug, type RegistrationTransport } from './registrationFlow';
const input = {email:'founder@synthetic.test', password:'synthetic-password',fullName:'Synthetic Founder',labName:' Synthetic Lab ',slug:'synthetic-lab'};
function transport(overrides: Partial<RegistrationTransport> = {}) {
  return {slugTaken:vi.fn(async()=>false),signUp:vi.fn(async()=>({userId:'actor',sessionUserId:'actor'})),
    currentUser:vi.fn(async()=> 'actor'), register:vi.fn(async()=> 'lab'),...overrides};
}
describe('recoverable laboratory registration (#11)',()=>{
  it('rejects occupied and invalid web names before creating any account',async()=>{
    const t=transport({slugTaken:vi.fn(async()=>true)});
    await expect(completeRegistration(input,t)).rejects.toThrow('already in use');
    expect(t.signUp).not.toHaveBeenCalled();expect(t.register).not.toHaveBeenCalled();
    await expect(completeRegistration({...input,slug:'-lab'},t)).rejects.toThrow('web name');
    expect(validLabSlug('ab')).toBe(true);expect(validLabSlug('a'.repeat(48))).toBe(true);
    expect(validLabSlug('a'.repeat(49))).toBe(false);expect(validLabSlug('lab-')).toBe(false);
  });
  it('stops on an unavailable preflight rather than creating a partial account',async()=>{
    const t=transport({slugTaken:vi.fn(async()=>{throw Error('unavailable')})});
    await expect(completeRegistration(input,t)).rejects.toThrow('unavailable');expect(t.signUp).not.toHaveBeenCalled();
  });
  it('waits for confirmation, without attempting an unauthenticated laboratory write',async()=>{
    const t=transport({signUp:vi.fn(async()=>({userId:'obfuscated-or-unconfirmed',sessionUserId:null}))});
    expect(await completeRegistration(input,t)).toEqual({kind:'confirm'});
    expect(t.currentUser).not.toHaveBeenCalled();expect(t.register).not.toHaveBeenCalled();
  });
  it('reuses a signed-in account after confirmation or a prior unsuccessful registration',async()=>{
    const t=transport();
    expect(await completeRegistration({...input,actor:'actor'},t)).toEqual({kind:'created',organizationId:'lab'});
    expect(t.signUp).not.toHaveBeenCalled();
    expect(t.register).toHaveBeenCalledWith('actor','Synthetic Lab','synthetic-lab');
  });
  it('binds the authenticated session to the intended account before writing',async()=>{
    const t=transport({currentUser:vi.fn(async()=> 'different')});
    await expect(completeRegistration(input,t)).rejects.toThrow('session changed');expect(t.register).not.toHaveBeenCalled();
  });
  it('refuses mismatched signup identities',async()=>{
    const t=transport({signUp:vi.fn(async()=>({userId:'actor',sessionUserId:'different'}))});
    await expect(completeRegistration(input,t)).rejects.toThrow('could not be verified');expect(t.register).not.toHaveBeenCalled();
  });
});
