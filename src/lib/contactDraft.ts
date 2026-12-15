type ContactDraft = { name: string; email: string; lab: string; message: string };

/** Explicitly prepare a local draft, not an application-side submission.
 * The recipient and subject are fixed; all user text stays in the encoded body. */
export function buildContactDraft(fields: ContactDraft): string {
  const body = [
    'Name: ' + fields.name.trim(),
    'Email: ' + fields.email.trim(),
    'Laboratory: ' + fields.lab.trim(),
    '',
    fields.message.trim(),
  ].join('\r\n').replace(/\r\n|\r|\n/g, '\r\n');
  return 'mailto:hello@lablogic.app?subject=' + encodeURIComponent('LabLogic enquiry') + '&body=' + encodeURIComponent(body);
}
