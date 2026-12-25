import { createHealthHandler } from '../../../packages/server/src/handlers/health.ts';
import { getRuntime } from '../_shared/runtime.ts';

const handler = createHealthHandler({ environment: getRuntime().environment });

Deno.serve(handler);
