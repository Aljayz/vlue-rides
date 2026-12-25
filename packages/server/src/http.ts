import { z } from 'zod';
import { ApiError, errorEnvelope } from './errors.ts';

export type Logger = (entry: Record<string, unknown>) => void;
export type RequestHandler = (request: Request) => Promise<Response>;

const uuidSchema = z.uuid();
const MAX_BODY_LENGTH = 16 * 1024;

export function isUuid(value: string): boolean {
  return uuidSchema.safeParse(value).success;
}

export function requestIdFor(request: Request): string {
  const header = request.headers.get('x-request-id');
  if (header !== null && isUuid(header)) {
    return header.toLowerCase();
  }
  return crypto.randomUUID();
}

export function jsonResponse(body: unknown, status: number, requestId: string): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      'content-type': 'application/json; charset=utf-8',
      'cache-control': 'no-store',
      'x-request-id': requestId,
    },
  });
}

export const defaultLogger: Logger = (entry) => {
  console.log(JSON.stringify(entry));
};

export async function readJsonBody(request: Request): Promise<unknown> {
  let text: string;
  try {
    text = await request.text();
  } catch {
    throw new ApiError('VALIDATION_ERROR');
  }
  if (text.length === 0 || text.length > MAX_BODY_LENGTH) {
    throw new ApiError('VALIDATION_ERROR');
  }
  try {
    return JSON.parse(text) as unknown;
  } catch {
    throw new ApiError('VALIDATION_ERROR');
  }
}

function requestPath(request: Request): string {
  try {
    return new URL(request.url).pathname;
  } catch {
    return '';
  }
}

export async function runHandler(
  request: Request,
  logger: Logger,
  handler: (requestId: string) => Promise<Response>,
): Promise<Response> {
  const requestId = requestIdFor(request);
  const method = request.method;
  const path = requestPath(request);

  try {
    const response = await handler(requestId);
    logger({ level: 'info', requestId, method, path, status: response.status });
    return response;
  } catch (error) {
    const apiError = error instanceof ApiError ? error : new ApiError('INTERNAL');
    logger({ level: 'error', requestId, method, path, status: apiError.status, code: apiError.code });
    return jsonResponse(errorEnvelope(apiError, requestId), apiError.status, requestId);
  }
}
