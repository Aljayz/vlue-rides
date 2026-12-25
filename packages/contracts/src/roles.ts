export const ROLE_NAMES = [
  'consumer',
  'driver_partner',
  'merchant_staff',
  'enterprise_member',
  'admin',
] as const;

export type RoleName = (typeof ROLE_NAMES)[number];

export const ASSIGNMENT_STATUSES = ['pending', 'approved', 'suspended', 'revoked'] as const;

export type AssignmentStatus = (typeof ASSIGNMENT_STATUSES)[number];

export const ADMIN_SUB_ROLES = ['super_admin', 'kyc_reviewer', 'support_agent'] as const;

export type AdminSubRole = (typeof ADMIN_SUB_ROLES)[number];

export const PERMISSION_ACTIONS = [
  'delivery.create',
  'delivery.readOwn',
  'delivery.readPending',
  'delivery.claim',
  'delivery.updateAssigned',
  'delivery.readAll',
  'delivery.reassign',
  'delivery.cancel',
  'gcash.verify',
  'cod.settle',
  'driver.readKyc',
  'driver.approve',
  'driver.suspend',
  'fare.edit',
  'admin.manage',
  'audit.read',
] as const;

export type PermissionAction = (typeof PERMISSION_ACTIONS)[number];

export const AUDIT_ACTIONS = [
  'context.switched',
  'file.url_issued',
  'role.approved',
  'role.suspended',
  'role.revoked',
  'kyc.submitted',
] as const;

export type AuditAction = (typeof AUDIT_ACTIONS)[number];
