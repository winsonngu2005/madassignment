# 06 · Cross-client integration plan

[Plan](README.md) · [API](04-backend.md) · [Test matrix](08-testing.md)

## Connection matrix

| Environment | Resident | Admin and worker | Data |
| --- | --- | --- | --- |
| Local development | Emulator host alias or reachable development hostname | Browser using local API proxy | Disposable MariaDB and private media |
| Automated tests | Fake service for widget tests and real service for integration | Separate role sessions | Synthetic data, reset between runs |
| Staging | Signed test app on a phone | HTTPS staging dashboard | Dedicated staging schema, files and push configuration |
| Production | Release API hostname | Same-site HTTPS service where possible | Production credentials and backups |
| Presentation sandbox | Simulated resident inside dashboard | Admin enters local sandbox | Sandbox storage only |

## Adapter changes

- [ ] Configure separate Flutter build environments and web API base settings. Keep secrets on the server. Check connectivity from the phone itself. A physical device cannot reach the computer through its own localhost.
- [ ] Replace [mock accounts](../lib/data/repositories/auth_repository.dart), [local tickets](../lib/data/repositories/ticket_repository.dart) and [in-memory forum](../lib/data/repositories/forum_repository.dart) with authenticated adapters injected at [startup](../lib/main.dart). Preserve existing BLoC behaviour where possible.
- [ ] Replace mock resident imports in the web page with workspace methods and enable the live route. Update [web requests](../admin/src/api/realApi.ts) for session cookies, upload POST, idempotency, pagination and recoverable errors. Ensure deployment explicitly selects live mode.
- [ ] Switch reporting, offers and staff catalogues together. Use server codes and resolve display names from one catalogue. Do not infer the zone from free text. Treat IDs as opaque references.
- [ ] Introduce shared JSON fixtures for missing optional fields, staff role, ratings, coordinates, photos, requests, pagination and errors. Assert both clients decode the same payloads.
- [ ] Refresh affected views after successful mutations and on resume. Ignore obsolete responses after account, route or workspace changes. Avoid concurrent refreshes. Keep drafts on transient failure and require a reload after a version conflict.

## First integrated run

1. Seed residents R1 and R2, admin A1 and two on-duty Zone A electricians W1 and W2. Open separate sessions.
2. R1 submits one lighting report with a photo. Capture the generated ticket number and trace ID. Confirm one stored record, one photo and two offers.
3. A1 sees a pending ticket outside Unassigned. Both workers see it. W1 claims it. W2 loses access to the offer and cannot alter it.
4. R1 sees the accepted state after refresh. R2 cannot retrieve the detail or media. Restart the service and clients. Confirm the same owner, history and image.
5. Complete the repair, request rework, complete again and rate. Verify notifications and admin totals. Repeat with an unmatched category to exercise manual assignment.

## Cutover checks

- [ ] Exercise sandbox entry during a slow live request and exit during local updates. Keep cached demo IDs out of live actions.
- [ ] Compare ticket times around midnight in Malaysia, including a phone set to another time zone.
- [ ] Disable connectivity mid-upload and retry. Verify one ticket and one file. Ensure expired sessions never replay actions as a different user.
- [ ] Document API version compatibility for already-installed mobile builds. Keep earlier clients operational until their planned retirement.
