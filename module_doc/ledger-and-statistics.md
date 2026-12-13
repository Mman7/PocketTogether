# Ledger and statistics behavior

This guide describes how PocketTogether interprets expense records. Values are stored as integer cents; currency formatting happens in the Flutter presentation layer.

## Expense versus transfer

An expense is a record with an amount, category, payer, date, and member split. A transfer is represented as an expense whose category is exactly `Transfer`; its optional `transferMethod` and `transferToUserId` fields describe how and to whom the transfer was made.

Transfers settle balances. They are excluded from spending summaries and charts, but they still pass through the expense mutation pipeline and affect the room and payer summary counters. The current backend summary calculation does not special-case the `Transfer` category. Keep that distinction in mind when comparing the pre-aggregated statistics documents with the client-side spending chart.

## What the totals mean

| View | Meaning | Source |
| --- | --- | --- |
| Room all-time total | Sum of amounts on every expense record, including transfers | `rooms/{roomId}/stats/summary.totalExpenseInCents` |
| Room monthly total | Same sum for the UTC month of `expenseDate` | `rooms/{roomId}/monthlyStats/{yyyy-MM}.totalExpenseInCents` |
| Member all-time/monthly total | Amount paid by that member, including transfers; this is not their share consumed | `rooms/{roomId}/members/{userId}/stats/summary.totalPaidInCents` and `monthlyStats/{yyyy-MM}` |
| Home personal total | Sum of pre-aggregated amount-paid totals across the user's rooms, grouped by currency | `RoomLedgerState.totalSpendByCurrency()` |
| Room spending chart | Non-transfer expense amounts filtered by the selected date period | `SpendingSummary.forPeriod()` |
| Chart “by member” | Amounts paid by each payer for non-transfer expenses; this is not each member's split share | `SpendingSummary.byMember` |
| Chart “by category” | Non-transfer amounts grouped by category | `SpendingSummary.byCategory` |

Every valid expense split is a non-empty map of positive integer cents whose values sum exactly to `amountInCents`. The split map records each member's share, but current pre-aggregated statistics do not total those shares per member. A member's summary total is based on `paidByUserId`.

## Date boundaries

Backend monthly summary IDs use UTC `yyyy-MM`, derived from the expense's `expenseDate`. The client statistics repository also converts the selected month to UTC before building that ID. The spending chart instead compares calendar dates in the device's local date context and uses the selected month for its month period. Around timezone boundaries, a record can therefore fall into a different backend summary month than its local calendar display suggests.

Chart periods are:

- **Day:** today.
- **Week:** today and the previous six calendar days.
- **Month:** first through last day of the selected month, except the current month ends today.
- **6 Months:** first day of the month five months before the current month through today.

The daily average is integer division in cents, so any remainder is discarded before display.

## Mutation consistency

Create, update, and delete run as Firestore transactions. A create adds one expense contribution; an update reverses the old contribution and applies the new one; a delete reverses the stored contribution. The source expense, four summary destinations, and activity log are written together. FCM delivery happens after the transaction and does not roll back a successful mutation.

`rebuildExpenseSummaries` recalculates summary documents from source expenses. See [Firebase operations](firebase-operations.md) before using it.

## Relevant implementation

- `functions/src/expenses/expense-summary.ts` defines summary contribution targets.
- `functions/src/expenses/expense.service.ts` applies those targets during mutations.
- `lib/features/statistics/domain/spending_summary.dart` calculates the client-side chart values.
- `lib/features/rooms/presentation/cubit/room_ledger_state.dart` calculates the home personal total.
