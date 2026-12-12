# 07 · Community, notices and notifications

[Plan](README.md) · [Shared design](DESIGN.md) · [Backend](04-backend.md)

## Announcements

- [ ] Add an admin editor with title, content, priority, audience, publication and expiry times. Preview the mobile card and full text before publishing.
- [ ] Support draft, scheduled, published and withdrawn states. Only current published notices reach eligible residents. Log author, editor and changes.
- [ ] Surface urgent notices on Home. Keep routine announcements in a dated list with read status. Removing a notice invalidates stale links gracefully.

## Forum

- [ ] Preserve General, Safety, Lost and found, and Suggestion topics from the Flutter model. Add cursor pagination for posts and comments. Keep draft text and media selection after recoverable errors.
- [ ] Save posts, comments and photo references in the shared database. Enforce author access on edits and removal. Use one like per user per post. Restore the previous state if optimistic feedback fails.
- [ ] Add a report action and admin review queue. Record moderation reason, reviewer and time. Hide removed text and attachments from ordinary users. Preserve restricted evidence according to retention policy.
- [ ] Prevent accidental exposure of private maintenance photos in public posts. Require deliberate attachment selection and validate access independently.

## Delivery matrix

| Event | Audience | Destination |
| --- | --- | --- |
| Submitted, assigned, started, cancelled or rejected | Ticket owner | Report detail |
| Offer, assignment, helper request, rework | Eligible or assigned workers | Worker queue or task |
| Unassigned, escalation or worker request | Admin | Filtered queue or request |
| Approval decision | Requesting worker | Ticket history |
| Repair complete and review reminder | Resident owner | Repair comparison |
| Announcement published | Eligible residents | Notice detail |
| Forum reply | Post author according to preference | Relevant discussion |

Create the inbox record and outbox event with the underlying change. Deliver mobile push only to opted-in resident devices. Use in-app updates for web roles. Keep sensitive details out of lock-screen previews. Verify permission and object access again when opening a link.

## Reliability and proof

- [ ] Replace local-only alerts with server events while retaining device permission controls. Deduplicate by event and recipient so local and remote messages do not repeat.
- [ ] Remove device associations on logout, rotate changed tokens and stop repeated delivery to invalid devices. Bound retries and record unresolved failures.
- [ ] Test permission denied, offline return, switch account, muted category, duplicate event, expired notice and deleted post. Confirm inbox items and unread badges reconcile.
- [ ] Verify two residents see the same surviving forum data after a restart and that only authorised moderators can see reports.
