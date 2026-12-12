# 02 · Admin and worker dashboard plan

[Plan](README.md) · [Design system](DESIGN.md) · [Workflow](05-ticket-workflow.md)

## M1–M2 — Connect the workspace

- [ ] Retain role-specific landing at /statistics. Restore identity from the authenticated service. Guard deep links in [routing](../admin/src/App.tsx) and apply server permissions independently. Keep the worker helper directory limited to operational fields.
- [ ] In [AdminLayout](../admin/src/layouts/AdminLayout.tsx), replace full-list badge polling with aggregate counts. Refresh on action, focus and a bounded interval while visible. Cancel pending requests on logout or mode switch. Mark stale values and provide retry.
- [ ] In the [API composition layer](../admin/src/api/index.ts), direct live work exclusively to the real adapter. Remove demo reads from totals, detail and action dispatch. Keep sandbox local. Eliminate empty-list fallbacks that conceal API failures.
- [ ] Show a real phone report in the worker offer list and the admin queue. After claim, remove it from other offers, show the owner, and update admin counts without a manual reload.

## M3–M4 — Surfaces

| Route or area | Delivery and proof |
| --- | --- |
| Admin /statistics | Show summary, category share, handling times and 7/14/30/90 day trends. Filter links reproduce totals. Provide accessible table equivalents and print layout. |
| Worker /statistics | My open, Available, Overdue and Completed cover the worker's authorised records. Distinguish co-assigned work. Protect the user from double claims. |
| /tickets | Preserve query, filters, order and page when returning. Include ratings without per-row calls. Unassigned matches the sidebar exactly. |
| /tickets/:id | Show task dependencies, evidence, requests, timestamps and permitted transitions. Give conflict feedback and reload the latest version. Show escalation after the fourth handoff. |
| /requests | Review the reason, old and proposed values and consequences. Confirm approval or rejection once. Keep review history available. |
| /zones | Admin adds or edits staff in a dialog, assigns zones and professions and sees affected open work before removal. Workers can change their own duty only. |
| /residents | Replace mock-only data access in [ResidentsPage](../admin/src/pages/ResidentsPage.tsx). Invite, edit, search, deactivate and reactivate. Retain historical tickets. Keep simulated reports in sandbox. |
| New community views | Publish and expire notices, review reported content and log moderation decisions. See [07](07-community.md). |

## Presentation rehearsal

1. Start with a live staging ticket and note totals. Enter sandbox from the sidebar. Confirm purple styling, persistent banner, local fixtures and a matching exit control.
2. Add a fictional resident, simulate a report and demonstrate assignment, staff review and dashboard changes. Exercise long names and a narrow viewport.
3. Reset demo data. Verify only the sandbox keys changed. Exit into a freshly loaded live queue. Repeat during a slow request and after refresh.
4. Verify network logs show no live business calls during demo actions. Verify the original ticket, statistics and request count remain unchanged in a controlled staging run.

## Exit criteria

- [ ] Test admin and worker deep links, browser back, expired sessions, failed requests and role changes.
- [ ] Capture responsive tables, dialogs, dropdowns, print charts and empty states in both themes.
- [ ] Confirm no mock volume, history, staff or resident changes appear in live data after a sandbox reset.
