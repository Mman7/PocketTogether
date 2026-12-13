# Flutter feature architecture

PocketTogether groups mobile code by capability: `auth`, `expenses`, `profile`, `rooms`, and `statistics`. Within a feature, data access is hidden behind repository contracts, while Cubits coordinate asynchronous UI state.

## Typical request flow

```text
Page / widget
    ↓ user action
Cubit (where the flow uses one)
    ↓ repository operation
Repository contract
    ↓
Firebase repository adapter
    ├── Firestore reads and streams
    └── Callable Functions for trusted shared mutations
```

Results flow back through the repository and Cubit to the UI. Some room screen operations call repositories directly from page-level state; follow the existing feature pattern when changing that area rather than assuming every screen has a Cubit.

## Responsibilities

| Area | Responsibility |
| --- | --- |
| `presentation/pages/` | Compose screens and handle local form/navigation concerns. |
| `presentation/widgets/` | Render reusable feature-specific UI. |
| `presentation/cubit/` | Coordinate asynchronous work and expose UI state. |
| `models/` | Represent feature data and perform model-level validation where appropriate. |
| `data/*_repository.dart` | Define operations consumed by presentation code. |
| `data/firebase_*_repository.dart` | Perform Firebase reads and callable requests, and translate Firebase failures. |
| `domain/` | Hold reusable calculations with no UI or Firebase dependencies, such as spending aggregation. |

Keep Firebase-specific reads and writes in the data adapter. Shared room and expense mutations go through callable Functions so the backend can validate membership and update related documents consistently. Firestore rules still protect client reads and deny direct writes to server-managed room data.

## Example: creating an expense

1. The add-expense screen validates form fields and constructs integer-cent values and member splits.
2. The expense Cubit invokes the expense repository.
3. The Firebase repository validates the local model and calls `createExpense` with a stable expense ID.
4. The Functions controller checks authentication and parses the request.
5. The service verifies membership and participants, then writes the expense, summary deltas, and activity event in one Firestore transaction.
6. The service attempts FCM delivery after the transaction. Notification failure does not undo the saved expense.
7. Firestore streams/read operations update the client view.

## Testing and dependency injection

`PocketTogetherApp` accepts repository dependencies, and tests use fakes from `test/support/test_app.dart`. Keep new repository contracts small enough to fake, and test calculations as pure functions when possible. The Cloud Functions services accept persistence dependencies to support isolated tests.

## Related guides

- Repository layout: [file_structure.md](file_structure.md)
- Backend module boundaries: [Functions module architecture](../functions/module-architecture.md)
- Shared amount and chart semantics: [ledger and statistics](ledger-and-statistics.md)
- Callable inputs and effects: [callable API](callable-api.md)
