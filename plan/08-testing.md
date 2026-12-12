# 08 · Verification and acceptance

[Plan](README.md) · [Design checks](DESIGN.md) · [Release](09-release.md)

## Test layers

- [ ] Replace the [starter counter test](../test/widget_test.dart) with startup, sign-in and report tests. Pin Flutter tooling, refresh dependencies in a controlled change and record analyser results.
- [ ] Add backend unit tests for transitions, eligibility, deadlines and visibility. Run database tests against MariaDB with real transactions, separate concurrent connections and a controllable clock.
- [ ] Run shared contract fixtures through Dart and TypeScript. Build the React client, run type checks and browser tests, and exercise Flutter widget and device integration tests.
- [ ] Capture responsive screens and compare to the design guide. Check keyboard, screen reader, reduced motion, long names, large text, dark rail contrast and popovers in dialogs.
- [ ] Run cross-device tests against a clean staging seed. Use the [integration actors](06-integration.md) and synthetic photos. Keep credentials and personal data out of recordings.

## Acceptance cases

| ID | Exercise | Pass condition |
| --- | --- | --- |
| T01 | Register, sign in, edit profile, recover password, deactivate | Revoked sessions stop working. Reactivation requires fresh authentication. |
| T02 | R1 signs out, R2 opens the same phone and saved report link | No previous drafts, private photos, ticket changes or ratings are accessible. |
| T03 | Lose connection during upload, then retry | One report, ordered media, one history event and no orphaned public file. |
| T04 | W1 and W2 claim simultaneously | Exactly one succeeds, one conflict, one owner and one assignment event. |
| T05 | Change duty, zones and skills, including Others without an admin | Eligible offers, public pool, badges and unassigned filter agree. |
| T06 | Approve and reject each worker request, repeat a decision | The accepted change applies once. Rejection has no ticket side effect. |
| T07 | Add a helper, chained tasks and a fourth handoff | Blocked work resumes in order, escalation appears and early completion fails. |
| T08 | Complete, return for rework, repair and rate | Evidence and reasons persist per attempt. One final rating. |
| T09 | Advance the clock before, at and after 48 hours and race confirmation | One final decision, no stale attempt accepted, no duplicate notification. |
| T10 | Compare category totals, ratings, charts and queue links over 7, 14, 30 and 90 days | Correct Malaysia dates and handling averages, including empty periods and missing timestamps. |
| T11 | Publish and expire a notice, post, comment, like and moderate | Correct audience, persistent state, private moderation data and working removed links. |
| T12 | Deny notifications, sign out, retry delivery and sign in as another user | Correct preferences and device binding. No cross-account alert. |
| T13 | Enter sandbox during refresh, simulate, reset, exit and compare database | No live business changes or mixed demo records. Presentation styling and focus recover. |
| T14 | Force API failure, session timeout and concurrent edit | Errors stay visible. No false empty queue, lost form or silent overwrite. |
| T15 | Run on small phone, tablet and desktop with scaled text | All primary actions reachable. No overlapping charts, broken menus, split pills or clipped text. |
| T16 | Clean install, migrate older data, restore database and files, roll back | Counts, evidence links and login survive. Previous version can read restored data. |
| T17 | Install signed app and use production-like HTTPS staging | Camera, gallery, map, uploads, inbox and push work on the recorded device. |

## Evidence and release decision

For each case record commit, environment, build, schema version, device, steps, expected result, actual result and redacted evidence. Mark Pass, Fail, Blocked or Untested. Record defects with owner and retest result. Access leaks, data loss, broken core journeys and failed recovery block rollout. Report each platform independently.
