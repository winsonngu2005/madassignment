# MyHanns implementation plan

12 December 2026 · [Local implementation and test results](REVIEW.md) · Release gates remain open

Start with the [shared design system](DESIGN.md). The [original release plan](../admin/RELEASE-PLAN.md) records the overall scope. These documents break it into work that can be built and verified separately. Paths in the plans start at the repository root unless linked directly.

## Work packages

| Package | Deliverable | Depends on |
| --- | --- | --- |
| [Shared design](DESIGN.md) | Visual rules, page layouts, interactions and acceptance checks for Flutter and React | Current MyHanns branding |
| [01 Resident experience](01-resident-app.md) | Screen designs, navigation, drafts and resident actions | Design for mockups, 04 for live data |
| [02 Admin and worker](02-dashboards.md) | Live queues, management, reporting and isolated presentation mode | Design, 04 and 05 |
| [03 Database](03-database.md) | Reviewed schema, migrations, fixtures and recovery | Domain rules in 05 |
| [04 Backend](04-backend.md) | HTTP contract, permissions, media and scheduled jobs | Draft alongside 03, implement against its migrations |
| [05 Ticket workflow](05-ticket-workflow.md) | Routing, status changes, requests and repair acceptance | Existing product rules |
| [06 Integration](06-integration.md) | Working connections across devices and environments | 03–05 and client adapters |
| [07 Community](07-community.md) | Notices, forum, moderation and notifications | Identity, media and event delivery from 04 |
| [08 Verification](08-testing.md) | Repeatable test cases and evidence | Run throughout delivery |
| [09 Release](09-release.md) | Deployment, operations and rollback | Passing 08 for the target platform |

## Milestones

Use these checkboxes for progress. Record the commit and evidence beside each completed milestone. Existing mock behaviour provides a reference for implementation.

- [ ] **M0 · Design and rules.** Compare three visual concepts for Home, Report and Details. Select one, confirm the design tokens and agree on the workflow table, terminology and sample API payloads.
- [ ] **M1 · Foundations.** Install a disposable database, run migrations, sign in as each role, retrieve the same catalogue from both clients and render shared controls with sample data.
- [ ] **M2 · One real report.** Submit a photo from a phone, claim the same ticket from a worker browser and inspect its history as admin. Restart both clients. Prove a second resident cannot view the photo.
- [ ] **M3 · Complete repairs.** Exercise manual assignment, requests, help, completion, rework, confirmation and rating. Match dashboard totals to the stored history.
- [ ] **M4 · Complete the product.** Finish management, notices, forum, push, preferences and polished empty, offline and error screens. Rehearse sandbox without touching shared records.
- [ ] **M5 · Release.** Verify signed builds, migration, backup restoration, rollback and the launch checklist. Record Android and iOS results separately.

## Decisions to track

| Proposed starting point | Resolve before |
| --- | --- |
| Blue and navy for normal use, purple for sandbox. Keep the Community Heart logo. Typeface and mobile direction remain proposed | M0 visual sign-off |
| One community, zones A and B, eight categories, twelve professions | M1 catalogue seed |
| PHP with MariaDB locally, one versioned API for both clients. Confirm any separately maintained teammate API before duplicating it | M1 implementation |
| Registration policy, proof of residency, handling of existing real records, support contact and retention periods | First real accounts |
| Android first, iOS verified separately. Hosting, email, push and signing credentials supplied through deployment settings | M5 |

Changes to workflow rules belong in 05 first. Changes to visual decisions belong in DESIGN.md first. If a client needs an exception, record the reason, affected screens and a verification case.
