import { describe, expect, it } from 'vitest';
import { MSG_DELETE_FAILED, deleteAccountErrorMessage, soleAdminMessage } from './deleteAccountError';

describe('deleteAccountErrorMessage', () => {
  it('passes the "Transfer admin first" message through as the database wrote it', () => {
    const raw = { code: 'P0001', message: 'Transfer admin first: you’re the only admin of Brampton Weekend Football.' };
    expect(deleteAccountErrorMessage(raw)).toBe(raw.message);
    const straight = { code: 'P0001', message: "Transfer admin first: you're the only admin of Group one." };
    expect(deleteAccountErrorMessage(straight)).toBe(straight.message);
  });
  it('falls back to the generic message for anything else, never the raw text', () => {
    expect(deleteAccountErrorMessage(new TypeError('Failed to fetch'))).toBe(MSG_DELETE_FAILED);
    expect(deleteAccountErrorMessage({ code: '42501', message: 'not signed in' })).toBe(MSG_DELETE_FAILED);
    expect(deleteAccountErrorMessage(null)).toBe(MSG_DELETE_FAILED);
    expect(deleteAccountErrorMessage('Transfer admin first: a string, not an error')).toBe(MSG_DELETE_FAILED);
  });
  it('the generic message is the one Settings showed before', () => {
    expect(MSG_DELETE_FAILED).toBe('Couldn’t delete your account. Please try again.');
  });
});

describe('soleAdminMessage', () => {
  it('says to transfer admin first when you are a group\'s only admin', () => {
    expect(soleAdminMessage('Brampton Weekend Football')).toBe(
      'Transfer admin first: you’re the only admin of Brampton Weekend Football.',
    );
  });
  it('is null when nothing blocks deleting (or the answer has not arrived)', () => {
    expect(soleAdminMessage(null)).toBeNull();
    expect(soleAdminMessage(undefined)).toBeNull();
    expect(soleAdminMessage('')).toBeNull();
  });
});
