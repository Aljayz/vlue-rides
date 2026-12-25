import type { TokenVerifier } from '../../../packages/server/src/token-verifier.ts';

const JWKS_URL =
  'https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com';
const KEY_REFRESH_MIN_INTERVAL_MS = 60_000;
const DEFAULT_CACHE_SECONDS = 3600;

interface RsaJwk {
  kid: string;
  kty: 'RSA';
  n: string;
  e: string;
  alg: string;
}

interface KeyCache {
  keys: Map<string, RsaJwk>;
  expiresAt: number;
  refreshedAt: number;
}

type JwtHeader = { alg?: unknown; kid?: unknown };
type JwtPayload = { sub?: unknown; aud?: unknown; iss?: unknown; exp?: unknown };

export interface FirebaseVerifierOptions {
  projectId: string;
  fetchImpl?: typeof fetch;
  nowSeconds?: () => number;
}

function parseMaxAge(cacheControl: string | null): number {
  if (cacheControl === null) {
    return DEFAULT_CACHE_SECONDS;
  }
  const match = /max-age=(\d+)/i.exec(cacheControl);
  if (!match?.[1]) {
    return DEFAULT_CACHE_SECONDS;
  }
  const seconds = Number(match[1]);
  return Number.isFinite(seconds) && seconds > 0 ? seconds : DEFAULT_CACHE_SECONDS;
}

function decodeBase64Url(value: string): Uint8Array {
  const base64 = value.replace(/-/g, '+').replace(/_/g, '/');
  const padding = base64.length % 4 === 0 ? '' : '='.repeat(4 - (base64.length % 4));
  const binary = atob(base64 + padding);
  const bytes = new Uint8Array(binary.length);
  for (let index = 0; index < binary.length; index += 1) {
    bytes[index] = binary.charCodeAt(index);
  }
  return bytes;
}

function parseJsonPart<T>(encoded: string): T {
  let parsed: unknown;
  try {
    parsed = JSON.parse(new TextDecoder().decode(decodeBase64Url(encoded))) as unknown;
  } catch {
    throw new Error('Malformed token');
  }
  if (parsed === null || typeof parsed !== 'object' || Array.isArray(parsed)) {
    throw new Error('Malformed token');
  }
  return parsed as T;
}

export function createFirebaseVerifier(options: FirebaseVerifierOptions): TokenVerifier {
  const fetchImpl = options.fetchImpl ?? fetch;
  const nowSeconds = options.nowSeconds ?? (() => Math.floor(Date.now() / 1000));
  let cache: KeyCache | null = null;

  async function loadKeys(force: boolean): Promise<Map<string, RsaJwk>> {
    const nowMs = Date.now();
    if (!force && cache !== null && nowMs < cache.expiresAt) {
      return cache.keys;
    }

    const response = await fetchImpl(JWKS_URL);
    if (!response.ok) {
      throw new Error('Unable to load Google public keys');
    }
    const payload = (await response.json()) as { keys?: unknown };
    if (!Array.isArray(payload.keys)) {
      throw new Error('Invalid Google public key response');
    }

    const keys = new Map<string, RsaJwk>();
    for (const item of payload.keys) {
      if (item === null || typeof item !== 'object') {
        continue;
      }
      const key = item as Record<string, unknown>;
      if (
        typeof key.kid === 'string' &&
        key.kty === 'RSA' &&
        typeof key.n === 'string' &&
        typeof key.e === 'string'
      ) {
        keys.set(key.kid, {
          kid: key.kid,
          kty: 'RSA',
          n: key.n,
          e: key.e,
          alg: typeof key.alg === 'string' ? key.alg : 'RS256',
        });
      }
    }

    const maxAge = parseMaxAge(response.headers.get('cache-control'));
    cache = { keys, expiresAt: nowMs + maxAge * 1000, refreshedAt: nowMs };
    return keys;
  }

  return {
    async verify(idToken: string): Promise<{ uid: string }> {
      const parts = idToken.split('.');
      const encodedHeader = parts[0];
      const encodedPayload = parts[1];
      const encodedSignature = parts[2];
      if (parts.length !== 3 || !encodedHeader || !encodedPayload || !encodedSignature) {
        throw new Error('Malformed token');
      }

      const header = parseJsonPart<JwtHeader>(encodedHeader);
      const payload = parseJsonPart<JwtPayload>(encodedPayload);
      if (header.alg !== 'RS256' || typeof header.kid !== 'string') {
        throw new Error('Unsupported token header');
      }

      let keys = await loadKeys(false);
      let key = keys.get(header.kid);
      if (
        key === undefined &&
        cache !== null &&
        Date.now() - cache.refreshedAt > KEY_REFRESH_MIN_INTERVAL_MS
      ) {
        keys = await loadKeys(true);
        key = keys.get(header.kid);
      }
      if (key === undefined) {
        throw new Error('Unknown signing key');
      }

      const cryptoKey = await crypto.subtle.importKey(
        'jwk',
        { kty: key.kty, n: key.n, e: key.e, alg: key.alg },
        { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
        false,
        ['verify'],
      );
      const valid = await crypto.subtle.verify(
        'RSASSA-PKCS1-v1_5',
        cryptoKey,
        decodeBase64Url(encodedSignature),
        new TextEncoder().encode(`${encodedHeader}.${encodedPayload}`),
      );
      if (!valid) {
        throw new Error('Invalid signature');
      }

      if (typeof payload.sub !== 'string' || payload.sub.length === 0) {
        throw new Error('Invalid subject');
      }
      if (payload.aud !== options.projectId) {
        throw new Error('Invalid audience');
      }
      if (payload.iss !== `https://securetoken.google.com/${options.projectId}`) {
        throw new Error('Invalid issuer');
      }
      if (typeof payload.exp !== 'number' || payload.exp <= nowSeconds()) {
        throw new Error('Token expired');
      }

      return { uid: payload.sub };
    },
  };
}
