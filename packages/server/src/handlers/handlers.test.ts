import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import postgres from 'postgres';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { writeAudit } from '../audit.ts';
import { requireActiveContext, withActorTransaction, type Sql } from '../context.ts';
import { jsonResponse, runHandler, type Logger } from '../http.ts';
import { verifyRequestToken, type TokenVerifier } from '../token-verifier.ts';
import { createContextSwitchHandler } from './context-switch.ts';
import { createHealthHandler } from './health.ts';
import { createMeHandler } from './me.ts';

const U = {
  con: '10000000-0000-4000-8000-000000000001',
  drv: '10000000-0000-4000-8000-000000000002',
  susp: '10000000-0000-4000-8000-000000000004',
  multi: '10000000-0000-4000-8000-000000000005',
  sa: '10000000-0000-4000-8000-000000000014',
} as const;

const A = {
  con: '20000000-0000-4000-8000-000000000001',
  drv: '20000000-0000-4000-8000-000000000002',
  susp: '20000000-0000-4000-8000-000000000004',
  multiCon: '20000000-0000-4000-8000-000000000005',
  multiDrv: '20000000-0000-4000-8000-000000000006',
  sa: '20000000-0000-4000-8000-000000000015',
} as const;

const FIREBASE_UID = {
  con: 'firebase-u-con',
  susp: 'firebase-u-susp',
  multi: 'firebase-u-multi',
  sa: 'firebase-u-sa',
  missing: 'firebase-test-missing',
} as const;

const TOKEN_UIDS: Record<string, string> = {
  'token-con': FIREBASE_UID.con,
  'token-susp': FIREBASE_UID.susp,
  'token-multi': FIREBASE_UID.multi,
  'token-sa': FIREBASE_UID.sa,
  'token-missing': FIREBASE_UID.missing,
};

const verifier: TokenVerifier = {
  async verify(idToken: string) {
    const uid = TOKEN_UIDS[idToken];
    if (!uid) {
      throw new Error('unknown token');
    }
    return { uid };
  },
};

let admin: ReturnType<typeof postgres>;
let api: ReturnType<typeof postgres>;

function isLocalDatabase(url: string): boolean {
  const host = new URL(url).hostname;
  return host === '127.0.0.1' || host === 'localhost' || host === '::1' || host === '[::1]';
}

