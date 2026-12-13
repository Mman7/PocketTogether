# Callable Cloud Functions API

All functions use Firebase Callable Functions v2 in `us-central1`. Except where noted, requests require a signed-in Firebase Auth user. Inputs are validated by Zod at the callable boundary; room and expense authorization is repeated in backend services because Admin SDK operations bypass Firestore rules.

Every response below is the callable result object/value. Validation failures generally use `invalid-argument`; missing authentication uses `unauthenticated`. Other expected codes include `not-found`, `permission-denied`, `failed-precondition`, `deadline-exceeded`, and `already-exists`.

## Room functions

| Callable | Request | Response | Authorization and effects |
| --- | --- | --- | --- |
| `createRoom` | `{ name, currency? }` | `{ roomId, inviteCode, expiresAt }` | Any signed-in user. Name is trimmed and 1–20 characters; currency is a three-letter uppercase code and defaults to `MYR`. Creates room, owner membership, `room_created` activity, and a one-day invite transactionally. |
| `createRoomInvite` | `{ roomId }` | `{ inviteCode, expiresAt }` | Room owner. Creates a new active invite expiring in one day. |
| `joinRoom` | `{ inviteCode, eventId? }` | `{ roomId, status: "joined" \| "already-member" }` | Signed-in user with a valid active, unexpired invite. A new join creates membership and activity, then attempts a notification. `eventId` participates in activity document identity. |
| `getRoomMembers` | `{ roomId }` | `[{ userId, displayName, role, joinedAt }]` | Room members only. Reads membership documents and profile names through Admin SDK. |
| `renameRoom` | `{ roomId, name }` | `{ roomId, name }` | Room owner only. Name is trimmed and 1–20 characters; updates the room and records `room_renamed`. |
| `removeRoomMember` | `{ roomId, memberId, eventId? }` | `{ roomId, memberId }` | Room owner only; owner cannot remove themself. Deletes member record, removes their ID from the room, and logs `member_removed`. No push notification is sent. |
| `deleteRoom` | `{ roomId }` | `{ roomId }` | Room owner only. Deletes the room and its members, expenses, activity logs, and related invites in bounded batches. |

Invite codes are normalized to uppercase and accept 6–8 alphanumeric characters; generated codes are eight characters. The invite itself expires after one day.

## Expense functions

An expense request contains `roomId`, `expenseId`, `amountInCents`, `category`, `paidByUserId`, `createdByUserId`, `splitAmountsInCents`, and `expenseDate`; `note`, `transferMethod`, and `transferToUserId` are optional. Amount and split values must be positive safe integers, splits must be non-empty and sum exactly to the total, and all participants must be room members. `expenseDate` may be a Firestore timestamp, a valid Date, or a parseable date string.

| Callable | Request | Response | Authorization and effects |
| --- | --- | --- | --- |
| `createExpense` | Full expense input | `{ expenseId }` | Signed-in room member; creator ID must equal caller UID. Writes expense, summary changes, and activity in one transaction. Repeating the same expense ID and same payload is idempotent; a different payload with that ID returns `already-exists`. Attempts an expense-created push after commit. |
| `updateExpense` | Full expense input including existing `expenseId` | `{ expenseId }` | Signed-in room member; original `createdByUserId` cannot be changed. Reverses previous summary contributions, applies new contributions, preserves `createdAt`, and writes activity transactionally. Attempts an expense-updated push after commit. |
| `deleteExpense` | `{ roomId, expenseId }` | `{ expenseId }` | Signed-in room member. Deletes the expense, reverses summary contributions, and writes activity transactionally. Deleting an already-missing expense succeeds without further writes. No push is sent. |
| `rebuildExpenseSummaries` | `{ roomId }` | `{ roomId, expenseCount }` | Authenticated user with Auth custom claim `admin: true`. Recomputes room and payer totals from source expense documents. See [Firebase operations](firebase-operations.md) for safe use. |

The summary month is UTC `yyyy-MM` based on `expenseDate`. Each mutation updates room all-time/monthly totals and payer all-time/monthly totals. The counters include records categorized as `Transfer`; the client spending charts exclude them. See [ledger and statistics behavior](ledger-and-statistics.md).

## Idempotency and activity

Expense create uses the client-supplied `expenseId` as an idempotency key and compares the persisted payload on retry. Join and member-removal requests accept an optional `eventId` for activity document identity. Notification delivery also uses a backend event ID to suppress duplicate sends after a successful send. Callers should reuse stable event IDs when retrying a logical membership action.

Activity records are append-only and are written in the same transaction as their associated mutation (room deletion is the exception because it removes the room's history). Push notifications are sent after the transaction. See [push notification contract](notifications.md).

## Error handling

| Code | Typical meaning |
| --- | --- |
| `unauthenticated` | No signed-in Firebase Auth identity. |
| `invalid-argument` | Malformed or inconsistent request, invalid participant, or invalid split. |
| `permission-denied` | Caller is not a room member/owner, or lacks the admin claim. |
| `not-found` | Room, invite, member, or expense required by the operation does not exist. |
| `already-exists` | Expense ID is already associated with a different payload. |
| `failed-precondition` | Invite revoked/unavailable, owner-removal attempt, or invalid stored state. |
| `deadline-exceeded` | Invite has expired. |

## Source locations

- Exports and region: `functions/src/index.ts`
- Room callable adapters, validation, and service: `functions/src/rooms/`
- Expense callable adapters, validation, and service: `functions/src/expenses/`
- Notification sender: `functions/src/notifications/`
