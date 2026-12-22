type ContactDraft = { name: string; email: string; lab: string; message: string };

/** Explicitly prepare a local draft, not an application-side submission.
 * The recipient and subject are fixed; all user text stays in the encoded body. */
export function buildContactMessage(fields: ContactDraft): string {
  return [
    'Name: ' + fields.name.trim(),
    'Email: ' + fields.email.trim(),
    'Laboratory: ' + fields.lab.trim(),
    '',
    fields.message.trim(),
  ].join('\r\n').replace(/\r\n|\r|\n/g, '\r\n');
}

export function buildContactDraft(fields: ContactDraft): string {
  return 'mailto:hello@lablogic.app?subject=' + encodeURIComponent('LabLogic enquiry') + '&body=' + encodeURIComponent(buildContactMessage(fields));
}

/** Long or malformed mailto URIs are not reliably supported by external mail
 * clients. Keep the entire message available for manual copying instead. */
export function prepareContactEnquiry(fields: ContactDraft):
  {ok:true; body:string; url:string|null} | {ok:false; message:string} {
  if (!fields.name.trim() || !fields.message.trim()) {
    return {ok:false,message:'Enter your name and enquiry before preparing the email.'};
  }
  if (!/^[^\s@]+@[^\s@]+$/.test(fields.email.trim())) {
    return {ok:false,message:'Enter a valid work email address.'};
  }
  const body=buildContactMessage(fields);
  try {
    const url=buildContactDraft(fields);
    // Conservative UI choice, not a universal URI or mail-provider limit.
    return {ok:true,body,url:url.length<=1800?url:null};
  } catch {
    return {ok:true,body,url:null};
  }
}
