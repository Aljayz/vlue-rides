import { createMeHandler } from '../../../packages/server/src/handlers/me.ts';
import { getRuntime } from '../_shared/runtime.ts';

const runtime = getRuntime();
const handler = createMeHandler({ verifier: runtime.verifier, sql: runtime.sql });

Deno.serve(handler);
