export type UploadKind = 'avatar' | 'logo' | 'complianceDocument' | 'bulkUpload';

interface UploadRule {
  maxBytes: number;
  mimeTypes: string[];
  extensions: string[];
  typeLabel: string;
  accept: string;
}

const MB = 1024 * 1024;
const imageTypes = ['image/jpeg', 'image/png', 'image/webp'];
const imageExtensions = ['jpg', 'jpeg', 'png', 'webp'];

export const UPLOAD_RULES: Record<UploadKind, UploadRule> = {
  avatar: {
    maxBytes: 2 * MB,
    mimeTypes: imageTypes,
    extensions: imageExtensions,
    typeLabel: 'JPEG, PNG or WebP image',
    accept: imageTypes.join(','),
  },
  logo: {
    maxBytes: 2 * MB,
    mimeTypes: imageTypes,
    extensions: imageExtensions,
    typeLabel: 'JPEG, PNG or WebP image',
    accept: imageTypes.join(','),
  },
  complianceDocument: {
    maxBytes: 10 * MB,
    mimeTypes: ['application/pdf', 'image/jpeg', 'image/png'],
    extensions: ['pdf', 'jpg', 'jpeg', 'png'],
    typeLabel: 'PDF, JPEG or PNG file',
    accept: 'application/pdf,image/jpeg,image/png',
  },
  bulkUpload: {
    maxBytes: 5 * MB,
    mimeTypes: ['application/vnd.openxmlformats-officedocument.spreadsheetml.sheet', ''],
    extensions: ['xlsx'],
    typeLabel: 'Excel .xlsx file',
    accept: '.xlsx',
  },
};

export function fileExtension(name: string): string {
  const dot = name.lastIndexOf('.');
  return dot === -1 ? '' : name.slice(dot + 1).toLowerCase();
}

export function checkUpload(file: Pick<File, 'name' | 'size' | 'type'>, kind: UploadKind): string | null {
  const rule = UPLOAD_RULES[kind];
  if (!rule.extensions.includes(fileExtension(file.name)) || !rule.mimeTypes.includes(file.type)) {
    return `Please choose a ${rule.typeLabel}.`;
  }
  if (file.size > rule.maxBytes) {
    return `The file is ${(file.size / MB).toFixed(1)} MB. The limit is ${rule.maxBytes / MB} MB.`;
  }
  if (file.size === 0) {
    return 'The file is empty.';
  }
  return null;
}
