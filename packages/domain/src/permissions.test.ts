import { describe, expect, it } from 'vitest';
import type { AssignmentStatus, PermissionAction, RoleName } from '@courier/contracts';
import { can, permissionsFor } from './permissions';

type AssignmentInput = {
  role: RoleName;
  subRole: string | null;
  status: AssignmentStatus;
};

const assignment = (
  input: Partial<AssignmentInput> & Pick<AssignmentInput, 'role'>,
): AssignmentInput => ({
  subRole: null,
  status: 'approved',
  ...input,
});

const CONSUMER_ACTIONS: PermissionAction[] = ['delivery.create', 'delivery.readOwn'];
const DRIVER_ACTIONS: PermissionAction[] = [
  'delivery.readPending',
  'delivery.claim',
  'delivery.updateAssigned',
];
const KYC_ACTIONS: PermissionAction[] = ['driver.readKyc', 'driver.approve', 'driver.suspend'];
const SUPPORT_ACTIONS: PermissionAction[] = [
  'delivery.readAll',
  'delivery.reassign',
  'delivery.cancel',
  'gcash.verify',
  'cod.settle',
];
const ADMIN_ACTIONS: PermissionAction[] = [
  ...KYC_ACTIONS,
  ...SUPPORT_ACTIONS,
  'fare.edit',
  'admin.manage',
  'audit.read',
];

const sorted = (actions: readonly PermissionAction[]) => [...actions].sort();

describe('permissionsFor', () => {
  it('grants an approved consumer delivery create and own-read only', () => {
    expect(permissionsFor(assignment({ role: 'consumer' }))).toEqual(CONSUMER_ACTIONS);
  });

  it('grants an approved driver partner pending-list, claim, and assigned update', () => {
    expect(permissionsFor(assignment({ role: 'driver_partner' }))).toEqual(DRIVER_ACTIONS);
  });

  it('grants an approved super_admin all 11 admin actions and not delivery.create', () => {
    const permissions = permissionsFor(assignment({ role: 'admin', subRole: 'super_admin' }));
    expect(permissions).toHaveLength(11);
    expect(sorted(permissions)).toEqual(sorted(ADMIN_ACTIONS));
    expect(permissions).not.toContain('delivery.create');
    expect(permissions).not.toContain('delivery.readOwn');
  });

  it('grants an approved kyc_reviewer driver KYC and approval actions only', () => {
    expect(sorted(permissionsFor(assignment({ role: 'admin', subRole: 'kyc_reviewer' })))).toEqual(
      sorted(KYC_ACTIONS),
    );
  });

  it('grants an approved support_agent operations actions only', () => {
    expect(
      sorted(permissionsFor(assignment({ role: 'admin', subRole: 'support_agent' }))),
    ).toEqual(sorted(SUPPORT_ACTIONS));
  });

  it('grants nothing to an approved admin with an unknown or missing sub-role', () => {
    expect(permissionsFor(assignment({ role: 'admin', subRole: null }))).toEqual([]);
    expect(permissionsFor(assignment({ role: 'admin', subRole: 'unknown' }))).toEqual([]);
  });

  it.each(['pending', 'suspended', 'revoked'] as const)(
    'grants nothing when status is %s',
    (status) => {
      expect(permissionsFor(assignment({ role: 'consumer', status }))).toEqual([]);
      expect(permissionsFor(assignment({ role: 'driver_partner', status }))).toEqual([]);
      expect(permissionsFor(assignment({ role: 'admin', subRole: 'super_admin', status }))).toEqual(
        [],
      );
    },
  );

  it('grants nothing to merchant_staff and enterprise_member in v1', () => {
    expect(permissionsFor(assignment({ role: 'merchant_staff', subRole: 'owner' }))).toEqual([]);
    expect(permissionsFor(assignment({ role: 'enterprise_member', subRole: 'org_admin' }))).toEqual(
      [],
    );
  });

  it('returns a fresh array that callers cannot mutate', () => {
    const first = permissionsFor(assignment({ role: 'consumer' }));
    first.push('audit.read');
    expect(permissionsFor(assignment({ role: 'consumer' }))).toEqual(CONSUMER_ACTIONS);
  });
});

describe('can', () => {
  it('returns true only for an action granted to the assignment', () => {
    const consumer = assignment({ role: 'consumer' });
    expect(can(consumer, 'delivery.create')).toBe(true);
    expect(can(consumer, 'delivery.readAll')).toBe(false);
  });

  it('returns false when the assignment is not approved', () => {
    expect(can(assignment({ role: 'consumer', status: 'suspended' }), 'delivery.create')).toBe(false);
  });
});
