import { describe, expect, it, vi } from 'vitest';
import {
  activeContextSchema,
  healthResponseSchema,
  meResponseSchema,
} from '@courier/contracts';
import { createApiClient } from './client.ts';
import { ApiError } from './errors.ts';

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const ASSIGNMENT_ID = '20000000-0000-4000-8000-000000000001';
const USER_ID = '10000000-0000-4000-8000-000000000001';
const HEALTH_OK = { ok: true, environment: 'test' } as const;

interface FetchCall {
  url: string;
  init: RequestInit;
  headers: Headers;
}

function fakeFetch(
  handler: (call: FetchCall, callNumber: number) => Promise<Response> | Response,
) {
  const calls: FetchCall[] = [];
  const fetchImpl = vi.fn(async (input: string, init: RequestInit) => {
    const headers = new Headers(init.headers);
    const call = { url: input, init, headers };
    calls.push(call);
    return handler(call, calls.length);
  });
  return { fetchImpl, calls };
}

function jsonResponse(
  body: unknown,
  status = 200,
  headers: Record<string, string> = {},
): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': 'application/json', ...headers },
  });
}

function errorResponse(
  status: number,
  code: string,
  requestId: string | null,
  message = 'Server error.',
  headers: Record<string, string> = {},
): Response {
  return jsonResponse(
    { error: { code, message, requestId } },
    status,
    headers,
  );
}

async function catchError(run: () => Promise<unknown>): Promise<ApiError> {
  try {
    await run();
  } catch (error) {
    expect(error).toBeInstanceOf(ApiError);
    return error as ApiError;
  }
  throw new Error('Expected an ApiError');
}

