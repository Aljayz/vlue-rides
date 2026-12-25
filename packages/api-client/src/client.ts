import { errorEnvelopeSchema } from '@courier/contracts';
import type { ZodType } from 'zod';
import { ApiError } from './errors.ts';
import { retryAfterMs, retryDelayMs, shouldRetryStatus } from './retry.ts';

export type ApiRoute = 'health' | 'me' | 'context-switch';

const ROUTES: Record<ApiRoute, string> = {
  health: 'v1-health',
  me: 'v1-me',
  'context-switch': 'v1-context-switch',
};

export type FetchLike = (input: string, init: RequestInit) => Promise<Response>;
type MaybePromise<T> = T | Promise<T>;

export interface ApiClientOptions {
  baseUrl: string;
  getToken: () => MaybePromise<string | null | undefined>;
  getContextId?: () => MaybePromise<string | null | undefined>;
  fetchImpl?: FetchLike;
  timeoutMs?: number;
  retries?: number;
  sleep?: (ms: number) => Promise<void>;
  random?: () => number;
}

export interface ApiClient {
  get<T>(route: ApiRoute, schema: ZodType<T>): Promise<T>;
  post<T>(route: ApiRoute, body: unknown, schema: ZodType<T>): Promise<T>;
}

const defaultSleep = (ms: number): Promise<void> =>
  new Promise((resolve) => {
    setTimeout(resolve, ms);
  });

function fetchWithTimeout(
  fetchImpl: FetchLike,
  url: string,
  init: RequestInit,
  timeoutMs: number,
  requestId: string,
): Promise<Response> {
  const controller = new AbortController();
  let timer: ReturnType<typeof setTimeout> | undefined;
  const timeout = new Promise<never>((_resolve, reject) => {
    timer = setTimeout(() => {
      controller.abort();
      reject(new ApiError('NETWORK_ERROR', 'The request timed out.', 0, requestId));
    }, timeoutMs);
  });
  const request = fetchImpl(url, { ...init, signal: controller.signal });
  void request.catch(() => undefined);
  return Promise.race([request, timeout]).finally(() => {
    if (timer !== undefined) {
      clearTimeout(timer);
    }
  });
}

async function errorFromResponse(response: Response, requestId: string): Promise<ApiError> {
  const fallbackRequestId = response.headers.get('x-request-id') ?? requestId;
  let payload: unknown;
  try {
    payload = await response.json();
  } catch {
    return new ApiError('INTERNAL', 'The server returned an error.', response.status, fallbackRequestId);
  }
  const parsed = errorEnvelopeSchema.safeParse(payload);
  if (!parsed.success) {
    return new ApiError('INTERNAL', 'The server returned an error.', response.status, fallbackRequestId);
  }
  const { code, message, requestId: bodyRequestId } = parsed.data.error;
  return new ApiError(code, message, response.status, bodyRequestId);
}

export function createApiClient(options: ApiClientOptions): ApiClient {
  const baseUrl = options.baseUrl.replace(/\/+$/, '');
  const fetchImpl = options.fetchImpl ?? globalThis.fetch;
  const timeoutMs = options.timeoutMs ?? 10_000;
  const retries = Math.max(0, options.retries ?? 2);
  const sleep = options.sleep ?? defaultSleep;
  const random = options.random ?? Math.random;

  async function sendJson<T>(
    route: ApiRoute,
    method: 'GET' | 'POST',
    body: unknown,
    schema: ZodType<T>,
  ): Promise<T> {
    const url = `${baseUrl}/${ROUTES[route]}`;
    const requestId = crypto.randomUUID();
    const token = await options.getToken();
    const contextId = options.getContextId ? await options.getContextId() : null;

    const headers: Record<string, string> = { 'X-Request-Id': requestId };
    if (token) {
      headers.Authorization = `Bearer ${token}`;
    }
    if (contextId) {
      headers['X-Context-Id'] = contextId;
    }
    if (method === 'POST') {
      headers['Content-Type'] = 'application/json';
    }

    const init: RequestInit = { method, headers };
    if (method === 'POST') {
      init.body = JSON.stringify(body);
    }

    for (let attempt = 0; ; attempt += 1) {
      const canRetry = method === 'GET' && attempt < retries;
      let response: Response;
      try {
        response = await fetchWithTimeout(fetchImpl, url, init, timeoutMs, requestId);
      } catch (error) {
        if (canRetry) {
          await sleep(retryDelayMs(attempt + 1, random));
          continue;
        }
        if (error instanceof ApiError) {
          throw error;
        }
        throw new ApiError('NETWORK_ERROR', 'The network request failed.', 0, requestId);
      }

      if (response.ok) {
        let payload: unknown;
        try {
          payload = await response.json();
        } catch {
          throw new ApiError(
            'VALIDATION_ERROR',
            'The server response was not valid JSON.',
            response.status,
            requestId,
          );
        }
        const parsed = schema.safeParse(payload);
        if (!parsed.success) {
          throw new ApiError(
            'VALIDATION_ERROR',
            'The server response did not match the expected shape.',
            response.status,
            requestId,
          );
        }
        return parsed.data;
      }

      if (canRetry && shouldRetryStatus(response.status)) {
        const retryAfter =
          response.status === 429 ? retryAfterMs(response.headers.get('retry-after')) : null;
        await sleep(retryAfter ?? retryDelayMs(attempt + 1, random));
        continue;
      }

      throw await errorFromResponse(response, requestId);
    }
  }

  return {
    get: (route, schema) => sendJson(route, 'GET', undefined, schema),
    post: (route, body, schema) => sendJson(route, 'POST', body, schema),
  };
}
