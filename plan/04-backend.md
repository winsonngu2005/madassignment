# 04 · PHP service and API contract

[Plan](README.md) · [Database](03-database.md) · [Workflow](05-ticket-workflow.md)

## Service boundaries

Propose a repository-level backend directory with public/index.php as the HTTP entry, src for domain services and persistence, migrations, bin for jobs, tests and an environment example. Keep configuration, uploads, backups and logs outside the public document root. Separate routing, validation, authorisation, transaction handling and response formatting.

Start with [current web calls](../admin/src/api/realApi.ts) and [existing contract](../admin/admin-api-spec.md). Publish a versioned OpenAPI document with request examples, response schemas, errors, pagination and a compatibility map before changing clients. The proposed common prefix is /api/v1.

| Endpoint group | Operations |
| --- | --- |
| /auth and /admin/login | Register resident, activate, log in, current user, refresh where applicable, logout, password recovery and reset. Keep the current admin login route during migration. |
| /me and /catalogue | Read and edit profile, verify email changes, update password and preferences. Read active zones, professions and categories. |
| /tickets and /tickets/{id} | Create, list own, read detail, cancel, confirm, request rework and rate. Owner comes from the session. |
| /admin/staff and /admin/residents | List, create or invite, update, deactivate or reactivate. Preserve the duty endpoint and document removal policy. |
| /admin/tickets | Filter, detail, assign, edit, accept, force-accept, start, support, complete, release, reject and audited removal. Preserve request routes and decision paths. |
| /admin/requests, /admin/counts and /admin/stats | Pending decisions, navigation totals, period-aware metrics, category and handling summaries. |
| /media, /forum, /announcements and /notifications | Private downloads, community actions, inbox and device registration. Admin-only publishing and moderation. |

## Contract decisions

- Preserve the success, message and data envelope. Include stable error codes, field errors and correlation IDs. Introduce pagination explicitly with data.items and data.next_cursor. Update both list parsers and tests together. Specify stable ordering with ID as a tie breaker.
- Use 401 for expired sign-in, 403 for forbidden operations, 404 for unavailable private objects, 409 for conflicting changes, 422 for input errors and 429 for throttling. Return a distinct service error for unavailable dependencies.
- Include a version on ticket detail and mutations. Use an Idempotency-Key on creates and non-repeatable actions. Repeating the same payload returns the original result. Reuse with changed content returns a conflict.
- Use multipart POST for report and completion uploads. Coordinate the change from PATCH in the current client. Accept ordered images, JSON relay tasks and note. Validate actual image type, dimensions and size. Strip unnecessary location metadata. Clean staged files on failure.
- Store timestamps in UTC, return explicit offsets, group dashboard dates in Asia/Kuala_Lumpur and keep date-only trend keys unchanged across time zones.

## Implementation checklist

- [ ] Configure connection pooling or bounded database connections, parameterised queries, request IDs and health checks. Exclude secrets and uploaded data from logs.
- [ ] Implement password hashing, expiring one-time invitations and reset links, login throttling and revocation. Use secure HttpOnly browser cookies with CSRF protection and protected mobile tokens with rotation. Restrict allowed origins.
- [ ] Apply role and record permissions before returning ticket details, media or search results. Limit unclaimed offer data. Exclude internal staff notes from resident timelines.
- [ ] Execute the [ticket rules](05-ticket-workflow.md) in domain services. Publish notifications from a transactional outbox. Repeat jobs safely and expose failures to operators.
- [ ] Add a CLI for initial admin setup, migrations, deadline processing, notification retries and file cleanup. Verify the service on a fresh environment using only documented steps.
- [ ] Run contract tests for every endpoint family, including denial, malformed inputs, retries, racing claims, upload failure and unavailable database.
