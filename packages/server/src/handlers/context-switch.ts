import { z } from 'zod';
import { writeAudit } from '../audit.ts';
import {
  loadAssignment,
  verifyContext,
  withActorTransaction,
  type Sql,
} from '../context.ts';
import { ApiError } from '../errors.ts';
import {
  defaultLogger,
  jsonResponse,
  readJsonBody,
  runHandler,
  type Logger,
  type RequestHandler,
} from '../http.ts';
import { verifyRequestToken, type TokenVerifier } from '../token-verifier.ts';

const contextSwitchSchema = z.strictObject({
  assignmentId: z.uuid(),
});

export interface ContextSwitchHandlerDeps {
  verifier: TokenVerifier;
  sql: Sql;
  logger?: Logger;
}

export function createContextSwitchHandler(deps: ContextSwitchHandlerDeps): RequestHandler {
  const logger = deps.logger ?? defaultLogger;

  return (request) =>
    runHandler(request, logger, async (requestId) => {
      const firebaseUid = await verifyRequestToken(request, deps.verifier);

      const context = await withActorTransaction(deps.sql, firebaseUid, async (tx, actor) => {
        const body = await readJsonBody(request);
        const parsed = contextSwitchSchema.safeParse(body);
        if (!parsed.success) {
          throw new ApiError('VALIDATION_ERROR');
        }

        const assignment = await loadAssignment(tx, parsed.data.assignmentId);
        if (assignment === null) {
          throw new ApiError('FORBIDDEN');
        }

        const active = verifyContext(assignment, actor.user.userId);
        await tx`SELECT set_config('app.assignment_id', ${active.assignmentId}, true)`;

        await writeAudit(tx, {
          actorUserId: actor.user.userId,
          actorRole: active.role,
          actorSubRole: active.subRole,
          assignmentId: active.assignmentId,
          scopeType: 'user',
          scopeId: actor.user.userId,
          action: 'context.switched',
          targetType: 'role_assignment',
          targetId: active.assignmentId,
          requestId,
        });

        return active;
      });

      return jsonResponse(context, 200, requestId);
    });
}
