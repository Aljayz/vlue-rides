import { resolveActor, withActorTransaction, type Sql } from '../context.ts';
import { defaultLogger, jsonResponse, runHandler, type Logger, type RequestHandler } from '../http.ts';
import { verifyRequestToken, type TokenVerifier } from '../token-verifier.ts';

export interface MeHandlerDeps {
  verifier: TokenVerifier;
  sql: Sql;
  logger?: Logger;
}

export function createMeHandler(deps: MeHandlerDeps): RequestHandler {
  const logger = deps.logger ?? defaultLogger;

  return (request) =>
    runHandler(request, logger, async (requestId) => {
      const firebaseUid = await verifyRequestToken(request, deps.verifier);
      const body = await withActorTransaction(deps.sql, firebaseUid, async (tx, { userId }) => {
        const actor = await resolveActor(tx, userId);
        return { user: actor.user, assignments: actor.assignments };
      });
      return jsonResponse(body, 200, requestId);
    });
}