describe('api client headers and paths', () => {
  it('adds Authorization when getToken returns a token', async () => {
    const { fetchImpl, calls } = fakeFetch(() => jsonResponse(HEALTH_OK));
    const client = createApiClient({
      baseUrl: 'http://api.test/functions/v1',
      getToken: () => 'id-token',
      fetchImpl,
    });

    await expect(client.get('health', healthResponseSchema)).resolves.toEqual(HEALTH_OK);

    expect(calls).toHaveLength(1);
    expect(calls[0]?.url).toBe('http://api.test/functions/v1/v1-health');
    expect(calls[0]?.init.method).toBe('GET');
    expect(calls[0]?.headers.get('authorization')).toBe('Bearer id-token');
  });

  it('calls health without Authorization when there is no token', async () => {
    const { fetchImpl, calls } = fakeFetch(() => jsonResponse(HEALTH_OK));
    const client = createApiClient({
      baseUrl: 'http://api.test/',
      getToken: () => null,
      fetchImpl,
    });

    await expect(client.get('health', healthResponseSchema)).resolves.toEqual(HEALTH_OK);

    expect(calls[0]?.url).toBe('http://api.test/v1-health');
    expect(calls[0]?.headers.get('authorization')).toBeNull();
  });

  it('adds X-Context-Id only when getContextId returns a value', async () => {
    const { fetchImpl, calls } = fakeFetch(() => jsonResponse(HEALTH_OK));
    const withContext = createApiClient({
      baseUrl: 'http://api.test',
      getToken: () => 'id-token',
      getContextId: () => ASSIGNMENT_ID,
      fetchImpl,
    });
    const withoutContext = createApiClient({
      baseUrl: 'http://api.test',
      getToken: () => 'id-token',
      fetchImpl,
    });
    const nullContext = createApiClient({
      baseUrl: 'http://api.test',
      getToken: () => 'id-token',
      getContextId: () => null,
      fetchImpl,
    });

    await withContext.get('health', healthResponseSchema);
    await withoutContext.get('health', healthResponseSchema);
    await nullContext.get('health', healthResponseSchema);

    expect(calls[0]?.headers.get('x-context-id')).toBe(ASSIGNMENT_ID);
    expect(calls[1]?.headers.get('x-context-id')).toBeNull();
    expect(calls[2]?.headers.get('x-context-id')).toBeNull();
  });

  it('awaits async token and context providers', async () => {
    const { fetchImpl, calls } = fakeFetch(() => jsonResponse(HEALTH_OK));
    const client = createApiClient({
      baseUrl: 'http://api.test',
      getToken: async () => 'async-token',
      getContextId: async () => ASSIGNMENT_ID,
      fetchImpl,
    });

    await client.get('health', healthResponseSchema);

    expect(calls[0]?.headers.get('authorization')).toBe('Bearer async-token');
    expect(calls[0]?.headers.get('x-context-id')).toBe(ASSIGNMENT_ID);
  });

  it('adds a new UUID X-Request-Id to every request', async () => {
    const { fetchImpl, calls } = fakeFetch(() => jsonResponse(HEALTH_OK));
    const client = createApiClient({
      baseUrl: 'http://api.test',
      getToken: () => null,
      fetchImpl,
    });

    await client.get('health', healthResponseSchema);
    await client.get('health', healthResponseSchema);

    const first = calls[0]?.headers.get('x-request-id');
    const second = calls[1]?.headers.get('x-request-id');
    expect(first).toMatch(UUID);
    expect(second).toMatch(UUID);
    expect(first).not.toBe(second);
  });

  it('maps me and context-switch paths and sends JSON bodies', async () => {
    const meBody = {
      user: {
        userId: USER_ID,
        fullName: 'Consumer One',
        phone: '+639170000001',
        email: null,
        status: 'active',
      },
      assignments: [
        {
          assignmentId: ASSIGNMENT_ID,
          role: 'consumer',
          subRole: null,
          status: 'approved',
          merchantId: null,
          storeId: null,
          organizationId: null,
        },
      ],
    };
    const contextBody = {
      assignmentId: ASSIGNMENT_ID,
      userId: USER_ID,
      role: 'consumer',
      subRole: null,
      merchantId: null,
      storeId: null,
      organizationId: null,
      permissions: ['delivery.create', 'delivery.readOwn'],
    };
    const { fetchImpl, calls } = fakeFetch((_call, callNumber) =>
      jsonResponse(callNumber === 1 ? meBody : contextBody),
    );
    const client = createApiClient({
      baseUrl: 'http://api.test',
      getToken: () => 'id-token',
      fetchImpl,
    });

    await expect(client.get('me', meResponseSchema)).resolves.toEqual(meBody);
    await expect(
      client.post('context-switch', { assignmentId: ASSIGNMENT_ID }, activeContextSchema),
    ).resolves.toEqual(contextBody);

    expect(calls[0]?.url).toBe('http://api.test/v1-me');
    expect(calls[1]?.url).toBe('http://api.test/v1-context-switch');
    expect(calls[1]?.init.method).toBe('POST');
    expect(calls[1]?.headers.get('content-type')).toBe('application/json');
    expect(calls[1]?.init.body).toBe(JSON.stringify({ assignmentId: ASSIGNMENT_ID }));
  });
});

