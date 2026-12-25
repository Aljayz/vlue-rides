const STD_PHONE_CHARS = /^[+\d\s().-]+$/;
const PH_MOBILE_NATIONAL = /^9\d{9}$/;

export function normalizePhPhone(input: string): string | null {
  if (typeof input !== 'string') {
    return null;
  }

  const trimmed = input.trim();
  if (trimmed.length === 0 || !STD_PHONE_CHARS.test(trimmed)) {
    return null;
  }

  let digits = trimmed.replace(/[\s().-]/g, '');

  if (digits.startsWith('+')) {
    if (!digits.startsWith('+63')) {
      return null;
    }
    digits = digits.slice(3);
  } else if (digits.startsWith('63') && digits.length === 12) {
    digits = digits.slice(2);
  } else if (digits.startsWith('0') && digits.length === 11) {
    digits = digits.slice(1);
  }

  if (!PH_MOBILE_NATIONAL.test(digits)) {
    return null;
  }

  return `+63${digits}`;
}
