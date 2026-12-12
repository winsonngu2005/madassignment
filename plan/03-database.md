# 03 · Database and migration plan

[Plan](README.md) · [Workflow](05-ticket-workflow.md) · [Backend](04-backend.md)

Use [the original fresh-install SQL](../backend_workflow_migration.sql) as input. Inventory any existing server schema before applying changes. Maintain numbered MariaDB migrations under the proposed backend directory and record applied versions and checksums. Use InnoDB, utf8mb4, UTC instants and matching foreign-key types.

## Migration sequence

| Batch | Changes | Verification |
| --- | --- | --- |
| 001 Identity | users with unique normalised email, role, duty, activated and deactivated timestamps. sessions and account_tokens store hashed credentials, expiry and revocation. | Duplicate email rejected. Disable account and revoke sessions in one transaction. |
| 002 Routing | zones, categories with service hours, job_tags and category_job_tags, staff_zones and staff_job_tags. Use unique code and membership keys. | Seed twice, confirm 2 zones, 8 categories and 12 professions without duplicates. |
| 003 Tickets | tickets with public number, resident, zone, category, priority, location, status, current owner, dates, reasons, public flag and version. Add ticket_offers, ticket_assignments and ticket_events. | Reject orphan references. Claim contention yields one current owner. Preserve co-worker and prior ownership history. |
| 004 Operations | ticket_requests, work_tasks with prerequisites and sequence, repair_attempts, ticket_acceptance_events and ratings. | Enforce one decision per request, unique attempt sequence and one rating per ticket. Check prerequisite cycles in service code. |
| 005 Files and community | media with storage key, owner, type, size and lifecycle. ticket_photos and forum_photos preserve ordering. announcements, forum_posts, forum_likes, forum_comments and moderation_reports. | Authorised download only, no duplicate like, expired notices disappear. |
| 006 Delivery | notification_preferences, device_tokens, notifications, outbox, idempotency_keys and audit_log. | One delivery per event, recipient and channel. Scope retry keys to actor and operation. |
| 007 Reporting | Replace the old unassigned view, add queue and trend indexes and verify data mappings. | Match dashboard counts and filters with synthetic edge cases. |

## Data rules

- Store the current ticket version and owner for fast queue reads. Every transition updates history, ownership and notification outbox in the same transaction. Keep operational audit entries separate from resident-visible history.
- Reference an attempt ID on repair evidence and acceptance events. Store the deadline per attempt. Index pending acceptance by state and deadline. Never let an old scheduled action accept a later repair.
- Index tickets by resident and creation time, assignee and status, status and deadline, and reporting date. Index offers by worker and active state, requests by state and created time, inbox by user and read state. Check query plans against a representative volume.
- Preserve historical links when accounts are deactivated. Limit cascades to dependent transient records. Define archival, anonymisation and file removal rules before using real data.
- Reconcile capitalised legacy priorities, additional profession codes and old nullable owner or resident fields explicitly. Quarantine unresolvable rows for review. Never assign orphan records to a default resident.

## Upgrade rehearsal

- [ ] Back up database and private media together. Restore into an isolated target and compare record counts, ticket references and sample file hashes.
- [ ] Run migrations against an empty database and a copy of the draft schema. Re-run the migration runner and verify no pending changes or duplicate seeds.
- [ ] Use additive columns, backfill in batches, verify data and switch readers before removing legacy fields in a later release. Keep rollback compatible with the previous client.
- [ ] Seed synthetic residents, workers with overlapping skills, an off-duty worker, an admin and mixed ticket histories only in test. Exclude local passwords and demo data from production.
- [ ] Record migration duration, row counts, exceptions, schema version, backup location and restore result. Do not include credentials or personal records in evidence.
