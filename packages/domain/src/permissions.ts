import type { AssignmentStatus, PermissionAction, RoleName } from '@courier/contracts';

export interface AssignmentForPermissions {
  role: RoleName;
  subRole: string | null;
  status: AssignmentStatus;
}

const CONSUMER_PERMISSIONS: readonly PermissionAction[] = ['delivery.create', 'delivery.readOwn'];

const DRIVER_PERMISSIONS: readonly PermissionAction[] = [
  'delivery.readPending',
  'delivery.claim',
  'delivery.updateAssigned',
];

const KYC_REVIEWER_PERMISSIONS: readonly PermissionAction[] = [
  'driver.readKyc',
  'driver.approve',
  'driver.suspend',
];

const SUPPORT_AGENT_PERMISSIONS: readonly PermissionAction[] = [
  'delivery.readAll',
  'delivery.reassign',
  'delivery.cancel',
  'gcash.verify',
  'cod.settle',
];

const SUPER_ADMIN_PERMISSIONS: readonly PermissionAction[] = [
  ...KYC_REVIEWER_PERMISSIONS,
  ...SUPPORT_AGENT_PERMISSIONS,
  'fare.edit',
  'admin.manage',
  'audit.read',
];

const ADMIN_PERMISSIONS: Record<string, readonly PermissionAction[]> = {
  super_admin: SUPER_ADMIN_PERMISSIONS,
  kyc_reviewer: KYC_REVIEWER_PERMISSIONS,
  support_agent: SUPPORT_AGENT_PERMISSIONS,
};

export function permissionsFor(assignment: AssignmentForPermissions): PermissionAction[] {
  if (assignment.status !== 'approved') {
    return [];
  }

  switch (assignment.role) {
    case 'consumer':
      return [...CONSUMER_PERMISSIONS];
    case 'driver_partner':
      return [...DRIVER_PERMISSIONS];
    case 'admin': {
      if (assignment.subRole === null) {
        return [];
      }
      const permissions = ADMIN_PERMISSIONS[assignment.subRole];
      return permissions ? [...permissions] : [];
    }
    case 'merchant_staff':
    case 'enterprise_member':
      return [];
    default:
      return [];
  }
}

export function can(assignment: AssignmentForPermissions, action: PermissionAction): boolean {
  return permissionsFor(assignment).includes(action);
}
