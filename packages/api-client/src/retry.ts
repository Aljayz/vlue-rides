const BASE_RETRY_DELAY_MS = 1000;
const MAX_RETRY_AFTER_MS = 30_000;

export function retryDelayMs(retryNumber: number, random: () => number): number {
  const base = BASE_RETRY_DELAY_MS * 2 ** (retryNumber - 1);
  return Math.round(base * (1 + clamp(random()) * 0.5));
}

export function retryAfterMs(header: string | null): number | null {
  if (header === null) {
    return null;
  }
  const value = header.trim();
  if (!/^\d+$/.test(value)) {
    return null;
  }
  return Math.min(Number(value) * 1000, MAX_RETRY_AFTER_MS);
}

export function shouldRetryStatus(status: number): boolean {
  return status === 429 || status >= 500;
}

function clamp(value: number): number {
  if (!Number.isFinite(value)) {
    return 0;
  }
  return Math.min(Math.max(value, 0), 1);
}