function localDatabaseUrl(): string {
  const fromEnv = process.env.DB_URL;
  if (fromEnv) {
    if (!isLocalDatabase(fromEnv)) {
      throw new Error('Server tests only run against a local database');
    }
    return fromEnv;
  }

  const repoRoot = fileURLToPath(new URL('../../../../', import.meta.url));
  const output = execFileSync('npx', ['supabase', 'status', '--env'], {
    cwd: repoRoot,
    encoding: 'utf8',
    timeout: 30_000,
  });

  for (const line of output.split('\n')) {
    const match = /^([A-Z0-9_]+)=(.*)$/.exec(line.trim());
    if (match?.[1] === 'DB_URL' && match[2] !== undefined) {
      const url = match[2].trim().replace(/^['"]|['"]$/g, '');
      if (!isLocalDatabase(url)) {
        throw new Error('Server tests only run against a local database');
      }
      return url;
    }
  }

  throw new Error('Local Supabase DB_URL not found. Start the stack first.');
}

type AuditRow = {
  action: string;
  actor_user_id: string | null;
  actor_role: string | null;
  actor_sub_role: string | null;
  assignment_id: string | null;
  scope_type: string | null;
  scope_id: string | null;
  target_type: string | null;
  target_id: string | null;
  request_id: string | null;
};

async function auditRowsForRequest(requestId: string): Promise<AuditRow[]> {
  return admin<AuditRow[]>`
    SELECT action, actor_user_id, actor_role, actor_sub_role, assignment_id,
           scope_type, scope_id, target_type, target_id, request_id
    FROM public.audit_logs
    WHERE request_id = ${requestId}
  `;
}

async function withAssignmentStatus<T>(
  assignmentId: string,
  status: 'pending' | 'suspended' | 'revoked',
  statusReason: string | null,
  run: () => Promise<T>,
): Promise<T> {
  const rows = await admin<{ status: string; status_reason: string | null }[]>`
    SELECT status, status_reason
    FROM public.role_assignments
    WHERE assignment_id = ${assignmentId}
  `;
  const original = rows[0];
  if (!original) {
    throw new Error('Fixture assignment not found. Run npx supabase db reset first.');
  }

  await admin`
    UPDATE public.role_assignments
    SET status = ${status}, status_reason = ${statusReason}
    WHERE assignment_id = ${assignmentId}
  `;
  try {
    return await run();
  } finally {
    await admin`
      UPDATE public.role_assignments
      SET status = ${original.status}, status_reason = ${original.status_reason}
      WHERE assignment_id = ${assignmentId}
    `;
  }
}

async function withUserStatus<T>(
  userId: string,
  status: 'active' | 'suspended' | 'deleted',
  deletedAt: Date | null,
  run: () => Promise<T>,
): Promise<T> {
  const rows = await admin<{ status: string; deleted_at: Date | null }[]>`
    SELECT status, deleted_at
    FROM public.users
    WHERE user_id = ${userId}
  `;
  const original = rows[0];
  if (!original) {
    throw new Error('Fixture user not found. Run npx supabase db reset first.');
  }

  await admin`
    UPDATE public.users
    SET status = ${status}, deleted_at = ${deletedAt}
    WHERE user_id = ${userId}
  `;
  try {
    return await run();
  } finally {
    await admin`
      UPDATE public.users
      SET status = ${original.status}, deleted_at = ${original.deleted_at}
      WHERE user_id = ${userId}
    `;
  }
}

function meRequest(token?: string, requestId?: string): Request {
  const headers = new Headers();
  if (token !== undefined) {
    headers.set('authorization', `Bearer ${token}`);
  }
  if (requestId !== undefined) {
    headers.set('x-request-id', requestId);
  }
  return new Request('http://localhost/v1-me', { method: 'GET', headers });
}

function switchRequest(token: string | undefined, body: unknown, requestId?: string): Request {
  const headers = new Headers({ 'content-type': 'application/json' });
  if (token !== undefined) {
    headers.set('authorization', `Bearer ${token}`);
  }
  if (requestId !== undefined) {
    headers.set('x-request-id', requestId);
  }
  return new Request('http://localhost/v1-context-switch', {
    method: 'POST',
    headers,
    body: typeof body === 'string' ? body : JSON.stringify(body),
  });
}

type ErrorBody = { error: { code: string; message: string; requestId: string } };

async function withRolledBackSql<T>(
  run: (sql: Sql, inspectAudit: (requestId: string) => Promise<AuditRow[]>) => Promise<T>,
): Promise<T> {
  const connection = await api.reserve();
  await connection`BEGIN`;
  const testSql = {
    begin: async (callback: (tx: typeof connection) => Promise<unknown>) => callback(connection),
  } as unknown as Sql;

  const inspectAudit = async (requestId: string): Promise<AuditRow[]> => {
    await connection`SELECT set_config('app.user_id', ${U.sa}, true)`;
    await connection`SELECT set_config('app.assignment_id', ${A.sa}, true)`;
    return connection<AuditRow[]>`
      SELECT action, actor_user_id, actor_role, actor_sub_role, assignment_id,
             scope_type, scope_id, target_type, target_id, request_id
      FROM public.audit_logs
      WHERE request_id = ${requestId}
    `;
  };

  try {
    return await run(testSql, inspectAudit);
  } finally {
    await connection`ROLLBACK`;
    connection.release();
  }
}

async function expectAccountDisabled(
  token: string,
  requestId: string,
  send: (request: Request) => Promise<Response>,
): Promise<void> {
  const response = await send(meRequest(token, requestId));

  expect(response.status).toBe(403);
  const body = (await response.json()) as ErrorBody;
  expect(body).toEqual({
    error: {
      code: 'ACCOUNT_DISABLED',
      message: expect.any(String),
      requestId,
    },
  });
  expect('user' in body).toBe(false);
  expect('assignments' in body).toBe(false);
}

beforeAll(async () => {
  const adminUrl = localDatabaseUrl();
  admin = postgres(adminUrl, { max: 2, prepare: false });

  const fixtureRows = await admin<{ count: string }[]>`
    SELECT count(*)::text AS count
    FROM public.role_assignments
    WHERE assignment_id = ${A.con}
  `;
  if (fixtureRows[0]?.count !== '1') {
    throw new Error('Seed fixtures not found. Run npx supabase db reset first.');
  }

  const password = crypto.randomUUID().replaceAll('-', '');
  await admin.unsafe(`ALTER ROLE api_runtime PASSWORD '${password}'`);

  const apiUrl = new URL(adminUrl);
  apiUrl.username = 'api_runtime';
  apiUrl.password = password;
  api = postgres(apiUrl.toString(), { max: 4, prepare: false, onnotice: () => {} });
});

afterAll(async () => {
  if (api) {
    await api.end();
  }
  if (admin) {
    await admin.end();
  }
});

describe('health handler', () => {
  it('returns 200 without a token', async () => {
    const logs: Record<string, unknown>[] = [];
    const requestId = crypto.randomUUID();
    const handler = createHealthHandler({ environment: 'test', logger: (entry) => logs.push(entry) });
    const response = await handler(
      new Request('http://localhost/v1-health', { headers: { 'x-request-id': requestId } }),
    );

    expect(response.status).toBe(200);
    expect(response.headers.get('cache-control')).toBe('no-store');
    expect(await response.json()).toEqual({ ok: true, environment: 'test' });
    expect(logs).toEqual([
      expect.objectContaining({ requestId, status: 200, method: 'GET', path: '/v1-health' }),
    ]);
  });
});

describe('me handler', () => {
  it('returns 401 UNAUTHENTICATED without a token', async () => {
    const requestId = crypto.randomUUID();
    const handler = createMeHandler({ verifier, sql: api, logger: () => {} });
    const response = await handler(meRequest(undefined, requestId));

    expect(response.status).toBe(401);
    expect(response.headers.get('cache-control')).toBe('no-store');
    const body = (await response.json()) as ErrorBody;
    expect(body.error.code).toBe('UNAUTHENTICATED');
    expect(body.error.requestId).toBe(requestId);
    expect('user' in body).toBe(false);
  });

  it('returns 401 UNAUTHENTICATED for an unknown token', async () => {
    const handler = createMeHandler({ verifier, sql: api, logger: () => {} });
    const response = await handler(meRequest('unknown-token'));

    expect(response.status).toBe(401);
    expect(((await response.json()) as ErrorBody).error.code).toBe('UNAUTHENTICATED');
  });

  it('returns 200 with the user and only non-revoked assignments', async () => {
    const handler = createMeHandler({ verifier, sql: api, logger: () => {} });
    const requestId = crypto.randomUUID();
    const response = await handler(meRequest('token-con', requestId));

    expect(response.status).toBe(200);
    expect(response.headers.get('cache-control')).toBe('no-store');
    expect(await response.json()).toEqual({
      user: {
        userId: U.con,
        fullName: 'Consumer One',
        phone: '+639170000001',
        email: null,
        status: 'active',
      },
      assignments: [
        {
          assignmentId: A.con,
          role: 'consumer',
          subRole: null,
          status: 'approved',
          merchantId: null,
          storeId: null,
          organizationId: null,
        },
      ],
    });
  });

  it('returns every non-revoked assignment for a multi-role user', async () => {
    const handler = createMeHandler({ verifier, sql: api, logger: () => {} });
    const response = await handler(meRequest('token-multi'));

    expect(response.status).toBe(200);
    const body = (await response.json()) as {
      assignments: { assignmentId: string; role: string; status: string }[];
    };
    expect(body.assignments.map((assignment) => assignment.assignmentId).sort()).toEqual(
      [A.multiCon, A.multiDrv].sort(),
    );
  });

  it('keeps suspended assignments and hides revoked assignments', async () => {
    const handler = createMeHandler({ verifier, sql: api, logger: () => {} });

    const suspendedResponse = await handler(meRequest('token-susp'));
    expect(suspendedResponse.status).toBe(200);
    const suspendedBody = (await suspendedResponse.json()) as {
      assignments: { assignmentId: string; status: string }[];
    };
    expect(suspendedBody.assignments.map((assignment) => assignment.assignmentId)).toEqual([
      A.susp,
    ]);
    expect(suspendedBody.assignments[0]?.status).toBe('suspended');

    await withAssignmentStatus(A.susp, 'revoked', 'test revoked', async () => {
      const revokedResponse = await handler(meRequest('token-susp'));
      expect(revokedResponse.status).toBe(200);
      const revokedBody = (await revokedResponse.json()) as { assignments: unknown[] };
      expect(revokedBody.assignments).toEqual([]);
    });
  });

  it('returns 403 ACCOUNT_DISABLED with no data for a missing user', async () => {
    const handler = createMeHandler({ verifier, sql: api, logger: () => {} });
    await expectAccountDisabled('token-missing', crypto.randomUUID(), handler);
  });

  it('returns 403 ACCOUNT_DISABLED with no data for a suspended user', async () => {
    const handler = createMeHandler({ verifier, sql: api, logger: () => {} });
    await withUserStatus(U.susp, 'suspended', null, async () => {
      await expectAccountDisabled('token-susp', crypto.randomUUID(), handler);
    });
  });

  it('returns 403 ACCOUNT_DISABLED with no data for a deleted user', async () => {
    const handler = createMeHandler({ verifier, sql: api, logger: () => {} });
    await withUserStatus(U.susp, 'deleted', new Date(), async () => {
      await expectAccountDisabled('token-susp', crypto.randomUUID(), handler);
    });
  });

  it('logs the request id without phone, email, or tokens', async () => {
    const logs: Record<string, unknown>[] = [];
    const logger: Logger = (entry) => logs.push(entry);
    const handler = createMeHandler({ verifier, sql: api, logger });
    const token = 'token-con';
    const requestId = crypto.randomUUID();

    const response = await handler(meRequest(token, requestId));
    expect(response.status).toBe(200);

    const serialized = JSON.stringify(logs);
    expect(serialized).toContain(requestId);
    expect(serialized).not.toContain('+639170000001');
    expect(serialized).not.toContain(token);

    const saResponse = await handler(meRequest('token-sa'));
    expect(saResponse.status).toBe(200);
    expect(JSON.stringify(logs)).not.toContain('superadmin@example.test');
  });
});

describe('context-switch handler', () => {
  it('returns 401 UNAUTHENTICATED without a token', async () => {
    const requestId = crypto.randomUUID();
    const handler = createContextSwitchHandler({ verifier, sql: api, logger: () => {} });
    const response = await handler(switchRequest(undefined, { assignmentId: A.con }, requestId));

    expect(response.status).toBe(401);
    expect(((await response.json()) as ErrorBody).error.code).toBe('UNAUTHENTICATED');
    expect(await auditRowsForRequest(requestId)).toHaveLength(0);
  });

  it('returns 403 FORBIDDEN and writes no audit row for a foreign assignment', async () => {
    const requestId = crypto.randomUUID();
    const handler = createContextSwitchHandler({ verifier, sql: api, logger: () => {} });
    const response = await handler(switchRequest('token-con', { assignmentId: A.drv }, requestId));

    expect(response.status).toBe(403);
    const body = (await response.json()) as ErrorBody;
    expect(body.error.code).toBe('FORBIDDEN');
    expect(body.error.requestId).toBe(requestId);
    expect(await auditRowsForRequest(requestId)).toHaveLength(0);
  });

  it('returns 403 FORBIDDEN and writes no audit row for a pending assignment', async () => {
    const requestId = crypto.randomUUID();
    const handler = createContextSwitchHandler({ verifier, sql: api, logger: () => {} });
    await withAssignmentStatus(A.susp, 'pending', null, async () => {
      const response = await handler(
        switchRequest('token-susp', { assignmentId: A.susp }, requestId),
      );
      expect(response.status).toBe(403);
      expect(((await response.json()) as ErrorBody).error.code).toBe('FORBIDDEN');
    });
    expect(await auditRowsForRequest(requestId)).toHaveLength(0);
  });

  it('returns 403 FORBIDDEN and writes no audit row for a suspended assignment', async () => {
    const requestId = crypto.randomUUID();
    const handler = createContextSwitchHandler({ verifier, sql: api, logger: () => {} });
    const response = await handler(
      switchRequest('token-susp', { assignmentId: A.susp }, requestId),
    );

    expect(response.status).toBe(403);
    expect(((await response.json()) as ErrorBody).error.code).toBe('FORBIDDEN');
    expect(await auditRowsForRequest(requestId)).toHaveLength(0);
  });

  it('returns 403 FORBIDDEN and writes no audit row for a revoked assignment', async () => {
    const requestId = crypto.randomUUID();
    const handler = createContextSwitchHandler({ verifier, sql: api, logger: () => {} });
    await withAssignmentStatus(A.susp, 'revoked', 'test revoked', async () => {
      const response = await handler(
        switchRequest('token-susp', { assignmentId: A.susp }, requestId),
      );
      expect(response.status).toBe(403);
      expect(((await response.json()) as ErrorBody).error.code).toBe('FORBIDDEN');
    });
    expect(await auditRowsForRequest(requestId)).toHaveLength(0);
  });

  it('returns 403 FORBIDDEN for an unknown assignment id', async () => {
    const requestId = crypto.randomUUID();
    const handler = createContextSwitchHandler({ verifier, sql: api, logger: () => {} });
    const response = await handler(
      switchRequest('token-con', { assignmentId: crypto.randomUUID() }, requestId),
    );

    expect(response.status).toBe(403);
    expect(((await response.json()) as ErrorBody).error.code).toBe('FORBIDDEN');
    expect(await auditRowsForRequest(requestId)).toHaveLength(0);
  });

  it('returns 403 ACCOUNT_DISABLED before body validation for a suspended user', async () => {
    const requestId = crypto.randomUUID();
    const handler = createContextSwitchHandler({ verifier, sql: api, logger: () => {} });
    await withUserStatus(U.susp, 'suspended', null, async () => {
      const response = await handler(switchRequest('token-susp', {}, requestId));
      expect(response.status).toBe(403);
      expect(((await response.json()) as ErrorBody).error.code).toBe('ACCOUNT_DISABLED');
    });
    expect(await auditRowsForRequest(requestId)).toHaveLength(0);
  });

  it('returns 403 ACCOUNT_DISABLED for a deleted user', async () => {
    const requestId = crypto.randomUUID();
    const handler = createContextSwitchHandler({ verifier, sql: api, logger: () => {} });
    await withUserStatus(U.susp, 'deleted', new Date(), async () => {
      const response = await handler(
        switchRequest('token-susp', { assignmentId: A.con }, requestId),
      );
      expect(response.status).toBe(403);
      expect(((await response.json()) as ErrorBody).error.code).toBe('ACCOUNT_DISABLED');
    });
    expect(await auditRowsForRequest(requestId)).toHaveLength(0);
  });

  it.each([
    ['missing field', {}],
    ['invalid uuid', { assignmentId: 'not-a-uuid' }],
    ['unknown field', { assignmentId: A.con, role: 'admin' }],
    ['malformed json', '{'],
  ])('returns 400 VALIDATION_ERROR for a %s', async (_label, body) => {
    const requestId = crypto.randomUUID();
    const handler = createContextSwitchHandler({ verifier, sql: api, logger: () => {} });
    const response = await handler(switchRequest('token-con', body, requestId));

    expect(response.status).toBe(400);
    expect(((await response.json()) as ErrorBody).error.code).toBe('VALIDATION_ERROR');
    expect(await auditRowsForRequest(requestId)).toHaveLength(0);
  });

  it('switches context and writes exactly one audit row in the same transaction', async () => {
    const requestId = crypto.randomUUID();

    await withRolledBackSql(async (sql, inspectAudit) => {
      const handler = createContextSwitchHandler({ verifier, sql, logger: () => {} });
      const response = await handler(switchRequest('token-con', { assignmentId: A.con }, requestId));

      expect(response.status).toBe(200);
      expect(response.headers.get('cache-control')).toBe('no-store');
      expect(await response.json()).toEqual({
        assignmentId: A.con,
        userId: U.con,
        role: 'consumer',
        subRole: null,
        merchantId: null,
        storeId: null,
        organizationId: null,
        permissions: ['delivery.create', 'delivery.readOwn'],
      });

      const rows = await inspectAudit(requestId);
      expect(rows).toHaveLength(1);
      expect(rows[0]).toMatchObject({
        action: 'context.switched',
        actor_user_id: U.con,
        actor_role: 'consumer',
        actor_sub_role: null,
        assignment_id: A.con,
        scope_type: 'user',
        scope_id: U.con,
        target_type: 'role_assignment',
        target_id: A.con,
        request_id: requestId,
      });
    });

    expect(await auditRowsForRequest(requestId)).toHaveLength(0);
  });

  it('writes no audit row when a forced error happens after writeAudit', async () => {
    const requestId = crypto.randomUUID();

    await expect(
      withActorTransaction(api, FIREBASE_UID.con, async (tx, actor) => {
        await writeAudit(tx, {
          actorUserId: actor.user.userId,
          actorRole: 'consumer',
          actorSubRole: null,
          assignmentId: A.con,
          scopeType: 'user',
          scopeId: actor.user.userId,
          action: 'context.switched',
          targetType: 'role_assignment',
          targetId: A.con,
          requestId,
        });
        throw new Error('forced error after writeAudit');
      }),
    ).rejects.toThrow('forced error after writeAudit');

    expect(await auditRowsForRequest(requestId)).toHaveLength(0);
  });
});

describe('protected route context check', () => {
  const protectedProbe = (request: Request): Promise<Response> =>
    runHandler(request, () => {}, async (requestId) => {
      const firebaseUid = await verifyRequestToken(request, verifier);
      return withActorTransaction(api, firebaseUid, async (tx, actor) => {
        const context = await requireActiveContext(
          tx,
          actor.user.userId,
          request.headers.get('x-context-id'),
        );
        return jsonResponse(context, 200, requestId);
      });
    });

  function protectedRequest(contextId?: string, token = 'token-con'): Request {
    const headers = new Headers({ authorization: `Bearer ${token}` });
    if (contextId !== undefined) {
      headers.set('x-context-id', contextId);
    }
    return new Request('http://localhost/protected', { method: 'GET', headers });
  }

  it.each([
    ['missing', undefined, 'token-con'],
    ['malformed', 'not-a-uuid', 'token-con'],
    ['unknown', '99999999-9999-4999-8999-999999999999', 'token-con'],
    ['foreign', A.drv, 'token-con'],
    ['suspended', A.susp, 'token-susp'],
  ])(
    'returns 403 FORBIDDEN for a %s X-Context-Id',
    async (_label, contextId, token) => {
      const response = await protectedProbe(protectedRequest(contextId, token));

      expect(response.status).toBe(403);
      expect(((await response.json()) as ErrorBody).error.code).toBe('FORBIDDEN');
    },
  );

  it('returns 403 FORBIDDEN for a pending X-Context-Id', async () => {
    await withAssignmentStatus(A.susp, 'pending', null, async () => {
      const response = await protectedProbe(protectedRequest(A.susp, 'token-susp'));
      expect(response.status).toBe(403);
      expect(((await response.json()) as ErrorBody).error.code).toBe('FORBIDDEN');
    });
  });

  it('returns 403 ACCOUNT_DISABLED for a suspended user', async () => {
    await withUserStatus(U.susp, 'suspended', null, async () => {
      const response = await protectedProbe(protectedRequest(A.susp, 'token-susp'));
      expect(response.status).toBe(403);
      expect(((await response.json()) as ErrorBody).error.code).toBe('ACCOUNT_DISABLED');
    });
  });

  it('returns 200 ActiveContext for an approved owned X-Context-Id', async () => {
    const response = await protectedProbe(protectedRequest(A.con));

    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({
      assignmentId: A.con,
      userId: U.con,
      role: 'consumer',
      subRole: null,
      merchantId: null,
      storeId: null,
      organizationId: null,
      permissions: ['delivery.create', 'delivery.readOwn'],
    });
  });
});
