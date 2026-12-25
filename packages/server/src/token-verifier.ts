import { ApiError } from './errors.ts';

export interface TokenVerifier {
  verify(idToken: string): Promise<{ uid: string }>;
}

function bearerToken(request: Request): string {
  const header = request.headers.get('authorization');
  if (header === null) {
    throw new ApiError('UNAUTHENTICATED');
  }
  const match = /^Bearer\s+(\S+)$/i.exec(header.trim());
  const token = match?.[1];
  if (token === undefined) {
    throw new ApiError('UNAUTHENTICATED');
  }
  return token;
}

export async function verifyRequestToken(
  request: Request,
  verifier: TokenVerifier,
): Promise<string> {
  const token = bearerToken(request);
  try {
    const { uid } = await verifier.verify(token);
    if (typeof uid !== 'string' || uid.trim() === '') {
      throw new Error('Token has no subject');
    }
    return uid;
  } catch {
    throw new ApiError('UNAUTHENTICATED');
  }
}
