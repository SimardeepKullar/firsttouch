// Turns whatever went wrong while deleting the account into one sentence for the player.
// Plain function (no React, no network) so it can be tested.

export const MSG_DELETE_FAILED = 'Couldn’t delete your account. Please try again.';

/** delete_my_account() refuses for a group's only admin with
 *  "Transfer admin first: you're the only admin of {group}." That text is written for the
 *  player, so it is shown as is. supabase-js returns database errors as an object with
 *  `code` and `message`; anything else gets the generic message, never the raw text. */
export function deleteAccountErrorMessage(error: unknown): string {
  if (typeof error !== 'object' || error === null) return MSG_DELETE_FAILED;
  const { message } = error as { message?: unknown };
  if (typeof message === 'string' && message.startsWith('Transfer admin first:')) return message;
  return MSG_DELETE_FAILED;
}

/** What the Delete account dialog says as soon as it opens, from my_sole_admin_group():
 *  the group where you're the only admin, or null when nothing blocks deleting. */
export function soleAdminMessage(groupName: string | null | undefined): string | null {
  return groupName ? `Transfer admin first: you’re the only admin of ${groupName}.` : null;
}
