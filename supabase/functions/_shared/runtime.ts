import postgres from 'postgres';
import type { Sql } from '../../../packages/server/src/context.ts';
import type { TokenVerifier } from '../../../packages/server/src/token-verifier.ts';
import { createFirebaseVerifier } from './firebase-verifier.ts';

export interface Runtime {
  sql: Sql;
  verifier: TokenVerifier;
  environment: string;
}

let cached: Runtime | null = null;

function requiredEnv(name: string): string {
  const value = Deno.env.get(name);
  if (value === undefined || value.trim() === '') {
    throw new Error(`Missing environment variable: ${name}`);
  }
  return value;
}

export function getRuntime(): Runtime {
  if (cached !== null) {
    return cached;
  }

  const supabaseUrl = requiredEnv('SUPABASE_URL');
  const apiDatabaseUrl = requiredEnv('API_DATABASE_URL');
  const firebaseProjectId = requiredEnv('FIREBASE_PROJECT_ID');
  const environment = requiredEnv('ENVIRONMENT');

  new URL(supabaseUrl);

  const sql = postgres(apiDatabaseUrl, {
    prepare: false,
    max: 5,
    idle_timeout: 20,
  });

  cached = {
    sql,
    verifier: createFirebaseVerifier({ projectId: firebaseProjectId }),
    environment,
  };
  return cached;
}
