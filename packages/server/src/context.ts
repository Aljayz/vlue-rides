import { ASSIGNMENT_STATUSES, ROLE_NAMES } from '@courier/contracts';
import type { AssignmentStatus, PermissionAction, RoleName } from '@courier/contracts';
import { permissionsFor } from '@courier/domain';
import type postgres from 'postgres';
import { ApiError } from './errors.ts';
import { isUuid } from './http.ts';

export type Sql = postgres.Sql;
export type DbClient = postgres.ISql;

export interface AssignmentRecord {
  assignmentId: string;
  userId: string;
  role: RoleName;
  subRole: string | null;
  status: AssignmentStatus;
  merchantId: string | null;
  storeId: string | null;
  organizationId: string | null;
}

export interface ActiveContext {
  assignmentId: string;
  userId: string;
  role: RoleName;
  subRole: string | null;
  merchantId: string | null;
  storeId: string | null;
  organizationId: string | null;
  permissions: PermissionAction[];
}

export interface ActorUser {
  userId: string;
  fullName: string | null;
  phone: string | null;
  email: string | null;
  status: 'active' | 'suspended' | 'deleted';
}

export interface ActorAssignment {
  assignmentId: string;
  role: RoleName;
  subRole: string | null;
  status: AssignmentStatus;
  merchantId: string | null;
  storeId: string | null;
  organizationId: string | null;
}

export interface ResolvedActor {
  user: ActorUser;
  assignments: ActorAssignment[];
}

type AssignmentRow = {
  assignment_id: string;
  user_id: string;
  role: string;
  sub_role: string | null;
  status: string;
  merchant_id: string | null;
  store_id: string | null;
  organization_id: string | null;
};

type ActorRow = {
  user_id: string;
  full_name: string | null;
  phone: string | null;
  email: string | null;
  status: string;
  deleted_at: Date | null;
  assignment_id: string | null;
  role: string | null;
  sub_role: string | null;
  assignment_status: string | null;
  merchant_id: string | null;
  store_id: string | null;
  organization_id: string | null;
};

function isRoleName(value: string): value is RoleName {
  return (ROLE_NAMES as readonly string[]).includes(value);
}

function isAssignmentStatus(value: string): value is AssignmentStatus {
  return (ASSIGNMENT_STATUSES as readonly string[]).includes(value);
}

function toAssignmentRecord(row: AssignmentRow): AssignmentRecord {
  if (!isRoleName(row.role) || !isAssignmentStatus(row.status)) {
    throw new Error('Unexpected assignment row');
  }
  return {
    assignmentId: row.assignment_id,
    userId: row.user_id,
    role: row.role,
    subRole: row.sub_role,
    status: row.status,
    merchantId: row.merchant_id,
    storeId: row.store_id,
    organizationId: row.organization_id,
  };
}

export function verifyContext(assignment: AssignmentRecord, userId: string): ActiveContext {
  if (assignment.userId !== userId || assignment.status !== 'approved') {
    throw new ApiError('FORBIDDEN');
  }

  return {
    assignmentId: assignment.assignmentId,
    userId,
    role: assignment.role,
    subRole: assignment.subRole,
    merchantId: assignment.merchantId,
    storeId: assignment.storeId,
    organizationId: assignment.organizationId,
    permissions: permissionsFor({
      role: assignment.role,
      subRole: assignment.subRole,
      status: assignment.status,
    }),
  };
}

async function userIdForFirebaseUid(
  client: DbClient,
  firebaseUid: string,
): Promise<string | null> {
  const rows = await client<{ user_id: string | null }[]>`
    SELECT private.user_id_for_firebase_uid(${firebaseUid}) AS user_id
  `;
  return rows[0]?.user_id ?? null;
}

export async function withActorTransaction<T>(
  sql: Sql,
  firebaseUid: string,
  run: (client: DbClient, actor: ResolvedActor) => Promise<T>,
): Promise<T> {
  const result = await sql.begin(async (tx) => {
    const userId = await userIdForFirebaseUid(tx, firebaseUid);
    if (userId === null) {
      throw new ApiError('ACCOUNT_DISABLED');
    }
    await tx`SELECT set_config('app.user_id', ${userId}, true)`;
    const actor = await resolveActor(tx, userId);
    return run(tx, actor);
  });
  return result as T;
}

export async function resolveActor(client: DbClient, userId: string): Promise<ResolvedActor> {
  const rows = await client<ActorRow[]>`
    SELECT
      u.user_id, u.full_name, u.phone, u.email, u.status, u.deleted_at,
      a.assignment_id, a.role, a.sub_role, a.status AS assignment_status,
      a.merchant_id, a.store_id, a.organization_id
    FROM public.users AS u
    LEFT JOIN public.role_assignments AS a
      ON a.user_id = u.user_id AND a.status <> 'revoked'
    WHERE u.user_id = ${userId}
    ORDER BY a.assignment_id
  `;

  const first = rows[0];
  if (!first || first.status !== 'active' || first.deleted_at !== null) {
    throw new ApiError('ACCOUNT_DISABLED');
  }

  const user: ActorUser = {
    userId: first.user_id,
    fullName: first.full_name,
    phone: first.phone,
    email: first.email,
    status: 'active',
  };

  const assignments: ActorAssignment[] = [];
  for (const row of rows) {
    if (row.assignment_id === null || row.role === null || row.assignment_status === null) {
      continue;
    }
    if (!isRoleName(row.role) || !isAssignmentStatus(row.assignment_status)) {
      throw new Error('Unexpected assignment row');
    }
    assignments.push({
      assignmentId: row.assignment_id,
      role: row.role,
      subRole: row.sub_role,
      status: row.assignment_status,
      merchantId: row.merchant_id,
      storeId: row.store_id,
      organizationId: row.organization_id,
    });
  }

  return { user, assignments };
}

export async function loadAssignment(
  client: DbClient,
  assignmentId: string,
): Promise<AssignmentRecord | null> {
  if (!isUuid(assignmentId)) {
    return null;
  }
  const rows = await client<AssignmentRow[]>`
    SELECT assignment_id, user_id, role, sub_role, status,
           merchant_id, store_id, organization_id
    FROM public.role_assignments
    WHERE assignment_id = ${assignmentId}
  `;
  const row = rows[0];
  return row ? toAssignmentRecord(row) : null;
}

export async function requireActiveContext(
  client: DbClient,
  userId: string,
  contextId: string | null | undefined,
): Promise<ActiveContext> {
  if (typeof contextId !== 'string' || !isUuid(contextId)) {
    throw new ApiError('FORBIDDEN');
  }

  const assignment = await loadAssignment(client, contextId);
  if (assignment === null) {
    throw new ApiError('FORBIDDEN');
  }

  const context = verifyContext(assignment, userId);
  await client`SELECT set_config('app.assignment_id', ${context.assignmentId}, true)`;
  return context;
}
