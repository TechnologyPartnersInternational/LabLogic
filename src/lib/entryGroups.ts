/** Apply laboratory-specific tab order and labels without rewriting stored parameter groups. */
export type EntryGroup = {key:string;label:string};
export function orderedEntryGroups(actualKeys: readonly string[], configured: readonly EntryGroup[]): EntryGroup[] {
  const keys = [...new Set(actualKeys)];
  const normalized = (value: string) => value.trim().toLowerCase().replace(/[^a-z0-9]+/g, '_').replace(/^_|_$/g, '');
  const choices = keys.map(key => {
    const exact = configured.filter(group => group.key === key || group.label === key);
    const normalizedKey = normalized(key);
    const matches = exact.length ? exact : normalizedKey ? configured.filter(group => normalized(group.key) === normalizedKey || normalized(group.label) === normalizedKey) : [];
    return matches.length === 1 ? configured.indexOf(matches[0]) : -1;
  });
  return keys.map((key, index) => {
    const match = choices[index];
    // Preserve distinct stored group identities. If two match a single
    // configuration, neither can be relabelled as though they were one.
    const unique = match >= 0 && choices.filter(choice => choice === match).length === 1;
    return {key, label: unique ? configured[match].label : key, order: unique ? match : configured.length};
  }).sort((a, b) => a.order - b.order || a.key.localeCompare(b.key)).map(({key,label}) => ({key,label}));
}

/** Retain catalogue keys on ordinary label-list edits or reorder. New labels add new groups. */
export function departmentGroupDraft(labels: readonly string[], previous: readonly EntryGroup[]): EntryGroup[] {
  return labels.map(label => {
    const existing = previous.filter(group => group.label === label);
    if (existing.length > 1) throw new Error('Ambiguous existing group label');
    return {key: existing[0]?.key ?? label.toLowerCase().replace(/[^a-z0-9]+/g, '_').replace(/^_|_$/g, ''), label};
  });
}
