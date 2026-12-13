# Push notification contract

Cloud Functions send Firebase Cloud Messaging notifications for selected room events. The durable in-app history is the Firestore activity log; push delivery is best effort and is not the activity record.

## Supported events

| Event | Recipient | Notification title/body | Data payload |
| --- | --- | --- | --- |
| Expense created | Current room members except the actor | `New expense in {roomName}` / `{actorName} added {category} - {currency} {amount}` | `type=expense_created`, `roomId`, `expenseId` |
| Expense updated | Current room members except the actor | `Expense updated in {roomName}` / `{actorName} added {category} - {currency} {amount}` | `type=expense_updated`, `roomId`, `expenseId` |
| Member joined | Current room members except the joining member | `New member in {roomName}` / `A new member joined the room.` | `type=member_joined`, `roomId` |

Room creation, room rename, member removal, and expense deletion currently write activity entries where applicable, but do not send push notifications. An invite accepted by a user already in the room does not create another join event or send a join notification.

## Payload rules and app behavior

The Flutter parser accepts only the three `type` values above and requires a non-empty `roomId`. Expense events also require a non-empty `expenseId`. Unknown or malformed payloads are ignored.

- **Foreground:** a valid payload causes the app to show the message title in a snackbar. If the notification title is absent, it shows `New PocketTogether activity`.
- **Tap from background or terminated:** expense notifications navigate to `/rooms?tab=history`; member-joined notifications navigate to `/rooms`.
- The current routes do not deep-link to a specific room or expense, even though the IDs are in the payload.
- If a notification is tapped while signed out, the app routes to login and does not preserve a destination after a completed sign-in. If auth is still initializing, it holds the notification temporarily and then navigates after sign-in.
- The background message handler initializes Firebase; it does not render a separate local notification UI.

## Device token lifecycle

`FcmService` requests notification permission when status is undetermined, enables foreground presentation options, listens to auth and token-refresh changes, and stores a token under:

```text
users/{userId}/fcmTokens/{tokenDocumentId}
```

Documents contain `token`, `platform`, `createdAt`, and `updatedAt`. When the authenticated user changes, the current token document for the previous user is removed. Tokens rejected by FCM as unregistered or invalid are deleted by the backend sender. Other send errors are logged and retained for a later attempt/token refresh.

## Delivery and retry behavior

The sender stores an idempotency record at `rooms/{roomId}/notificationEvents/{eventId}`. A record already marked `sent` suppresses another send. Other existing records are retried. On successful completion the record is marked `sent`; an exception before that leaves it eligible for a later retry when the same event is attempted again. There is no scheduled retry worker in this repository.

Callers catch notification delivery failures after the business transaction and log them. Therefore a successful expense or room join remains successful even if notification delivery fails. The expense update body currently uses the wording “added”; adjust it alongside client-visible contract changes if update-specific wording is desired.

## Changing the contract

When adding or changing an event, update the backend notification producer, `RoomNotification` data, the Flutter `NotificationPayload` parser, navigation behavior in `lib/app/app.dart`, tests, and this document together. Keep all FCM data values strings.

## Relevant implementation

- `functions/src/notifications/notification.service.ts` sends to member tokens and removes invalid tokens.
- `functions/src/expenses/expense.service.ts` emits expense notifications.
- `functions/src/rooms/room.service.ts` emits member-joined notifications.
- `lib/core/notifications/notification_payload.dart` validates payloads.
- `lib/core/notifications/fcm_service.dart` manages device tokens.
- `lib/core/notifications/notification_handler.dart` handles foreground and tap events.
