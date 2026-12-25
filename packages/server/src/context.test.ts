import { describe, expect, it } from 'vitest';
import { ApiError } from './errors.ts';
import { verifyContext, type AssignmentRecord } from './context.ts';

const base: AssignmentRecord = {
  assignmentId: '20000000-0000-4000-8000-000000000001',
  userId: '10000000-0000-4000-8000-000000000001',
  role: 'consumer',
  subRole: null,
  status: 'approved',
  merchantId: null,
  storeId: null,
  organizationId: null,
};

function expectForbidden(run: () => unknown): void {
  try {
    run();
  } catch (error) {
    expect(error).toBeInstanceOf(ApiError);
    expect(error).toMatchObject({ code: 'FORBIDDEN', status: 403 });
    return;
  }
  throw new Error('Expected FORBIDDEN');
}

describe('verifyContext', () => {
  it('builds an ActiveContext with permissions for an approved owned assignment', () => {
    expect(verifyContext(base, base.userId)).toEqual({
      assignmentId: base.assignmentId,
      userId: base.userId,
      role: 'consumer',
      subRole: null,
      merchantId: null,
      storeId: null,
      organizationId: null,
      permissions: ['delivery.create', 'delivery.readOwn'],
    });
  });

  it('includes tenant fields and admin sub-role permissions', () => {
    const kyc: AssignmentRecord = {
      ...base,
      assignmentId: '20000000-0000-4000-8000-000000000013',
      role: 'admin',
      subRole: 'kyc_reviewer',
    };

    expect(verifyContext(kyc, base.userId)).toMatchObject({
      role: 'admin',
      subRole: 'kyc_reviewer',
      permissions: ['driver.readKyc', 'driver.approve', 'driver.suspend'],
    });

    const owner: AssignmentRecord = {
      ...base,
      assignmentId: '20000000-0000-4000-8000-000000000007',
      role: 'merchant_staff',
      subRole: 'owner',
      merchantId: '30000000-0000-4000-8000-000000000001',
    };

    expect(verifyContext(owner, base.userId)).toMatchObject({
      role: 'merchant_staff',
      subRole: 'owner',
      merchantId: '30000000-0000-4000-8000-000000000001',
      permissions: [],
    });
  });

  it.each(['pending', 'suspended', 'revoked'] as const)(
    'rejects an owned %s assignment',
    (status) => {
      expectForbidden(() => verifyContext({ ...base, status }, base.userId));
    },
  );

  it("rejects another user's approved assignment", () => {
    expectForbidden(() =>
      verifyContext(base, '10000000-0000-4000-8000-000000000005'),
    );
  });

  it('rejects an assignment suspended after /me returned it', () => {
    const loaded = verifyContext(base, base.userId);
    expect(loaded.assignmentId).toBe(base.assignmentId);

    const refreshed = { ...base, status: 'suspended' as const };
    expectForbidden(() => verifyContext(refreshed, base.userId));
  });
});
