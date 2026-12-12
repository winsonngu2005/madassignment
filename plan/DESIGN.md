# MyHanns shared design system

[Plan index](README.md) · Proposed specification for Flutter residents, React admins and workers, and admin sandbox

Use this guide when designing a screen, dialog, loading state or notification. It describes the target. Flutter currently uses teal and the web app has overlapping CSS definitions. Adoption needs implementation and screenshot checks on both platforms.

## 1. Identity and hierarchy

Use the [Community Heart mark](../admin/public/images/myhanns-heart.png) with the wordmark **MyHanns**. Preserve the original proportions and colours. Allow clear space equal to one quarter of the mark width. Use a 36–40 unit mark in headers and 64–80 on sign-in. Bundle the same master asset in Flutter. Give decorative marks empty semantics when the adjacent wordmark is already read aloud.

Show one main purpose per screen. A resident should immediately see the next action. Staff need a scannable queue with ticket number, status, location and deadline. Keep the same status words and colour meanings on both. Place the name beside the role pill on the dashboard. Reserve the purple dotted canvas and persistent “Sandbox mode · Local demo data” banner for presentations.

## 2. Colour tokens

These values consolidate the existing web palette. Use semantic names in CSS custom properties and Flutter ThemeExtension. Colours are hexadecimal sRGB. The foreground column gives the intended pairing.

| Token | Surface | Foreground | Use |
| --- | --- | --- | --- |
| canvas | #F2F5FB | #101932 | Page background |
| surface | #FFFFFF | #101932 | Card, menu, sheet, dialog |
| muted | #FFFFFF | #52617A | Secondary copy and timestamps |
| rail | #0E1732 | #FFFFFF | Navigation and brand header |
| primary | #234BE0 | #FFFFFF | Main action and selected option |
| primaryPressed | #173AC5 | #FFFFFF | Pressed action |
| selected | #EDF2FF | #173AC5 | Hover and selected filter |
| sandboxCanvas | #F6F3FF | #101932 | Demo workspace |
| sandboxRail | #39216A to #21163E | #FFFFFF | Demo navigation |
| sandboxPrimary | #6940CD | #FFFFFF | Demo actions and selected options |
| sandboxPressed | #5126B4 | #FFFFFF | Pressed demo action |
| danger | #DC2626 | #FFFFFF | Destructive confirmation and unread counts |
| roleAdmin | #FCD34D | #0F172A | Admin pill in both modes |
| roleWorker | #67E8F9 | #0F172A | Worker pill in both modes |

Use #DCE3EF for decorative dividers and #E2DAF4 in sandbox. Use #64748B for essential input edges on white. Focus uses a 3 unit #234BE0 outline with a 2 unit gap on light surfaces and white on dark surfaces. Check contrast after changing any background. Keep colour out of the sole indication of state.

### Status and badge dictionary

| Text | Background | Text colour | Cue |
| --- | --- | --- | --- |
| Pending | #FEF3C7 | #92400E | Clock |
| Accepted | #DBEAFE | #1D4ED8 | Person with check |
| In progress | #EDE9FE | #6D28D9 | Tools |
| Completed | #DCFCE7 | #166534 | Check |
| Rejected | #FEE2E2 | #991B1B | Cross |
| Cancelled | #F1F5F9 | #475569 | Minus |
| Awaiting confirmation | #FEF3C7 | #92400E | Confirmation prompt |
| Rework requested | #FEE2E2 | #991B1B | Return arrow |

- Acceptance is a separate field. After completion show “Awaiting confirmation” to the resident until confirmed. Keep the completion event in history. For rework show the current work status and the reason.
- Use green for On duty, slate for Off duty and Deactivated. Use red for Overdue, amber for Almost due, slate for No due date. Pair each with its text. Display Low, Normal or Urgent separately from ticket status.
- All numeric notification badges are red with white text, including Requests, Unassigned and the inbox. Hide zero, cap at 99+ visually and announce the actual count. If refresh fails keep the last known count marked stale. Never replace a failure with zero.
- Pills use 4 by 8 padding, full rounding and one line. Move the whole pill to the next row when space is tight. Never split “On duty” across lines.

## 3. Type and layout

Proposed family is Plus Jakarta Sans, locally bundled after licence review, with system sans-serif fallback. Support platform text scaling. Use logical pixels in Flutter, scalable rem text on web and CSS pixels for layout. The values below are defaults at normal scaling.

| Style | Phone size / line | Desktop size / line | Weight |
| --- | --- | --- | --- |
| Page title | 24 / 32 | 32 / 40 | 700 |
| Section | 18 / 26 | 20 / 28 | 700 |
| Card title | 16 / 24 | 16 / 24 | 600 |
| Body and form input | 16 / 24 | 16 / 24 | 400 |
| Dense table | 14 / 20 | 14 / 20 | 400 |
| Button | 16 / 22 | 14 / 20 | 600 |
| Metadata and badge | 12 / 18 | 12 / 18 | 600 |

- Space in 4, 8, 12, 16, 24, 32 and 48 increments. Use 8 between related elements, 16 inside cards and 24 between sections. Use 8 radius for fields and buttons, 12 for cards and menus, 16 for dialogs and 20 for top corners of sheets.
- Phone gutters are 16, tablet 24, desktop 32. Keep the web content within 1500 and long forms within 680. At 950 and below collapse the web rail. At 700 and below stack forms and convert dense rows into labelled cards. Use available content width to wrap actions earlier when needed.
- Flutter uses a single column below 600, centred forms on tablets and a list/detail split where both panes fit at 900 or wider. Respect safe areas and the keyboard. Maintain 48 by 48 touch targets and at least 40 high desktop actions.
- Prefer a thin border for cards. Reserve elevation for floating navigation, menus and dialogs. Use 20–24 unit rounded line icons. Keep one icon per concept across platforms, with names and accessible labels for icon-only actions.

