# 05 · Ticket lifecycle and routing

[Plan](README.md) · [Service contract](04-backend.md) · [Verification](08-testing.md)

## Routing

1. Resolve the authenticated resident, active category and explicit zone. Generate the public ticket number on the server. Create a pending ticket and its first event together.
2. Find active, on-duty workers covering the zone and matching any category profession. Offer to all matches. An offer reserves no ownership.
3. If there is no match, send the report to admin Unassigned. For Others, publish to the public worker pool only if no admin is on duty. An explicit admin release also publishes a pending ticket.
4. Recompute open offers when duty, membership, zone or category changes. Keep manually released jobs distinct. Preserve accepted assignments until a deliberate transfer.
5. Use the [queue predicate](../admin/src/queue.ts) in every count and list. Unassigned means pending, no assignee, no public listing and no active offers. An absent due date alone never puts a ticket in this queue.

## State transitions

| Action | Who and when | Transaction result |
| --- | --- | --- |
| Claim | Eligible worker on a pending offer or public ticket | Lock and recheck eligibility. Set accepted, owner, acceptance time and due time. Close competing offers. |
| Assign | Admin selects an eligible worker on pending work | Accept, set owner and deadline and notify worker. Record reason on override. |
| Force accept | Admin handling an exception | Record override and explicit responsible party. Never create a job without an accountable owner. |
| Start | Assigned worker on accepted work | Set in_progress and start the ready task. |
| Help | Current worker identifies a prerequisite | Block current task, create linked helper task, notify helper and increment handoff count. Resume blocked work after prerequisite completion. |
| Complete | Responsible worker submits repair evidence | Complete current task. Activate next relay task if present. Only the final task marks the parent completed and awaiting_acceptance. |
| Confirm | Owner confirms latest repair or deadline job reaches 48 hours | Record acceptance once and allow rating. Leave ticket completed. |
| Rework | Resident owner supplies a reason before latest deadline | Close that review attempt, reopen work, keep previous evidence, notify responsible worker or escalate to admin if unavailable. |
| Cancel | Owner while pending or accepted, or approved staff cancellation | Require reason. Close offers and unfinished tasks. Mark cancelled and preserve history. |
| Reject | Admin after review | Record a resident-visible reason, mark rejected and stop outstanding offers. |
| Rate | Owner after confirmed completion | Accept one rating from 1 to 5 with optional comment. |

## Request decisions

| Worker request | Required information | Approval effect |
| --- | --- | --- |
| reject_review | Reason | Admin records rejection and closes work |
| co_worker | Eligible colleague and optional context | Add co-assignee and grant scoped access |
| more_time | Proposed later deadline and context | Replace due time and record previous value |
| reassign | Reason | Select replacement or explicitly return to routing and revoke former access |
| cancel | Reason | Close with cancellation reason |

Rejecting a request leaves the original ticket state intact. Resolve each request once. Invalidate stale pending requests when the ticket changes incompatibly. Require the reviewer to reload if the version changed.

## Rules to prove

- [ ] An atomic claim yields one owner, one event and one success. The losing client receives a conflict and refreshes.
- [ ] Work deadlines use category hours from acceptance unless explicitly overridden. The 48-hour resident review timer starts at final repair completion. These clocks are independent.
- [ ] A fourth handoff marks the job for admin attention with a reason. Support dependencies cannot form cycles.
- [ ] A previous repair deadline cannot confirm a new attempt. A repeated scheduled job cannot send duplicate notifications.
- [ ] Completed metrics count each currently completed ticket once. Measure elapsed time from first acceptance to latest completion. Exclude missing or invalid durations from averages and label the sample size.
- [ ] Validate exceptional admin actions and rework ownership with the product owner before locking the API contract.