describe('api client retries and timeout', () => {
  it('throws NETWORK_ERROR when a request hangs past the timeout', async () => {
    vi.useFakeTimers();
    try {
      const { fetchImpl } = fakeFetch(() => new Promise<Response>(() => {}));
      const client = createApiClient({
        baseUrl: 'http://api.test',
        getToken: () => null,
        fetchImpl,
        retries: 0,
      });

      const pending = client.get('health', healthResponseSchema).catch((error: unknown) => error);
      await vi.advanceTimersByTimeAsync(10_000);
      const error = await pending;

      expect(error).toBeInstanceOf(ApiError);
      expect(error).toMatchObject({ code: 'NETWORK_ERROR', status: 0 });
      expect((error as ApiError).requestId).toMatch(UUID);
    } finally {
      vi.useRealTimers();
    }
  });

  it('retries GET on 503 with 1s then 2s delays', async () => {
    const sleep = vi.fn(async (_ms: number) => {});
    const { fetchImpl, calls } = fakeFetch((_call, callNumber) =>
      callNumber < 3 ? jsonResponse({}, 503) : jsonResponse(HEALTH_OK),
    );
    const client = createApiClient({
      baseUrl: 'http://api.test',
      getToken: () => null,
      fetchImpl,
      sleep,
      random: () => 0,
    });

    await expect(client.get('health', healthResponseSchema)).resolves.toEqual(HEALTH_OK);

    expect(calls).toHaveLength(3);
    expect(sleep.mock.calls.map(([ms]) => ms)).toEqual([1000, 2000]);
  });

  it('applies random jitter between 1 and 1.5 to retry delays', async () => {
    const sleep = vi.fn(async (_ms: number) => {});
    const { fetchImpl } = fakeFetch((_call, callNumber) =>
      callNumber < 3 ? jsonResponse({}, 503) : jsonResponse(HEALTH_OK),
    );
    const client = createApiClient({
      baseUrl: 'http://api.test',
      getToken: () => null,
      fetchImpl,
      sleep,
      random: () => 0.5,
    });

    await client.get('health', healthResponseSchema);

    expect(sleep.mock.calls.map(([ms]) => ms)).toEqual([1250, 2500]);
  });

  it('retries GET on network errors', async () => {
    const sleep = vi.fn(async (_ms: number) => {});
    const { fetchImpl, calls } = fakeFetch((_call, callNumber) => {
      if (callNumber === 1) {
        return Promise.reject(new TypeError('network down'));
      }
      return jsonResponse(HEALTH_OK);
    });
    const client = createApiClient({
      baseUrl: 'http://api.test',
      getToken: () => null,
      fetchImpl,
      sleep,
      random: () => 0,
    });

    await expect(client.get('health', healthResponseSchema)).resolves.toEqual(HEALTH_OK);

    expect(calls).toHaveLength(2);
    expect(sleep.mock.calls.map(([ms]) => ms)).toEqual([1000]);
  });

  it('throws after the third GET 503 and does not retry more than two times', async () => {
    const sleep = vi.fn(async (_ms: number) => {});
    const { fetchImpl, calls } = fakeFetch(({ headers }) =>
      errorResponse(503, 'INTERNAL', headers.get('x-request-id'), 'Server failed.'),
    );
    const client = createApiClient({
      baseUrl: 'http://api.test',
      getToken: () => null,
      fetchImpl,
      sleep,
      random: () => 0,
    });

    const error = await catchError(() => client.get('health', healthResponseSchema));

    expect(calls).toHaveLength(3);
    expect(sleep.mock.calls.map(([ms]) => ms)).toEqual([1000, 2000]);
    expect(error).toBeInstanceOf(ApiError);
    expect(error).toMatchObject({
      code: 'INTERNAL',
      message: 'Server failed.',
      status: 503,
      requestId: calls[0]?.headers.get('x-request-id'),
    });
  });

  it('does not retry POST on 503', async () => {
    const sleep = vi.fn(async (_ms: number) => {});
    const { fetchImpl, calls } = fakeFetch(({ headers }) =>
      errorResponse(503, 'INTERNAL', headers.get('x-request-id')),
    );
    const client = createApiClient({
      baseUrl: 'http://api.test',
      getToken: () => 'id-token',
      fetchImpl,
      sleep,
    });

    const error = await catchError(() =>
      client.post('context-switch', { assignmentId: ASSIGNMENT_ID }, activeContextSchema),
    );

    expect(calls).toHaveLength(1);
    expect(sleep).not.toHaveBeenCalled();
    expect(error).toMatchObject({ code: 'INTERNAL', status: 503 });
  });

  it('does not retry POST on network errors', async () => {
    const sleep = vi.fn(async (_ms: number) => {});
    const { fetchImpl, calls } = fakeFetch(() => Promise.reject(new TypeError('network down')));
    const client = createApiClient({
      baseUrl: 'http://api.test',
      getToken: () => 'id-token',
      fetchImpl,
      sleep,
    });

    const error = await catchError(() =>
      client.post('context-switch', { assignmentId: ASSIGNMENT_ID }, activeContextSchema),
    );

    expect(calls).toHaveLength(1);
    expect(sleep).not.toHaveBeenCalled();
    expect(error).toMatchObject({ code: 'NETWORK_ERROR', status: 0 });
  });

  it('waits for Retry-After on GET 429 then retries', async () => {
    const sleep = vi.fn(async (_ms: number) => {});
    const { fetchImpl, calls } = fakeFetch((_call, callNumber) =>
      callNumber === 1
        ? jsonResponse({}, 429, { 'retry-after': '3' })
        : jsonResponse(HEALTH_OK),
    );
    const client = createApiClient({
      baseUrl: 'http://api.test',
      getToken: () => null,
      fetchImpl,
      sleep,
    });

    await expect(client.get('health', healthResponseSchema)).resolves.toEqual(HEALTH_OK);

    expect(calls).toHaveLength(2);
    expect(sleep.mock.calls.map(([ms]) => ms)).toEqual([3000]);
  });

  it('caps Retry-After at 30 seconds', async () => {
    const sleep = vi.fn(async (_ms: number) => {});
    const { fetchImpl } = fakeFetch((_call, callNumber) =>
      callNumber === 1
        ? jsonResponse({}, 429, { 'retry-after': '120' })
        : jsonResponse(HEALTH_OK),
    );
    const client = createApiClient({
      baseUrl: 'http://api.test',
      getToken: () => null,
      fetchImpl,
      sleep,
    });

    await client.get('health', healthResponseSchema);

    expect(sleep.mock.calls.map(([ms]) => ms)).toEqual([30_000]);
  });

  it('throws the server ApiError for 400 with the same code and requestId, no retry', async () => {
    const sleep = vi.fn(async (_ms: number) => {});
    const { fetchImpl, calls } = fakeFetch(({ headers }) =>
      errorResponse(
        400,
        'VALIDATION_ERROR',
        headers.get('x-request-id'),
        'The request is not valid.',
      ),
    );
    const client = createApiClient({
      baseUrl: 'http://api.test',
      getToken: () => null,
      fetchImpl,
      sleep,
    });

    const error = await catchError(() => client.get('health', healthResponseSchema));

    expect(calls).toHaveLength(1);
    expect(sleep).not.toHaveBeenCalled();
    expect(error).toMatchObject({
      code: 'VALIDATION_ERROR',
      message: 'The request is not valid.',
      status: 400,
      requestId: calls[0]?.headers.get('x-request-id'),
    });
  });

  it('throws VALIDATION_ERROR when the response fails the schema', async () => {
    const sleep = vi.fn(async (_ms: number) => {});
    const { fetchImpl, calls } = fakeFetch(() =>
      jsonResponse({ ok: false, environment: 'test' }),
    );
    const client = createApiClient({
      baseUrl: 'http://api.test',
      getToken: () => null,
      fetchImpl,
      sleep,
    });

    const error = await catchError(() => client.get('health', healthResponseSchema));

    expect(calls).toHaveLength(1);
    expect(sleep).not.toHaveBeenCalled();
    expect(error).toMatchObject({
      code: 'VALIDATION_ERROR',
      status: 200,
      requestId: calls[0]?.headers.get('x-request-id'),
    });
  });

  it('throws VALIDATION_ERROR when the response is not JSON', async () => {
    const { fetchImpl } = fakeFetch(
      () => new Response('not json', { status: 200, headers: { 'content-type': 'text/plain' } }),
    );
    const client = createApiClient({
      baseUrl: 'http://api.test',
      getToken: () => null,
      fetchImpl,
    });

    const error = await catchError(() => client.get('health', healthResponseSchema));

    expect(error).toMatchObject({ code: 'VALIDATION_ERROR', status: 200 });
  });
});
