# Cloud Functions module architecture

The backend is feature-first. Each business feature owns its callable adapters, input schemas, service logic, Firestore repository, and types. Shared notification sending lives in `src/notifications/`.

## Current layout

```text
functions/src/
├── index.ts                          # Deployed callable exports and global options
├── rooms.ts                          # Compatibility exports
├── expenses.ts                       # Compatibility exports
├── notifications.ts                  # Compatibility exports
├── rooms/
│   ├── room.functions.ts
│   ├── room.controller.ts
│   ├── room.schema.ts
│   ├── room.service.ts
│   ├── room.repository.ts
│   └── room.types.ts
├── expenses/
│   ├── expense.functions.ts
│   ├── expense.controller.ts
│   ├── expense.schema.ts
│   ├── expense.service.ts
│   ├── expense.repository.ts
│   ├── expense-summary.ts
│   └── expense.types.ts
└── notifications/
    ├── notification.service.ts
    └── notification.types.ts
```

Do not document or create a `modules/` or `common/` layer unless the implementation is deliberately moved there. The compatibility export files exist for existing imports; new deployed exports belong in `index.ts`.

## Dependency flow

```text
Firebase callable registration
    → controller
        → schema + authentication check
        → service
            → repository / summary helper / notification service
                → Firebase Admin SDK
```

| Layer | Owns | Avoid |
| --- | --- | --- |
| `*.functions.ts` | Registering callable handlers and forwarding requests | Business logic, Firestore queries, input validation |
| `*.controller.ts` | Requiring caller identity, parsing request data, invoking a service operation | Persistence and business rules |
| `*.schema.ts` | Runtime validation and normalization of untrusted input | Firestore or authorization queries |
| `*.service.ts` | Use cases, authorization, business rules, transaction coordination, side-effect decisions | Callable request objects and request parsing |
| `*.repository.ts` | Firestore paths, reads, writes, batches, and transaction helpers | Caller authorization policy |
| `*.types.ts` | Compile-time contracts and persisted/request shapes | Runtime validation |

Every shared-state callable must perform its own authentication and authorization checks. Admin SDK access bypasses Firestore Security Rules. Schema validation does not prove a caller is allowed to act on a room.

## Transaction and side-effect boundaries

The expense service coordinates the Firestore transaction that writes the expense, summary deltas, and activity event. A notification is sent only after that transaction succeeds. Notification failures are logged and do not convert a committed business mutation into a failed callable result.

Room operations similarly keep membership/room changes and their activity records together where implemented. Room deletion removes related subcollections in bounded batches. A multi-batch deletion is not atomic across the entire room tree.

## Factories and tests

Services are created by `createXService` factories and may receive repositories/helpers as dependencies. Keep pure calculations in small helpers, such as `expense-summary.ts`. Tests should inject fakes for service behavior and reserve emulator tests for Firestore semantics that require the real SDK.

TypeScript types do not validate callable input or stored Firestore data. Parse external requests through the schema and validate persisted expense data before using it in summary operations.

## Adding or changing a callable

1. Add or update the Zod parser in the feature schema.
2. Add the use case and authorization checks in the service.
3. Add persistence operations to the repository where appropriate.
4. Wire the controller and callable adapter; export it from `src/index.ts`.
5. Update `module_doc/callable-api.md`, tests, Firestore rules/indexes if the read/write paths changed, and any Flutter repository caller.

See [Callable API](../module_doc/callable-api.md), [Firebase operations](../module_doc/firebase-operations.md), and [notification contract](../module_doc/notifications.md) for runtime behavior.
