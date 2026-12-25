import type { webcrypto } from 'node:crypto';
import { beforeAll, describe, expect, it, vi } from 'vitest';
import { createFirebaseVerifier } from '../../../supabase/functions/_shared/firebase-verifier.ts';

const PROJECT_ID = 'demo-vlue-rides';
const JWKS_URL =
  'https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com';
const NOW_SECONDS = 1_800_000_000;

let signingKey: webcrypto.CryptoKey;
let otherSigningKey: webcrypto.CryptoKey;
let publicJwk: Record<string, unknown>;

async function generateRsaKeyPair(): Promise<webcrypto.CryptoKeyPair> {
  const pair = await crypto.subtle.generateKey(
    {
      name: 'RSASSA-PKCS1-v1_5',
      modulusLength: 2048,
      publicExponent: new Uint8Array([1, 0, 1]),
      hash: 'SHA-256',
    },
    true,
    ['sign', 'verify'],
  );
  return pair as webcrypto.CryptoKeyPair;
}

function encodePart(value: string): string {
  return Buffer.from(value, 'utf8').toString('base64url');
}

function encodeJson(value: unknown): string {
  return encodePart(JSON.stringify(value));
}

function validClaims(overrides: Record<string, unknown> = {}): Record<string, unknown> {
  return {
    sub: 'firebase-user-1',
    aud: PROJECT_ID,
    iss: `https://securetoken.google.com/${PROJECT_ID}`,
    exp: NOW_SECONDS + 3600,
    iat: NOW_SECONDS,
    ...overrides,
  };
}

async function signToken(
  payload: Record<string, unknown>,
  options: { header?: Record<string, unknown>; key?: webcrypto.CryptoKey } = {},
): Promise<string> {
  const header = options.header ?? { alg: 'RS256', kid: 'test-key-1', typ: 'JWT' };
  const encodedHeader = encodeJson(header);
  const encodedPayload = encodeJson(payload);
  const signature = await crypto.subtle.sign(
    { name: 'RSASSA-PKCS1-v1_5' },
    options.key ?? signingKey,
    new TextEncoder().encode(`${encodedHeader}.${encodedPayload}`),
  );
  return `${encodedHeader}.${encodedPayload}.${Buffer.from(signature).toString('base64url')}`;
}

function mockGoogleKeys(
  keys: unknown[] = [publicJwk],
  options: { status?: number; cacheControl?: string } = {},
) {
  const fetchMock = vi.fn(async (_url: string) =>
    new Response(JSON.stringify({ keys }), {
      status: options.status ?? 200,
      headers: {
        'content-type': 'application/json',
        'cache-control': options.cacheControl ?? 'public, max-age=3600',
      },
    }),
  );
  const verifier = createFirebaseVerifier({
    projectId: PROJECT_ID,
    fetchImpl: fetchMock as unknown as typeof fetch,
    nowSeconds: () => NOW_SECONDS,
  });
  return { fetchMock, verifier };
}

beforeAll(async () => {
  const pair = await generateRsaKeyPair();
  signingKey = pair.privateKey;
  const exported = await crypto.subtle.exportKey('jwk', pair.publicKey);
  publicJwk = { ...exported, kid: 'test-key-1', alg: 'RS256', use: 'sig' };
  otherSigningKey = (await generateRsaKeyPair()).privateKey;
});

