# 09 · Deployment and operating plan

[Plan](README.md) · [Database](03-database.md) · [Acceptance cases](08-testing.md)

## Local handover

- [ ] Document tested PHP, MariaDB, Node and Flutter versions, required extensions, environment settings, migration order, media directory, scheduler and initial admin setup.
- [ ] Provide separate setup paths for a clean checkout and an existing database. Verify browser, emulator and physical device connections. Include a synthetic demo seed and sandbox reset instructions.
- [ ] Record the service owner, deployment contact, recovery responsibilities and support channel. Confirm whether any teammate service needs migration or compatibility support.

## Staging

1. Provision isolated HTTPS hosts, least-privilege database credentials, private media storage, email delivery and push credentials. Use separate keys for staging and production.
2. Run migrations and deploy the backward-compatible API before clients. Configure scheduled acceptance, reminders, retries and cleanup. Check worker heartbeat and queue delay.
3. Build the dashboard with explicit live settings. Verify sign-in and real data after a fresh launch. Test admin sandbox entry, reset and exit against controlled staging records.
4. Prepare Android signing, network permission and release configuration. Prepare iOS signing, camera and library usage descriptions and push capability on macOS. Check physically installed builds separately.
5. Run the acceptance matrix. Measure load with realistic tickets, phone photos, worker claims and dashboard refreshes. Record error rate, response times, job age, storage usage and recovery duration.

## Production checklist

- [ ] Approve hosting, domain, release audience, retention policy, recovery targets and operator access. Keep keys and database passwords outside the repository.
- [ ] Take a consistent database and media backup. Verify restoration in isolation. Record release tag, previous deployable version, migration checksums and rollback contact.
- [ ] Deploy compatible changes to the service, dashboard and mobile builds in order. Start with a controlled group. Verify one authorised test report through confirmation and reconcile totals.
- [ ] Check failed sign-ins, API errors, upload failures, pending notifications, job heartbeat, backup age and disk capacity. Assign a named operator and escalation path.
- [ ] Record platform-specific verification and obtain approval before public distribution. Document any remaining limitations and the process for support requests.

## Rollback rehearsal

If access isolation fails, writes become unreliable or core operations stop, pause rollout and affected writes. Preserve logs and identify the last successful transaction. Revert compatible application releases first. Keep installed mobile clients supported by the service. If data recovery is necessary, restore to a separate environment, reconcile intervening writes and validate media links before switching traffic. Record the incident, recovery duration and follow-up test.

## Handover deliverables

Provide versioned API documentation, a migration ledger, a configuration template, a role-based user guide, signed build references, a sandbox presentation script, test evidence, backup and restore instructions and an operator contact list. Keep private keys and real user records out of the handover documents.
