import { describe, expect, it } from 'vitest';
import { normalizePhPhone } from './phone';

describe('normalizePhPhone', () => {
  it.each([
    ['09171234567', '+639171234567'],
    ['+63 917 123 4567', '+639171234567'],
    ['639171234567', '+639171234567'],
    [' 0917 123 4567 ', '+639171234567'],
    ['0917-123-4567', '+639171234567'],
  ])('normalizes %s to %s', (input, expected) => {
    expect(normalizePhPhone(input)).toBe(expected);
  });

  it.each([
    '0917123456',
    '091712345678',
    '0917-abc-4567',
    '',
    '+63 917 123 456',
    '+63 917 123 45678',
    '+1 415 555 0100',
    '08171234567',
  ])('rejects %s', (input) => {
    expect(normalizePhPhone(input)).toBeNull();
  });
});
