import { defaultLogger, jsonResponse, runHandler, type Logger, type RequestHandler } from '../http.ts';

export interface HealthHandlerDeps {
  environment: string;
  logger?: Logger;
}

export function createHealthHandler(deps: HealthHandlerDeps): RequestHandler {
  const logger = deps.logger ?? defaultLogger;

  return (request) =>
    runHandler(request, logger, async (requestId) =>
      jsonResponse({ ok: true, environment: deps.environment }, 200, requestId),
    );
}
