# Push notifications and FCM

This guide follows a notification from the first app launch, through token storage and server-side sending, to display or tap handling in Flutter. Push messages are a best-effort way to alert room members. Firestore activity logs remain the durable record of what happened.

## What FCM is

Firebase Cloud Messaging (FCM) is Google's service for routing messages from a trusted application server to installed app instances. The app's Firebase Messaging SDK registers the app instance and obtains an FCM registration token. The app server stores that token and later asks FCM to send a message to it. FCM accepts the request and routes it through the platform transport: Android's transport, Apple's APNs for iOS, or Web Push for web. The platform and device deliver it to the app, where OS notification handling or app code responds based on app state.

FCM is the delivery service; it does not decide which PocketTogether room members should receive a message. PocketTogether's Cloud Functions choose recipients and build the message. FCM also does not store our activity history or guarantee that every push is shown. A device may be offline, notifications may be disabled, or a token may no longer be valid.

```mermaid
sequenceDiagram
    participant App as PocketTogether app
    participant FCM as FCM SDK / service
    participant DB as Firestore
    participant Fn as Cloud Function
    participant OS as Platform push service / OS
    App->>FCM: Get app-instance registration token
    App->>DB: Save token under signed-in user
    App->>Fn: Create expense or join room
    Fn->>DB: Commit mutation and activity first
    Fn->>DB: Find current room members' tokens
    Fn->>FCM: Send title, body, and data to tokens
    FCM->>OS: Route message to each target device
    OS-->>App: Display notification or deliver message
```

## 1. Firebase setup and app startup

`lib/main.dart` initializes Firebase using the platform options in `lib/firebase_options.dart`, then registers `firebaseMessagingBackgroundHandler` with `FirebaseMessaging.onBackgroundMessage`. It creates `FcmService` and starts `initialize()` without blocking `runApp`. This means token setup happens asynchronously while the app UI starts.

The same startup code creates a `NotificationHandler` and passes it into `PocketTogetherApp`. The handler subscribes to foreground messages and notification taps once the app state is set up. The background entry point is top-level and marked `@pragma('vm:entry-point')` so it can be called by the platform in a separate Flutter execution context.

## 2. How the app gets its first token

`FcmService.initialize()` in `lib/core/notifications/fcm_service.dart` performs these steps:

1. It reads the current notification permission status. If it is `notDetermined`, it asks for alert, badge, and sound permission and allows provisional permission. If permission was already decided, it does not ask again here. It then enables foreground notification presentation options.
2. It subscribes to Firebase Authentication state changes and to `FirebaseMessaging.onTokenRefresh`.
3. It processes the current authenticated user. If there is no signed-in user yet, it does not write a token. When a user signs in, it calls `FirebaseMessaging.instance.getToken()` to obtain the app instance's current FCM registration token.
4. If a token is returned, it saves it in that user's Firestore subcollection. The token is a destination address for this installed app instance, not a PocketTogether user ID. A user signed in on several devices can have several token documents.

The path is:

```text
users/{userId}/fcmTokens/{tokenDocumentId}
```

Each document stores `token`, `platform`, `createdAt`, and `updatedAt`. The client searches for an existing document with the same token before writing, so refreshes update the existing record instead of creating a duplicate. The Firestore rules allow a signed-in user to read, create, update, or delete tokens only in their own user document.

If token retrieval returns `null`, no document is saved. Initialization and queued token/auth operations catch and log errors so an FCM failure does not prevent the app from starting.

## 3. Token refresh and account changes

FCM tokens can change. The service listens to `onTokenRefresh` and saves each refreshed token for the currently signed-in user. It serializes auth and token operations through a queue to avoid racing writes.

When the signed-in account changes, the service deletes the currently known token record from the previous user's collection, sets the new user as current, gets the current FCM token, and stores it for the new user. On sign-out, the previous user's current token is removed and there is no new user to register. This is why the token is associated with an authenticated PocketTogether account even though FCM itself addresses an app installation.

## 4. Who sends a notification and when

The Flutter client does not send pushes. Selected backend operations call `notifyRoomMembers()` in `functions/src/notifications/notification.service.ts`, which uses the Firebase Admin Messaging SDK. The current events are:

| Event | Recipients | FCM title and body | Data |
| --- | --- | --- | --- |
| Expense created | Current room members except the actor | `New expense in {roomName}` / `{actorName} added {category} - {currency} {amount}` | `type=expense_created`, `roomId`, `expenseId` |
| Expense updated | Current room members except the actor | `Expense updated in {roomName}` / `{actorName} added {category} - {currency} {amount}` | `type=expense_updated`, `roomId`, `expenseId` |
| Member joined | Current room members except the joining member | `New member in {roomName}` / `A new member joined the room.` | `type=member_joined`, `roomId` |