## 4. Components and interaction

| Component | Shared behaviour |
| --- | --- |
| Primary button | One clear verb per task, solid primary fill. Keep width stable when busy. Disable repeat submissions and announce completion. |
| Secondary and destructive | Neutral outlined Cancel or Back. Separate destructive actions from Save. Confirm the object, consequence and explicit action such as “Deactivate resident”. |
| Text field | Persistent label, required indicator explained once, optional helper and inline error. Preserve entered values. Focus the first invalid field on submit. |
| Dropdown | White outlined trigger with right chevron. Open a white rounded menu with 8 padding and 44–48 high rows. Current choice uses solid primary, white bold text and a check. Keep hover lighter. Match trigger width or expand within the viewport. Flip above when needed. |
| Selection | Use the same options in pages and dialogs. On narrow touch screens use a labelled sheet for long lists. Web supports arrows, typing, Enter and Escape. Restore focus and scroll the selected option into view. |
| Search and filters | Search with clear control, visible active filters, result count and Reset filters. Preserve filters and scroll position on return from details. |
| Dialog and sheet | Title, concise instructions, scrollable body and visible footer. Desktop default width 480, complex forms up to 680. Keep focus inside and restore it on close. Confirm discarding unsaved work. |
| List and table | Place identifiers first, align numbers consistently and keep status intact. Wrap names. Put excess actions in a labelled menu before controls collide. Preserve all row actions in mobile cards. |
| KPI and chart | Show the metric, period and unit. Link actionable totals to matching filters. Place legends outside plots, reserve room for labels and provide a text summary. Distinguish no reports from unavailable history. |
| Photo picker | Show thumbnail, remove, retry and upload progress. Display the limit before selection. Allow full-screen preview and make before and after evidence identifiable in text. |
| Timeline | Show event, actor when permitted, explicit local date and time, reason and evidence. Mark current and future steps distinctly. Include cancellations and repeated repairs. |
| Toast and banner | Toast for brief success. Persistent inline message with Retry for failed work. Use a banner for offline, stale data and sandbox. Avoid covering controls or system navigation. |

## 5. Screen templates

| Surface | Layout order |
| --- | --- |
| Login, registration, recovery | Mark and wordmark, title, form, primary action, recovery or sign-in link |
| Resident home | Greeting and inbox, Report an issue, items needing action, recent reports, community notices |
| Report wizard | Back and step count, step title, fields, inline validation, safe-area footer with next action |
| Ticket detail | Identifier and status, next action, location and evidence, progress timeline, secondary actions |
| Admin and worker | Branded rail, welcome and role, page title, actions, summary or filters, results, pagination |
| Management | Search and filters, Add action, list, shared add/edit dialog, separate confirmation |
| Community and inbox | Title, filters, timestamped list, detail, contextual actions and reporting |
| Profile and settings | Identity, grouped rows, labelled switches, account actions and sign out |

Use sentence case. Say “Worker” for the staff role, “Report an issue” for submission, “My reports” in Flutter and “Tickets” in operations. Keep the same ticket number everywhere. Use “Deactivate” and “Reactivate” for resident accounts. Display dates as 12 Dec 2026, 3:45 PM in Malaysia time and include the year on detail pages.

## 6. Motion and recovery

- Use 120–180 ms for press feedback and 220–300 ms for route or sheet transitions. Preserve the dashboard's existing one-second minimum for deliberate foreground loading sequences and the approximately 1.85 second sandbox change. Background refreshes must stay unobtrusive.
- Show the heart mark on sign-in, a flask on sandbox entry and a home symbol on exit. Keep Enter sandbox and Exit sandbox in the same location with identical dimensions. Honour reduced motion with immediate state changes and static status text.
- First load uses skeletons matching the final layout. Refresh keeps content visible. Empty lists explain what starts the list. Filtered emptiness offers Reset filters. Offline screens retain drafts. Permission errors explain recovery. Session expiry returns to sign-in without exposing the previous user's data.

## 7. Adoption and review

- [ ] Create a shared token file and generate or compare web variables and Flutter theme values. Reconcile [base CSS](../admin/src/styles.css), [workspace CSS](../admin/src/workspace.css), [motion](../admin/src/motion.css), [Flutter colours](../lib/core/theme/app_colors.dart) and [Flutter theme](../lib/core/theme/app_theme.dart).
- [ ] Build a component gallery in each client covering default, focus, hover, pressed, disabled, loading, error and selected states. Reuse the [web dropdown](../admin/src/components/Dropdown.tsx) in dialogs.
- [ ] Capture Home, Report, Details, Tickets, Requests, staff and resident dialogs at 320, 390, 768, 1024 and 1440 where applicable. Repeat with long names, 200% text, keyboard open and both dashboard themes.
- [ ] Check normal text contrast of at least 4.5 to 1 and essential control boundaries of at least 3 to 1. Verify keyboard, TalkBack, VoiceOver, reduced motion, focus restoration and screen-reader announcements.
- [ ] Compare the same ticket on phone, admin and worker screens. Identifier, status meaning, priority, time, photo ordering and available next actions must agree with permissions. Reject clipped labels, overlapping legends, split pills and hidden actions.
