# MyHanns release plan

Planning baseline, 12 December 2026. All checkboxes are pending verification against the shared service. Existing local screens count as reusable work.

## First working milestone

A resident on an Android phone submits a Zone A lighting report with a photo. An eligible worker sees it in a different browser and claims it. An admin sees the same ticket number, owner and timeline. After restarting the app and API, all three users still see the same record. A second resident cannot access the report or its photo. Prove this before building the remaining workflows.

## Architecture and assumptions

Keep Flutter with BLoC and the React dashboard. Add a PHP REST service in a sibling backend directory at the repository root. Use MariaDB with InnoDB, versioned migrations, private file storage and a scheduled CLI worker. Use XAMPP for local development. Use a supported PHP and database release on a managed HTTPS host for deployment. One community with zones A and B is the initial scope.

| Mode | Source of data | Boundary |
| --- | --- | --- |
| Normal | Both clients use the same API and database | No local demo overlays or fallback on failure |
| Admin sandbox | Existing local sandbox store | No live business requests, isolated reset, clearly marked presentation UI |
| Integration testing | Separate database and media directory with synthetic accounts | Repeatable tests for all roles. No production credentials or resident data |

Treat existing SQLite tickets, local passwords and browser fixtures as demo data by default. Preserve them separately. If any records are real, inventory them before cutover, confirm ownership, import validated records with an ID mapping and reconcile totals. Require account activation instead of importing plaintext passwords.

## Delivery order

### 1. Establish the contract and database

- [ ] Reconcile admin-api-spec.md, src/models.ts, src/api/realApi.ts, src/api/mock/mockApi.ts, src/queue.ts and Flutter models. Record OpenAPI schemas, examples and role rules for every operation. Keep the existing success, message and data envelope. Specify validation errors, authentication failures, access denial, stale updates and retry behaviour.
- [ ] Keep existing /admin routes under the versioned API base. Add resident authentication, profile, shared catalogues, own tickets, cancellation, acceptance, rework, ratings, forum, notices and notification routes. Add admin resident management, announcements, moderation and badge totals. Generate contract tests for both clients.
- [ ] Use lowercase status and priority codes. Map staff to Worker in the UI. Return numeric IDs, booleans and ISO 8601 timestamps with offsets. Update both date parsers together. Store UTC and aggregate report days in Asia/Kuala_Lumpur.
- [ ] Convert the root SQL draft into incremental migrations. Provide fresh-install and upgrade paths. Test both on disposable MariaDB databases. Seed eight categories, twelve professions, two zones and routing rules. Bootstrap the first admin through a one-time CLI command. Keep demo users out of production.
- [ ] Provide environment templates, a health endpoint, migration status, test fixtures and local setup instructions for browser, emulator and physical device.

### 2. Connect identity and the first real ticket

- [ ] Implement registration, account activation, login, logout, session expiry and revocation, password reset, profile editing and password changes. Hash passwords on the server. Use protected browser sessions with CSRF checks and mobile tokens in platform secure storage. Replace browser token and Flutter mock credential handling together.
- [ ] Derive identity and role from the session. Scope every ticket, action, attachment and timeline query. Residents see their own records. Workers see assigned, co-assigned, offered or public jobs. Limit pool details before claim. Admins manage community operations. Deactivation revokes sessions immediately.
- [ ] Replace Flutter local repository calls for sign-in, report submission, list and detail. Populate categories and zones from the API. Keep location text, optional coordinates, priority and up to three site photos. Persist upload references rather than device paths. Use a stable client request ID for safe retries.
- [ ] Connect live dashboard lists, detail and claim. Remove legacy demo merging in normal mode. Keep failed requests visible, including failed badge refreshes. Run the first milestone and a simultaneous claim test.

### 3. Complete ticket operations

- [ ] Route by zone, profession and on-duty status. Offer to all eligible workers. Leave unmatched reports for admin. Publish Others to the worker pool only when no admin is on duty. Re-evaluate pending offers when eligibility changes. Never silently transfer active work.
- [ ] Use one unassigned rule for SQL, filters and badges. Count pending tickets with no assignee, no active offer and no public listing. Derive due dates from category service hours on acceptance unless explicitly overridden.
- [ ] Implement admin assignment, edit, force acceptance, release, rejection and audited removal. Support worker start, help, ordered relay tasks and completion. Require 1–3 repair photos on completion. Use multipart POST for uploads and update the current PATCH client and contract together.
- [ ] Support rejection review, co-worker, more time, reassignment and cancellation requests. Keep direct support tasks separate from admin-approved co-assignment. Block dependent work until prerequisites finish. Flag more than three handoffs for admin review.
- [ ] Allow the owner to cancel pending or accepted tickets with a reason. Complete the parent only after all required tasks finish. Record each repair attempt separately. Show the resident repair evidence, confirmation and rework actions. Rework reopens the ticket and keeps prior history. Auto-confirm after 48 hours if still awaiting acceptance. Allow one 1–5 star rating after confirmation.
- [ ] Lock or conditionally update the ticket for competing claims, approvals, cancellation, completion and acceptance. Persist the change, history and notification event in one transaction. Return a conflict on stale actions and refresh both clients.