describe('createFirebaseVerifier', () => {
  it('verifies a signed token and returns the Firebase uid', async () => {
    const { fetchMock, verifier } = mockGoogleKeys();
    const token = await signToken(validClaims());

    await expect(verifier.verify(token)).resolves.toEqual({ uid: 'firebase-user-1' });
    expect(fetchMock).toHaveBeenCalledTimes(1);
    expect(fetchMock).toHaveBeenCalledWith(JWKS_URL);
  });

  it('caches the mocked Google public keys across verifications', async () => {
    const { fetchMock, verifier } = mockGoogleKeys();
    const token = await signToken(validClaims());

    await verifier.verify(token);
    await verifier.verify(token);

    expect(fetchMock).toHaveBeenCalledTimes(1);
  });

  it('rejects a token signed by a different key', async () => {
    const { verifier } = mockGoogleKeys();
    const token = await signToken(validClaims(), { key: otherSigningKey });

    await expect(verifier.verify(token)).rejects.toThrow('Invalid signature');
  });

  it('rejects a token whose payload changed after signing', async () => {
    const { verifier } = mockGoogleKeys();
    const token = await signToken(validClaims());
    const [header, payload, signature] = token.split('.');
    if (!header || !payload || !signature) {
      throw new Error('Unexpected test token shape');
    }

    const tampered = `${header}.${encodeJson(validClaims({ sub: 'attacker' }))}.${signature}`;
    await expect(verifier.verify(tampered)).rejects.toThrow('Invalid signature');
  });

  it.each([
    ['wrong issuer', { iss: 'https://securetoken.google.com/other-project' }],
    ['missing issuer', { iss: undefined }],
    ['non-string issuer', { iss: 123 }],
  ])('rejects a token with a %s', async (_label, override) => {
    const { verifier } = mockGoogleKeys();
    const token = await signToken(validClaims(override));

    await expect(verifier.verify(token)).rejects.toThrow('Invalid issuer');
  });

  it.each([
    ['wrong audience', { aud: 'other-project' }],
    ['missing audience', { aud: undefined }],
    ['non-string audience', { aud: 123 }],
  ])('rejects a token with a %s', async (_label, override) => {
    const { verifier } = mockGoogleKeys();
    const token = await signToken(validClaims(override));

    await expect(verifier.verify(token)).rejects.toThrow('Invalid audience');
  });

  it.each([
    ['expired', { exp: NOW_SECONDS - 1 }],
    ['expiring at the current second', { exp: NOW_SECONDS }],
    ['missing expiry', { exp: undefined }],
    ['non-numeric expiry', { exp: String(NOW_SECONDS + 3600) }],
  ])('rejects a token with an %s', async (_label, override) => {
    const { verifier } = mockGoogleKeys();
    const token = await signToken(validClaims(override));

    await expect(verifier.verify(token)).rejects.toThrow('Token expired');
  });

  it.each([
    ['missing subject', { sub: undefined }],
    ['empty subject', { sub: '' }],
    ['non-string subject', { sub: 123 }],
  ])('rejects a token with a %s', async (_label, override) => {
    const { verifier } = mockGoogleKeys();
    const token = await signToken(validClaims(override));

    await expect(verifier.verify(token)).rejects.toThrow('Invalid subject');
  });

  it.each([
    ['empty string', ''],
    ['one part', 'abc'],
    ['two parts', 'abc.def'],
    ['four parts', 'a.b.c.d'],
    ['non-JSON header', `not-json.${encodeJson(validClaims())}.sig`],
    ['non-JSON payload', `${encodeJson({ alg: 'RS256', kid: 'test-key-1' })}.not-json.sig`],
    ['array header', `${encodeJson([])}.${encodeJson(validClaims())}.sig`],
    ['array payload', `${encodeJson({ alg: 'RS256', kid: 'test-key-1' })}.${encodeJson([])}.sig`],
  ])('rejects a malformed token: %s', async (_label, token) => {
    const { verifier } = mockGoogleKeys();

    await expect(verifier.verify(token)).rejects.toThrow('Malformed token');
  });

  it.each([
    ['wrong algorithm', { alg: 'HS256', kid: 'test-key-1' }],
    ['missing algorithm', { kid: 'test-key-1' }],
    ['missing key id', { alg: 'RS256' }],
    ['non-string key id', { alg: 'RS256', kid: 123 }],
  ])('rejects an unsupported token header: %s', async (_label, header) => {
    const { verifier } = mockGoogleKeys();
    const token = await signToken(validClaims(), { header });

    await expect(verifier.verify(token)).rejects.toThrow('Unsupported token header');
  });

  it('rejects a token with an unknown key id', async () => {
    const { fetchMock, verifier } = mockGoogleKeys();
    const token = await signToken(validClaims(), {
      header: { alg: 'RS256', kid: 'unknown-key-id', typ: 'JWT' },
    });

    await expect(verifier.verify(token)).rejects.toThrow('Unknown signing key');
    expect(fetchMock).toHaveBeenCalledTimes(1);
  });

  it('rejects when the mocked Google public-key endpoint fails', async () => {
    const { verifier } = mockGoogleKeys([publicJwk], { status: 503 });
    const token = await signToken(validClaims());

    await expect(verifier.verify(token)).rejects.toThrow('Unable to load Google public keys');
  });
});
