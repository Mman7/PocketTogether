# Firebase development and operations

This guide covers the Firebase setup present in this repository. Confirm the Firebase project and deployment target before running deployment commands.

## Local prerequisites

- Flutter and Dart versions allowed by `pubspec.yaml` (`^3.13.5`).
- Node.js 22 and npm for `functions/`.
- Firebase CLI.
- An Android emulator or device for the checked-in Flutter platform configuration.

Install dependencies from the repository root:

```powershell
flutter pub get
Push-Location functions
npm install
Pop-Location
```

## Firebase project configuration

The checked-in Flutter configuration targets project `ffta-85df5` and an Android app. The generated client configuration is in `lib/firebase_options.dart` and `android/app/google-services.json`. For another project, configure FlutterFire for the intended platform and replace those generated files. Do not commit service-account keys or other administrative credentials.

The app expects Firebase Authentication, Cloud Firestore, callable Cloud Functions in `us-central1`, and Firebase Cloud Messaging. Email/password and Google providers must be enabled for the corresponding sign-in flows.

## Run with emulators

`firebase.json` configures Auth on port `9099`, Firestore on `8080`, Functions on `5001`, and the Emulator UI on `4000`.

In one terminal, from the repository root:

```powershell
firebase emulators:start
```

Run the Android app in another terminal:

```powershell
flutter run --dart-define=USE_FIREBASE_EMULATORS=true
```

The Flutter bootstrap points Android to `10.0.2.2`, the Android emulator's host-machine address. For a physical device or another platform, emulator host wiring may need to be adjusted. The configured emulators do not deliver FCM messages. There is no checked-in seed-data script.

Alternatively, from `functions/`:

```powershell
npm run serve
```

That script builds the TypeScript and starts Auth, Firestore, and Functions emulators.

## Deploy rules, indexes, and Functions

From the repository root, after confirming the active Firebase project and reviewing the diff:

```powershell
firebase deploy --only functions,firestore:rules,firestore:indexes
```

This command deploys to the Firebase CLI's active project. Confirm it first with `firebase use` and explicitly select the intended project when needed. The checked-in `.firebaserc` default is `ffta-85df5`; do not assume it is a production project.

The source of truth for access is `firestore.rules`; composite activity query indexes are in `firestore.indexes.json`. Shared room and expense writes are performed by callable Functions using the Admin SDK, so backend authorization checks must be maintained alongside rules. Admin SDK access bypasses Firestore rules.

## Rebuild expense summaries

The callable `rebuildExpenseSummaries` requires an authenticated Firebase user whose Auth custom claims include `admin: true`. It accepts `{ "roomId": "..." }` and returns `{ "roomId": "...", "expenseCount": n }`.

Use this only as a deliberate maintenance operation:

1. Confirm the target Firebase project, room ID, and a recent Firestore backup/export.
2. Schedule a quiet period for that room and avoid concurrent expense mutations. The rebuild reads source expenses and then replaces summary documents in bounded batches; it is not one atomic transaction with ongoing expense writes.
3. Have an authorized operator grant the `admin: true` custom claim using a trusted Firebase Admin environment. Never put a service-account key in the repository or app.
4. Refresh the operator's ID token (sign out and back in if necessary) so the callable sees the new claim.
5. Call `rebuildExpenseSummaries` with the room ID. Check the callable result and inspect room-level and payer-level summary documents against source expenses.
6. Remove the temporary admin claim promptly, preserving any other claims the user needs, and refresh the token again.

The callable deletes existing room and member summary documents before writing recalculated values. If the operation fails partway through, inspect the room's summary documents and rerun during a quiet period. Keep the source expense documents intact; they are the rebuild input.

## Operational checks and limits

- Monitor Cloud Function errors and Firestore usage in the Firebase console.
- Review provider settings, IAM, App Check, backup/restore, and deployment access for the actual production project; those controls are not configured by this repository.
- FCM is a best-effort side effect. A failed push does not undo an expense or membership change.
- The repository has no CI deployment workflow or automated emulator data seeding.

## Useful commands

```powershell
flutter analyze
flutter test
Push-Location functions
npm run build
npm test
Pop-Location
```