### 4. Complete administration and community features

- [ ] Connect staff, duty, zone and profession management. Requeue affected open work on staff removal and preserve historical attribution. Enable live resident search, invitation, editing, deactivation and reactivation. Use an expiring activation link for admin-created residents.
- [ ] Deliver role-specific counts, request queues, worker filters, ratings, handling times and 7/14/30/90-day trends. Return aggregate counts and paginated lists. Remove repeated full-list badge queries and per-ticket rating lookups. Verify totals against the same filtered records.
- [ ] Persist announcements, forum posts, photos, comments and likes. Enforce author permissions, unique likes, reporting and admin moderation. Add admin publishing controls. Verify changes across two resident accounts and after restart.
- [ ] Provide a durable in-app inbox, per-user preferences, read state and mobile push for updates and announcements. Retry failed delivery without duplicates. Keep private details out of lock-screen previews. Refresh on resume and provide manual refresh when push is unavailable.
- [ ] Handle expired sessions, offline states, retries, loading and empty results consistently. Clear user-specific caches on logout. Verify Android release networking, iOS photo and camera permissions, keyboard navigation and small-screen layouts.

### 5. Release and operate

- [ ] Pin the tested Flutter SDK and dependencies. Replace the counter test. Run Flutter analysis, repository and widget tests, PHP tests against MariaDB, frontend type checks and browser tests in CI. Run the acceptance matrix below on staging.
- [ ] Deploy a staging API and dashboard with HTTPS. Keep secrets and uploads outside the web root. Restrict origins, validate file content and size, enforce access on download, remove abandoned uploads and rate-limit sensitive actions. Log request IDs and operational errors without credentials or private ticket content.
- [ ] Schedule acceptance, overdue alerts and notification retries. Monitor failures, queue age, storage and backup freshness. Define data retention and recovery targets with the operator. Restore a database and media backup into a clean environment and verify ticket evidence.
- [ ] Produce a signed Android release and verify installation on a physical device. Build and test iOS on macOS with signing access. Verify push delivery on each target. Record any untested platform separately.
- [ ] Supply deployment, rollback, account recovery and sandbox demo instructions. Rehearse rollback on staging. Confirm production domain, hosting, mail, push credentials, signing and operator approval before public rollout.

## Database design

| Area | Main tables | Invariants |
| --- | --- | --- |
| Identity | users, sessions, account_tokens | Unique normalized email, role, active state, hashed credentials and expiring tokens |
| Routing | zones, job_tags, categories, category_job_tags, staff_zones, staff_job_tags | Unique codes and memberships, service hours per category |
| Tickets | tickets, ticket_offers, ticket_assignments, ticket_events | Unique ticket number, resident, current owner, zone, due dates, version, immutable event history |
| Work | work_tasks, ticket_requests, repair_attempts, ticket_acceptance_events, ratings | Ordered dependencies, one decision per request, acceptance deadline per attempt, one rating per ticket |
| Files | media, ticket_photos, forum_photos | Private storage key, validated type and size, linked owner and parent record |
| Community | announcements, forum_posts, forum_comments, forum_likes, moderation_reports | Unique user/post like, author and moderation history |
| Operations | notifications, notification_preferences, device_tokens, outbox, idempotency_keys, audit_log | Unique event deliveries and scoped retry keys, auditable privileged changes |

Index resident history, worker assignments and offers, status and due dates, pending requests, acceptance deadlines and unpublished events. Verify query plans on representative data. Keep the current owner and assignment history consistent within one transaction.

## Release acceptance matrix

| Test | Required outcome |
| --- | --- |
| Two residents on one phone | Switching users clears previous data. Direct requests for another resident's ticket, media, cancellation or rating fail |
| Two workers claim one offer | One succeeds, one receives a conflict, one assignment and one claim event exist |
| No match and duty changes | Admin queue, public pool, worker offers and badge totals agree after each change |
| Worker request and support | Each approval applies once. Blocked and relay tasks resume in order. Parent cannot close early |
| Completion and rework | Resident sees evidence, requests rework, then confirms a second repair. First deadline cannot close the second attempt |
| Deadline race | With a controlled clock, auto-confirm runs once after 48 hours. Concurrent resident action yields one valid outcome |
| Interrupted upload | Retrying creates one ticket, no duplicate events and no accessible orphan media |
| Sandbox presentation | Enter, simulate, edit, reset and exit. No live business writes or demo rows in live lists, reports or badges |
| Account and community | Deactivated sessions fail. Author permissions, notices, likes, comments and preferences persist across restarts |
| Recovery and release | Clean install, upgrade, backup restore and rollback pass. Signed clients connect over HTTPS and complete the full workflow |

Release evidence should identify the tested commit, migration version, environment, devices, results and outstanding defects. Keep each milestone independently reviewable. A local demo alone does not qualify as a production release.
