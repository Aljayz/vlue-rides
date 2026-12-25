import type { AuditAction, RoleName } from '@courier/contracts';
import type { DbClient } from './context.ts';

export interface AuditInput {
  actorUserId: string;
  actorRole: RoleName;
  actorSubRole: string | null;
  assignmentId: string;
  scopeType: string;
  scopeId?: string | null;
  action: AuditAction;
  targetType: string;
  targetId: string;
  oldValues?: unknown;
  newValues?: unknown;
  requestId: string;
}

function jsonParam(value: unknown): string | null {
  if (value === undefined || value === null) {
    return null;
  }
  return JSON.stringify(value);
}

export async function writeAudit(client: DbClient, input: AuditInput): Promise<void> {
  const oldValues = jsonParam(input.oldValues);
  const newValues = jsonParam(input.newValues);

  await client`
    INSERT INTO public.audit_logs (
      actor_user_id, actor_role, actor_sub_role, assignment_id,
      scope_type, scope_id, action, target_type, target_id,
      old_values, new_values, request_id
    ) VALUES (
      ${input.actorUserId}, ${input.actorRole}, ${input.actorSubRole}, ${input.assignmentId},
      ${input.scopeType}, ${input.scopeId ?? null}, ${input.action}, ${input.targetType}, ${input.targetId},
      ${oldValues}::jsonb, ${newValues}::jsonb, ${input.requestId}
    )
  `;
}
