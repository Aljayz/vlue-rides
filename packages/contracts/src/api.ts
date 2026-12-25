import { z } from 'zod';
import { ERROR_CODES } from './errors.ts';
import { ASSIGNMENT_STATUSES, PERMISSION_ACTIONS, ROLE_NAMES } from './roles.ts';

export const errorCodeSchema = z.enum(ERROR_CODES);

export const errorEnvelopeSchema = z.object({
  error: z.object({
    code: errorCodeSchema,
    message: z.string(),
    requestId: z.uuid(),
  }),
});
export type ErrorEnvelope = z.infer<typeof errorEnvelopeSchema>;

export const healthResponseSchema = z.object({
  ok: z.literal(true),
  environment: z.string(),
});
export type HealthResponse = z.infer<typeof healthResponseSchema>;

export const userSchema = z.object({
  userId: z.uuid(),
  fullName: z.string().nullable(),
  phone: z.string().nullable(),
  email: z.string().nullable(),
  status: z.enum(['active', 'suspended', 'deleted']),
});
export type ApiUser = z.infer<typeof userSchema>;

export const assignmentSchema = z.object({
  assignmentId: z.uuid(),
  role: z.enum(ROLE_NAMES),
  subRole: z.string().nullable(),
  status: z.enum(ASSIGNMENT_STATUSES),
  merchantId: z.uuid().nullable(),
  storeId: z.uuid().nullable(),
  organizationId: z.uuid().nullable(),
});
export type ApiAssignment = z.infer<typeof assignmentSchema>;

export const meResponseSchema = z.object({
  user: userSchema,
  assignments: z.array(assignmentSchema),
});
export type MeResponse = z.infer<typeof meResponseSchema>;

export const activeContextSchema = z.object({
  assignmentId: z.uuid(),
  userId: z.uuid(),
  role: z.enum(ROLE_NAMES),
  subRole: z.string().nullable(),
  merchantId: z.uuid().nullable(),
  storeId: z.uuid().nullable(),
  organizationId: z.uuid().nullable(),
  permissions: z.array(z.enum(PERMISSION_ACTIONS)),
});
export type ActiveContext = z.infer<typeof activeContextSchema>;