Room creation, room rename, member removal, and expense deletion do not currently send push notifications. Joining a room as an existing member does not emit another join notification.

For expense create/update and room join, the business transaction and activity log are saved first. Notification sending happens after the transaction. A failed send therefore does not undo the expense or membership change. The backend reads current room members' `fcmTokens` documents, excludes the actor, and sends to the remaining tokens in groups of up to 500. Each FCM message contains both:

- A **notification payload** with a title and body, which the OS can display when the app is in the background.
- A **data payload** with string values (`type`, `roomId`, and sometimes `expenseId`), which the app uses to validate the event and choose navigation.

The backend writes an idempotency record at `rooms/{roomId}/notificationEvents/{eventId}`. If its status is already `sent`, it skips the send. Otherwise it attempts delivery and marks the record sent after the send loop completes. There is no scheduled retry worker in this repository; an unsuccessful event can be attempted again only if the same event is invoked again. FCM-invalid or unregistered tokens are deleted. Other send errors are logged and their token documents are retained.

## 5. What happens on the device

`NotificationHandler` in `lib/core/notifications/notification_handler.dart` handles these entry points:

- **App in foreground:** `FirebaseMessaging.onMessage` receives a `RemoteMessage`. `NotificationPayload.tryParse()` must accept its data before the app shows a snackbar using the notification title, or `New PocketTogether activity` if there is no title. Foreground presentation options are enabled, though this handler itself shows a snackbar.
- **App in background, user taps notification:** `FirebaseMessaging.onMessageOpenedApp` receives the message and the handler parses its data.
- **App was terminated, user taps notification to launch it:** `getInitialMessage()` retrieves the launch message and sends it through the same tap handling path.
- **Background delivery without a tap:** `firebaseMessagingBackgroundHandler` initializes Firebase. It currently does not do extra work or create a separate local notification UI; the notification payload is handled for display by the platform/FCM integration.

The parser accepts only `expense_created`, `expense_updated`, and `member_joined`. It requires a non-empty `roomId`; expense events also require a non-empty `expenseId`. Unknown or incomplete data is ignored. Tap events with a repeated message ID are handled once per app process.

After parsing, `lib/app/app.dart` routes expense notifications to `/rooms?tab=history` and member-joined notifications to `/rooms`. These routes do not open the exact room or expense, despite the IDs being present in the payload. If the user is signed out and auth is still initializing, the app holds the notification until sign-in state resolves. If the user is already known to be signed out, it goes to login without retaining the destination after login.

## Delivery and development limits

Push delivery is best effort, not a transaction guarantee. The Firestore activity log is the source for durable in-app history. The configured Firebase emulators do not deliver FCM messages, so push delivery needs a real Firebase project and a supported Android device configuration. This app currently uses `getToken()` and the token-targeted Admin SDK send API. Firebase's current guidance describes a transition from registration tokens to Firebase Installation IDs (FIDs) and marks token APIs deprecated, so review the [migration guide](https://firebase.google.com/docs/cloud-messaging/migrate/tokens-to-fids) before changing registration or send code.

## Changing the contract

When adding or changing an event, update the backend producer, `RoomNotification` data, the Flutter `NotificationPayload` parser, navigation/foreground behavior in `lib/app/app.dart`, relevant tests, and this document together. Keep FCM data values as strings.

## Main implementation files

- `lib/main.dart` — Firebase setup, background entry point registration, and service startup.
- `lib/core/notifications/fcm_service.dart` — permission settings, auth association, token refresh, and Firestore token writes/deletes.
- `lib/core/notifications/notification_handler.dart` — foreground, initial-message, and tap streams.
- `lib/core/notifications/notification_payload.dart` — accepted data payload types and validation.
- `lib/app/app.dart` — foreground snackbar and tap navigation.
- `functions/src/notifications/notification.service.ts` — recipient lookup, FCM send, invalid token cleanup, and idempotency record.
- `functions/src/expenses/expense.service.ts` and `functions/src/rooms/room.service.ts` — notification producers.
- `firestore.rules` — client access rules for token documents.

## Firebase references

- [FCM architectural overview](https://firebase.google.com/docs/cloud-messaging/fcm-architecture)
- [Get started with FCM in Flutter](https://firebase.google.com/docs/cloud-messaging/flutter/get-started)
- [Receive messages in Flutter](https://firebase.google.com/docs/cloud-messaging/flutter/receive)
- [FCM registration management](https://firebase.google.com/docs/cloud-messaging/manage-tokens)
