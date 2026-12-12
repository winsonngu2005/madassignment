# 01 · Resident app and mobile redesign

[Plan](README.md) · [Design system](DESIGN.md) · [Integration](06-integration.md)

## M0 — Compare designs before rebuilding screens

Create three sets of Home, Report and Ticket details mockups using identical sample content. Use a corridor light report, a long location, one unread notice and an outstanding repair confirmation. Compare how quickly someone can report an issue, locate an existing report and confirm a repair.

| Direction | What to explore | Risk to check |
| --- | --- | --- |
| Modern blue, recommended | Light canvas, compact navy header, blue primary action and white content | Avoid giving every card equal emphasis |
| Community purple | Warm logo accents and more prominent community stories | Avoid confusing resident screens with admin sandbox |
| Premium navy | Dark identity header and quieter lists | Keep contrast and enough space for urgent actions |

Record the selected concept in DESIGN.md. Produce a clickable path for submission and repair confirmation plus empty, validation and offline variants. Check with a first-time resident and a returning user. Record where either needs help.

## M1–M2 — Navigation and submission

Preserve Flutter BLoC and repository interfaces where practical. Start with [app composition](../lib/main.dart), [dashboard](../lib/features/dashboard/dashboard_screen.dart) and the [report form](../lib/features/report/report_issue_screen.dart).

- [ ] Replace the generic login title and icon. Restore a valid session or show sign-in, registration and recovery. Provide field errors, show password, resend activation and a clear deactivated account message.
- [ ] Keep five destinations in order. Home, My reports, Report, Forum and Profile. The centre action opens the wizard. Back restores the previous tab and scroll position. A notification opens the matching detail after sign-in and access checks.
- [ ] Home prioritises overdue confirmations, current activity and a prominent reporting action. Link counts to the same filters as My reports. Allow users with no tickets to report immediately. Notices remain reachable without scrolling through the full history.
- [ ] Step 1 selects a server category and zero to three photos. Offer camera and gallery, removal, permission recovery and preview. Retain the draft when returning from camera.
- [ ] Step 2 captures title, zone, location text, optional map pin, priority and description. Require an explicit service zone. Explain Urgent. Allow submission without GPS. Revalidate category availability if the catalogue changes.
- [ ] Step 3 previews all values with edit links. Retain drafts per account through interruptions. Show actual upload progress and reuse the request ID on retry. Clear the draft only after the response provides a ticket number. Open that report from the success view.

## M3–M4 — Follow-up and account screens

| Screen | Interaction and exception |
| --- | --- |
| My reports | Search ticket number and title. All, Active, Completed and Closed must use documented filters. Keep cancelled tickets discoverable. Show a separate action for pending confirmation. |
| Details | Show timeline, location, before and after evidence, due time, cancellation reason or rejection explanation. Allow cancellation only while pending or accepted. Refresh on conflict. |
| Repair review | Show deadline, evidence and “Confirm repair” or “Request rework”. Require a reason for rework. Retain previous attempts. After acceptance offer one optional rating with comment. |
| Forum and notices | Follow [community plan](07-community.md). Handle removed content and interrupted media uploads. |
| Profile | Edit name and phone, verify email changes, change password, control alerts and sign out. Remove previous user data from memory and device caches on account switch. |

## Completion evidence

- [ ] Replace mock sign-in and unscoped SQLite queries. Confirm two accounts on one device cannot see each other's tickets, photos, drafts or notifications.
- [ ] Record a phone walkthrough from cold launch through report creation, worker update, rework, acceptance and rating. Repeat with an interrupted upload.
- [ ] Capture small-screen and tablet layouts, permission denial, large text and reduced motion. Verify keyboard dismissal and safe-area behaviour on both target platforms.
