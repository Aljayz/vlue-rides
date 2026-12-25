import { createContextSwitchHandler } from '../../../packages/server/src/handlers/context-switch.ts';
import { getRuntime } from '../_shared/runtime.ts';

const runtime = getRuntime();
const handler = createContextSwitchHandler({ verifier: runtime.verifier, sql: runtime.sql });

Deno.serve(handler);
