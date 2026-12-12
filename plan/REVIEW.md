# MyHanns end-to-end review

12 December 2026 · Local development build · Synthetic data

## Decision

The connected Android debug client and web dashboards support a local demonstration of the report and repair workflow. Production rollout remains open. The [setup guide](../README.md) explains local startup, recovery and the test commands. The [test plan](08-testing.md) lists the full acceptance criteria.

## Evidence

| Area | Observed result |
| --- | --- |
| Cross-client workflow | Android 14 Pixel 7 emulator submitted Lighting, Zone A, ticket CS-20261212-71A4F66E. The worker opened that exact number in Chrome, claimed it, started it and uploaded completion evidence. The resident refreshed, confirmed and rated it 5/5. MariaDB showed completed, accepted and 5 stars. |
| Session and access | Android restored the session after force-stop. A different resident and an unassigned worker could not download private evidence. The assigned worker could. Deactivation invalidated the old session even after reactivation. Browser worker deactivation and reactivation also passed. |
| Retry and contention | Replaying the same report ID returned the same ticket. Two PHP processes competed for one ticket. Responses were 200 and 409, with exactly one acceptance event. A stale version was refused. |
| Routing and review | Tested on/off duty, Others, manual assignment, public release, deadline extension, rejected cancellation, approved cancellation, co-worker, reassignment, blocked helper work, relay, rework, confirmation and duplicate rating rejection. |
| Deadline job | An expired fixture first exposed a missing workflow import. After correction, two job runs produced one automatic confirmation event. |
| Community | Two residents posted, replied and reported content. Admin moderation hid the thread and its replies. An announcement populated the inbox. |
| Sandbox | Chrome navigated the live dashboard, residents, staff, community, requests and pool. Adding a resident inside sandbox produced zero live API requests. Exiting returned to the normal workspace. |
| Recovery | Restored a MariaDB dump into a second database. Both had 19 ticket rows and all 40 images matched byte for byte at that checkpoint. |
| Automatic updates | Worker ticket detail and admin totals updated in Chrome without a manual reload. The Flutter widget test covers changed and unchanged revisions and timer disposal. The USB device caught up on resume. Continuous foreground updates on that device still need verification. |
| Assistance | API regression tests confirmed that starting work preserves a pending co-worker request and editing the same assignment retains the approved co-worker. Specialist selection rejects self-assignment and out-of-zone workers. |
| Builds | PHP syntax checks, React type check and production build, Android debug build from the root and four Flutter tests passed. The 360 pixel widget test covers navigation and form validation. Flutter analysis reported 19 informational Material import deprecations. Vite warned about a large JavaScript chunk. Gradle reported upcoming minimum version changes. |

## Implementation choices

Normal use defaults to the live service. The mobile app uses the blue and navy direction with platform typography and the existing heart mark. The previous mock Flutter screens remain in the repository for reference. The active entry point uses lib/live and secure storage. Existing local mock accounts and tickets are not imported. The database stores task, offer, request and rating state inside the versioned ticket row, with separate event and photo tables. This keeps each transition under one row lock. The original SQL draft remains separate.

## Open before release

- Account provisioning uses a local password or an operator-assisted reset. Verified email, invitations, account recovery by mail, token rotation and residency checks remain open.
- Updates are in-app. Push delivery, device registration, notification retries, notice scheduling and audience rules, forum photos, post editing and full moderation history remain open.
- The API returns whole lists and derives statistics from ticket records. Add pagination, bounded queries, load tests, a formal OpenAPI contract, versioned upgrades from older data and a repeatable rollback rehearsal before scaling.
- Test physical camera and gallery permissions, interrupted uploads, larger text, accessibility, tablets, older app upgrades, fourth handoff escalation and simultaneous auto-confirm versus rework. The emulator report used text and a worker photo. The Flutter HTTP test exercised resident photo upload separately.
- The 48-hour job requires a scheduler. Configure HTTPS hosting, dedicated database credentials, retention, monitoring, push and email providers, Android release signing and an iOS build on macOS. No production infrastructure or external services were changed.
