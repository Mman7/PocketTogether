# Flutter project structure

The Flutter client is organized by feature. Each feature keeps its models, data contracts/adapters, and presentation code together. The paths below reflect the current repository.

```text
lib/
├── main.dart                         # Firebase bootstrap and emulator wiring
├── firebase_options.dart             # Generated Firebase client configuration
├── app/
│   ├── app.dart                       # Dependency composition, router, app shell
│   └── theme/
├── core/
│   └── notifications/                # FCM token lifecycle and message handling
├── features/
│   ├── auth/
│   ├── expenses/
│   ├── profile/
│   ├── rooms/
│   └── statistics/
└── shared/
    └── presentation/                 # Reusable presentation widgets/formatters

test/
├── features/                         # Feature tests
├── core/                              # Core behavior tests
└── support/                           # Fake repositories and test app setup

functions/
├── src/
│   ├── expenses/                     # Expense callable, validation, service, persistence
│   ├── rooms/                        # Room callable, validation, service, persistence
│   ├── notifications/                # Shared FCM sending
│   ├── expenses.ts                   # Compatibility exports
│   ├── rooms.ts                      # Compatibility exports
│   ├── notifications.ts              # Compatibility exports
│   └── index.ts                      # Deployed function exports
└── test/
```

## Flutter feature contents

Most features use some subset of these folders:

```text
feature/
├── data/                             # Repository contract and Firebase adapter
├── models/                           # Feature data models
└── presentation/
    ├── cubit/                        # State and asynchronous feature actions
    ├── pages/                        # Screen-level UI
    └── widgets/                      # Feature-specific UI components
```

Not every feature has all these folders. For example, statistics has a domain calculation and data repository, while profile has a smaller presentation/data surface.

## Backend feature contents

Room and expense Functions currently use these files in their respective directories:

```text
<feature>/
├── <feature>.functions.ts            # Firebase callable registration
├── <feature>.controller.ts            # Auth, parse, and call service
├── <feature>.schema.ts                # Runtime request validation
├── <feature>.service.ts               # Use cases and business rules
├── <feature>.repository.ts            # Firestore persistence helpers
└── <feature>.types.ts                 # TypeScript contracts
```

`functions/module-architecture.md` describes the backend dependency boundaries. The other guides in this directory cover ledger semantics, Firebase operations, notifications, and callable APIs. The app architecture and data flows are summarized in the repository README.
