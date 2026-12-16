import { errorMessage, isConflictError } from './errorMessage';

/** Only intentional application messages cross the mutation boundary. */
export class DraftSaveError extends Error {}

const rejectedCodes=new Set(['23505','23503','23502','23514','22P02','22007','22003','22001','22023','42501','PGRST301','PGRST302','P0001']);
export const UNCONFIRMED_DRAFT_SAVE='Save not confirmed. The whole batch may have committed or none of it. Your edits are retained; verify stored values before retrying.';
export function draftSaveErrorMessage(error:unknown):string{
  if(error instanceof DraftSaveError)return error.message;
  if(isConflictError(error))return 'A result changed or is no longer editable. No batch changes were committed. Review the latest stored values; your edits are retained.';
  const code=error&&typeof error==='object'?(error as {code?:unknown}).code:undefined;
  if(typeof code==='string'&&rejectedCodes.has(code)){
    const reason=errorMessage({code},'The draft batch was rejected. Check the values and workflow.');
    return reason+' No batch changes were committed; your edits are retained.';
  }
  // A lost response is not proof of rollback. Never automatically retry or show raw server details.
  return UNCONFIRMED_DRAFT_SAVE;
}
