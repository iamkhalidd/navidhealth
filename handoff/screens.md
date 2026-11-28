# Navid · screen specs for Flutter

One section per screen. Generated from the design files, then annotated by hand.

**Read first**

- Theme: `lib/theme/navid_theme.dart` (`NavidTheme.light()` / `.dark()`, doctor app: `doctor: true`). Never type hex codes in widgets; use `Theme.of(context).colorScheme` or `NavidColors`.
- Icons: Material Symbols Rounded via `material_symbols_icons` (e.g. `Symbols.home_rounded`, `fill: 1` when selected).
- Sizes in the designs are **minimums**. Use `ConstrainedBox(minHeight)` or theme `minimumSize`, never fixed heights on anything with text. Test at `textScaler: TextScaler.linear(2.0)`.
- Screen padding 20 side. Bottom action bar: `bottomNavigationBar: SafeArea(child: Padding(NavidSpace.bottomBar, child: FilledButton(...)))`.
- Back: `IconButton` 48 dp with `tooltip` (= screen reader label). Router: go_router with the routes below.
- All states (loading, empty, error, offline) are drawn on the S-Patient-*, S-Doctor and S-Small boards. Components and every state: S-Components.
- AI-written content always sits in the AI banner (`NavidColors.ai`) and needs a human check. Rules: S-AI.

| Screen | Route | Purpose |
|---|---|---|
| A-Doctors | `/admin/doctors` | Approve, reject or ask for documents from doctor applicants. |
| A-Home | `/admin` | Admin overview: key numbers against targets, booking funnel, queues that need a person. |
| A-Partners | `/admin/partners` | Manage partner pharmacies and labs. |
| A-Support | `/admin/support` | Support tickets: refunds, complaints, tech issues. |
| D-Audit | `/d/audit` | Chart access log. |
| D-Call | `/d/consult/:id/call` | Doctor side of the live consult. |
| D-Console | `/d/consult/:id` | Consult console (tablet/web): video, chart, notes side by side. |
| D-Escalate | `/d/consult/:id/escalate` | Refer to hospital or emergency. |
| D-Home | `/d/today` | Doctor today: queue, next consult, alerts. |
| D-Inbox | `/d/inbox` | Messages and results needing a reply. |
| D-Login | `/d/login` | Doctor sign-in with MDCN number + 2FA. |
| D-Note | `/d/consult/:id/note` | Consult note with AI draft to check. |
| D-Patient | `/d/patient/:id` | Patient chart: allergies, history, triage answers. |
| D-Pharmacy | `/pharmacy/check` | Pharmacist checks a prescription code. |
| D-Profile | `/d/profile` | Doctor availability and profile. |
| D-RxSafety | `/d/consult/:id/rx` | Prescribe with allergy and interaction checks. |
| D-Signup | `/d/signup` | Doctor application: licence, specialty, documents. |
| Main | `/home` | Patient home: next visit, quick actions, health summary. |
| P-Book | `/book/:doctorId` | Pick date, time and consult type. |
| P-Call | `/consult/:id/call` | Live video consult. |
| P-Chat | `/consult/:id/chat` | Chat with the doctor, attachments. |
| P-Consent | `/book/consent` | Consent to telemedicine and data use. |
| P-DataSaver | `/profile/data` | Data saver and connection options. |
| P-Delete | `/profile/privacy/delete` | Delete my account with a 30-day undo. |
| P-Display | `/profile/display` | Text size, dark mode, reduce motion, vibration. |
| P-Emergency | `/emergency` | Emergency help: call 112, nearest hospital. |
| P-Export | `/profile/privacy/export` | Download my data (PDF or FHIR). |
| P-Family | `/family` | Manage family profiles (children, parents). |
| P-Find | `/find` | Search and filter doctors. |
| P-HMO | `/book/pay/hmo` | Use an HMO plan: enter ID, see what is covered. |
| P-Health | `/health` | Health records: labs, prescriptions, readings. |
| P-Language | `/profile/language` | App language: English, Pidgin, Yoruba, Hausa, Igbo. |
| P-Login | `/login` | Phone number + SMS code sign-in. |
| P-Manage | `/visits/:id/manage` | Reschedule or cancel a booking. |
| P-Notifs | `/profile/notifications` | Choose SMS / push / WhatsApp per alert type. |
| P-Pay | `/book/pay` | Choose payment: card, transfer, USSD, HMO. |
| P-Privacy | `/profile/privacy` | Who opened my records, sharing choices, export, delete. |
| P-Profile | `/profile` | Profile and settings hub. |
| P-Rate | `/consult/:id/rate` | Rate the consult. |
| P-Receipt | `/receipt/:id` | Payment receipt. |
| P-Reminders | `/reminders` | Medicine and visit reminders. |
| P-Summary | `/consult/:id/summary` | After the call: diagnosis, prescription, next steps. |
| P-Triage | `/book/triage` | Safety questions before booking; red flags send to Emergency. |
| P-USSD | `/book/pay/ussd` | Pay by dialling a bank USSD code. |
| P-Waiting | `/consult/:id/wait` | Waiting room before the doctor joins. |
| P-Welcome | `/welcome` | First screen. Brand, what Navid does, start or sign in. |
| W-Auth | `/web/login` | Web sign-in for patients and doctors. |
| W-D-Inbox | `/web/d/inbox` | Doctor inbox on desktop. |
| W-D-Schedule | `/web/d/schedule` | Doctor weekly schedule. |
| W-D-Settings | `/web/d/settings` | Clinic settings. |
| W-P-Chat | `/web/messages` | Patient messages on desktop. |
| W-P-Home | `/web/home` | Patient home on desktop. |

## A-Doctors · Admin · Doctor approvals

- **Route:** `/admin/doctors`
- **Purpose:** Approve, reject or ask for documents from doctor applicants.
- **Build with:** List + detail panes; document Cards; check rows with pass/fail icons; FilledButton/OutlinedButton
- **Found in design:** status → `Semantics(liveRegion)` ×1; repeated rows → `ListView.builder` / `Column` from a list (×3)
- **Screen state:** `sel`, `decided` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** A-Doctors, A-Home, A-Partners, A-Support, D-Audit
- **Behaviour:** Approve is disabled until every check passes. Two approvals in a doctor’s first month. Every decision goes to the audit log.

## A-Home · Admin · Overview

- **Route:** `/admin`
- **Purpose:** Admin overview: key numbers against targets, booking funnel, queues that need a person.
- **Build with:** NavigationRail + GridView of metric Cards + funnel (LinearProgressIndicator rows) + queue ListTiles
- **Found in design:** tab → `TabBar` ×1; repeated rows → `ListView.builder` / `Column` from a list (×4)
- **Screen state:** `p` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** A-Doctors, A-Home, A-Partners, A-Support, D-Audit
- **Behaviour:** Web only. Admin role + 2FA. Same metric definitions as the success metrics board.

## A-Partners · Admin · Pharmacies & labs

- **Route:** `/admin/partners`
- **Purpose:** Manage partner pharmacies and labs.
- **Build with:** TabBar (Pharmacies/Labs) + DataTable with status chips and Pause/Resume buttons
- **Found in design:** tab → `TabBar` ×1; status → `Semantics(liveRegion)` ×1; repeated rows → `ListView.builder` / `Column` from a list (×2)
- **Screen state:** `t`, `paused`, `p3`, `adding` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** A-Doctors, A-Home, A-Partners, A-Support, D-Audit
- **Behaviour:** Paused partners are hidden from patients at once. New partners stay Pending until licence, superintendent, payout and test scan are in.

## A-Support · Admin · Support & refunds

- **Route:** `/admin/support`
- **Purpose:** Support tickets: refunds, complaints, tech issues.
- **Build with:** Filter tabs + list/detail panes; refund amount as ChoiceChips
- **Found in design:** radio → `RadioListTile or SegmentedButton` ×1; tab → `TabBar` ×1; status → `Semantics(liveRegion)` ×2; repeated rows → `ListView.builder` / `Column` from a list (×4)
- **Screen state:** `f`, `sel`, `amt`, `done`, `replied` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** A-Doctors, A-Home, A-Partners, A-Support, D-Audit
- **Behaviour:** Refunds over N20,000 need a second admin. Clinical complaints go to the medical director. Never ask for card details.

## D-Audit · Doctor · Chart access log

- **Route:** `/d/audit`
- **Purpose:** Chart access log.
- **Build with:** DataTable (web) / ListView (phone)
- **Found in design:** radio → `RadioListTile or SegmentedButton` ×1; repeated rows → `ListView.builder` / `Column` from a list (×2)
- **Screen state:** `f` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** D-Patient
- **Behaviour:** Read only. Export CSV for admins.

## D-Call · Doctor · In consult

- **Route:** `/d/consult/:id/call`
- **Purpose:** Doctor side of the live consult.
- **Build with:** Stack video + bottom sheet with notes; record request button
- **Found in design:** tab → `TabBar` ×1; status → `Semantics(liveRegion)` ×1; text fields → `TextField` ×2; repeated rows → `ListView.builder` / `Column` from a list (×1); fixed bottom action bar → `bottomNavigationBar`
- **Screen state:** `tab`, `rec` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** D-Escalate, D-Note, D-RxSafety
- **Behaviour:** Recording starts only after patient allows.

## D-Console · Doctor consult console

- **Route:** `/d/consult/:id`
- **Purpose:** Consult console (tablet/web): video, chart, notes side by side.
- **Build with:** Row of 3 panes (LayoutBuilder breakpoints)
- **Found in design:** tab → `TabBar` ×1; text fields → `TextField` ×3; repeated rows → `ListView.builder` / `Column` from a list (×3)
- **Screen state:** `sel`, `tab`, `online`, `mic`, `cam` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** D-Console, D-Escalate, D-Home, D-Patient, D-RxSafety, W-D-Inbox, W-D-Schedule, W-D-Settings
- **Behaviour:** Collapse to tabs below 1024 px.

## D-Escalate · Doctor · Escalate care

- **Route:** `/d/consult/:id/escalate`
- **Purpose:** Refer to hospital or emergency.
- **Build with:** RadioListTile urgency + hospital list + summary
- **Found in design:** switch → `Switch/SwitchListTile` ×1; radio → `RadioListTile or SegmentedButton` ×2; status → `Semantics(liveRegion)` ×1; text fields → `TextField` ×1; repeated rows → `ListView.builder` / `Column` from a list (×4); fixed bottom action bar → `bottomNavigationBar`
- **Screen state:** `lvl`, `reasons`, `bp`, `exam`, `fac`, `opts`, `summary`, `contact`, `stay`, `sent` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** D-Call
- **Behaviour:** Sends summary to the patient by SMS.

## D-Home · Doctor · Today

- **Route:** `/d/today`
- **Purpose:** Doctor today: queue, next consult, alerts.
- **Build with:** Scaffold + NavigationBar; ListView of consult Cards
- **Screen state:** `online` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** D-Call, D-Home, D-Inbox, D-Note, D-Patient
- **Behaviour:** Live updates via websocket.

## D-Inbox · Doctor · Inbox

- **Route:** `/d/inbox`
- **Purpose:** Messages and results needing a reply.
- **Build with:** TabBar (All/Urgent/Results) + ListView.builder
- **Found in design:** tab → `TabBar` ×1; status → `Semantics(liveRegion)` ×1; repeated rows → `ListView.builder` / `Column` from a list (×3)
- **Screen state:** `tab`, `decided` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** D-Home, D-Inbox, D-Note, D-Patient, D-Profile
- **Behaviour:** Urgent first. Swipe actions with Dismissible + undo.

## D-Login · Doctor · Sign in

- **Route:** `/d/login`
- **Purpose:** Doctor sign-in with MDCN number + 2FA.
- **Build with:** TextField x2 + code step
- **Found in design:** checkbox → `CheckboxListTile` ×1; text fields → `TextField` ×2
- **Screen state:** `show`, `keep` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** D-Home, D-Signup, P-Welcome
- **Behaviour:** Biometric unlock after first sign-in (local_auth).

## D-Note · Doctor · Consult note

- **Route:** `/d/consult/:id/note`
- **Purpose:** Consult note with AI draft to check.
- **Build with:** TextField multiline sections + AI banner + sign FilledButton
- **Found in design:** tab → `TabBar` ×1; checkbox → `CheckboxListTile` ×1; status → `Semantics(liveRegion)` ×1; text fields → `TextField` ×3; repeated rows → `ListView.builder` / `Column` from a list (×4); fixed bottom action bar → `bottomNavigationBar`
- **Screen state:** `tab`, `codes`, `net`, `ai`, `signed` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** D-Call, D-Home, D-RxSafety
- **Behaviour:** AI draft never auto-signs. Track edits.

## D-Patient · Doctor · Patient chart

- **Route:** `/d/patient/:id`
- **Purpose:** Patient chart: allergies, history, triage answers.
- **Build with:** CustomScrollView with SliverAppBar + Cards
- **Goes to:** D-Audit, D-Call, D-Home
- **Behaviour:** Every open is written to the access log.

## D-Pharmacy · Pharmacy · Check a prescription

- **Route:** `/pharmacy/check`
- **Purpose:** Pharmacist checks a prescription code.
- **Build with:** TextField / QR scan (mobile_scanner) + result Card
- **Found in design:** status → `Semantics(liveRegion)` ×1; alert → `Semantics(liveRegion) + SnackBar` ×1; text fields → `TextField` ×1; repeated rows → `ListView.builder` / `Column` from a list (×1); fixed bottom action bar → `bottomNavigationBar`
- **Screen state:** `step` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Behaviour:** Shows valid, used or expired. No patient history.

## D-Profile · Doctor · Availability & profile

- **Route:** `/d/profile`
- **Purpose:** Doctor availability and profile.
- **Build with:** Weekly hours grid + SwitchListTile + fee fields
- **Found in design:** switch → `Switch/SwitchListTile` ×1; repeated rows → `ListView.builder` / `Column` from a list (×2)
- **Screen state:** `days`, `video`, `chat`, `urgent` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** D-Home, D-Inbox, D-Login, D-Note, D-Patient
- **Behaviour:** Changes apply to new bookings only.

## D-RxSafety · Doctor · Prescribe with safety checks

- **Route:** `/d/consult/:id/rx`
- **Purpose:** Prescribe with allergy and interaction checks.
- **Build with:** Autocomplete drug search + warning banners + dose fields
- **Found in design:** radio → `RadioListTile or SegmentedButton` ×3; status → `Semantics(liveRegion)` ×2; repeated rows → `ListView.builder` / `Column` from a list (×4); fixed bottom action bar → `bottomNavigationBar`
- **Screen state:** `med`, `dose`, `reason`, `signed` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** D-Note
- **Behaviour:** Hard stop on allergy match; override needs a reason.

## D-Signup · Doctor · Apply to join

- **Route:** `/d/signup`
- **Purpose:** Doctor application: licence, specialty, documents.
- **Build with:** Stepper + file_picker uploads
- **Found in design:** radio → `RadioListTile or SegmentedButton` ×1; status → `Semantics(liveRegion)` ×1; text fields → `TextField` ×2; repeated rows → `ListView.builder` / `Column` from a list (×5); fixed bottom action bar → `bottomNavigationBar`
- **Screen state:** `step`, `up`, `res` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** D-Home, D-Login
- **Behaviour:** Account stays pending until verified.

## Main · Patient home

- **Route:** `/home`
- **Purpose:** Patient home: next visit, quick actions, health summary.
- **Build with:** Scaffold + NavigationBar (4 tabs) > CustomScrollView
- **Found in design:** text fields → `TextField` ×1
- **Goes to:** Main, P-Emergency, P-Find, P-Health, P-Manage, P-Notifs, P-Profile, P-Waiting
- **Behaviour:** Pull to refresh. Join call card only appears 10 min before the slot.

## P-Book · Book a consult

- **Route:** `/book/:doctorId`
- **Purpose:** Pick date, time and consult type.
- **Build with:** Horizontal date ListView + Wrap of ChoiceChip slots + SegmentedButton (video/audio/chat); BottomAppBar CTA
- **Found in design:** radio → `RadioListTile or SegmentedButton` ×1; text fields → `TextField` ×1; repeated rows → `ListView.builder` / `Column` from a list (×3)
- **Screen state:** `mode`, `day`, `slot`, `2` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** P-Find, P-Pay
- **Behaviour:** Slot held 5 min after tap. Prices include fees.

## P-Call · Video consult

- **Route:** `/consult/:id/call`
- **Purpose:** Live video consult.
- **Build with:** Stack: remote video, self PiP, top info, bottom control bar of IconButton.filled; recording consent as showModalBottomSheet
- **Found in design:** dialog → `showModalBottomSheet` ×1; status → `Semantics(liveRegion)` ×1
- **Screen state:** `mic`, `cam`, `rec` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** P-Chat, P-Emergency, P-Health, P-Summary
- **Behaviour:** Keep screen awake (wakelock_plus). Mic/cam buttons announce state (Semantics toggled). Recording only after patient taps Allow.

## P-Chat · Patient · Chat

- **Route:** `/consult/:id/chat`
- **Purpose:** Chat with the doctor, attachments.
- **Build with:** ListView.builder(reverse: true) + composer Row (TextField + IconButton)
- **Found in design:** text fields → `TextField` ×1; repeated rows → `ListView.builder` / `Column` from a list (×2)
- **Screen state:** `sent` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** Main, P-Call
- **Behaviour:** New messages: SemanticsService.announce. Offline queue with retry.

## P-Consent · Patient · Consent

- **Route:** `/book/consent`
- **Purpose:** Consent to telemedicine and data use.
- **Build with:** CheckboxListTile list; FilledButton disabled until required boxes ticked
- **Found in design:** switch → `Switch/SwitchListTile` ×1; checkbox → `CheckboxListTile` ×1; repeated rows → `ListView.builder` / `Column` from a list (×2); fixed bottom action bar → `bottomNavigationBar`
- **Screen state:** `agree`, `rec`, `ai`, `share` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** P-Pay, P-Waiting
- **Behaviour:** Store consent version + timestamp on the server.

## P-DataSaver · Patient · Data & connection

- **Route:** `/profile/data`
- **Purpose:** Data saver and connection options.
- **Build with:** SwitchListTile + RadioListTile for video quality
- **Found in design:** switch → `Switch/SwitchListTile` ×2; radio → `RadioListTile or SegmentedButton` ×1; repeated rows → `ListView.builder` / `Column` from a list (×3)
- **Screen state:** `low`, `video`, `wifi`, `offline`, `warn` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** P-Profile
- **Behaviour:** Respect connectivity_plus; default to low data on 2G/3G.

## P-Delete · Patient · Delete my account

- **Route:** `/profile/privacy/delete`
- **Purpose:** Delete my account with a 30-day undo.
- **Build with:** Info list > code entry > done state (one screen, 3 steps)
- **Found in design:** status → `Semantics(liveRegion)` ×1; repeated rows → `ListView.builder` / `Column` from a list (×2); fixed bottom action bar → `bottomNavigationBar`
- **Screen state:** `step`, `code` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** P-Export, P-Privacy
- **Behaviour:** SMS code required. Undo until close date.

## P-Display · Patient · Display & accessibility

- **Route:** `/profile/display`
- **Purpose:** Text size, dark mode, reduce motion, vibration.
- **Build with:** Preview Card + SegmentedButton/RadioListTile + SwitchListTile
- **Found in design:** switch → `Switch/SwitchListTile` ×1; radio → `RadioListTile or SegmentedButton` ×2; repeated rows → `ListView.builder` / `Column` from a list (×3)
- **Screen state:** `size`, `theme`, `motion`, `haptic` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** P-Profile
- **Behaviour:** Text size multiplies MediaQuery textScaler, capped at 2.0. ThemeMode stored locally.

## P-Emergency · Patient · Emergency help

- **Route:** `/emergency`
- **Purpose:** Emergency help: call 112, nearest hospital.
- **Build with:** Full-screen Scaffold with large FilledButton (error colour) + list of hospitals
- **Found in design:** repeated rows → `ListView.builder` / `Column` from a list (×3)
- **Goes to:** Main, P-Triage
- **Behaviour:** Reachable from triage, call and home. Works without login and offline (cached numbers).

## P-Export · Patient · Download my data

- **Route:** `/profile/privacy/export`
- **Purpose:** Download my data (PDF or FHIR).
- **Build with:** CheckboxListTile + SegmentedButton + progress state
- **Found in design:** radio → `RadioListTile or SegmentedButton` ×1; checkbox → `CheckboxListTile` ×1; status → `Semantics(liveRegion)` ×2; repeated rows → `ListView.builder` / `Column` from a list (×2); fixed bottom action bar → `bottomNavigationBar`
- **Screen state:** `step`, `inc`, `fmt` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** P-Privacy
- **Behaviour:** Server job; link sent by SMS, expires in 7 days.

## P-Family · Patient · Family

- **Route:** `/family`
- **Purpose:** Manage family profiles (children, parents).
- **Build with:** ListView of ListTile + add button; profile switcher
- **Found in design:** radio → `RadioListTile or SegmentedButton` ×1; checkbox → `CheckboxListTile` ×1; status → `Semantics(liveRegion)` ×1; text fields → `TextField` ×2; repeated rows → `ListView.builder` / `Column` from a list (×3); fixed bottom action bar → `bottomNavigationBar`
- **Screen state:** `mode`, `rel`, `consent`, `added` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** P-Profile
- **Behaviour:** Guardian consent for under-18s.

## P-Find · Find a doctor

- **Route:** `/find`
- **Purpose:** Search and filter doctors.
- **Build with:** SearchBar + FilterChip row (horizontal ListView) + ListView.builder of Card
- **Found in design:** text fields → `TextField` ×1
- **Goes to:** Main, P-Find, P-Health, P-Profile, P-Triage
- **Behaviour:** Debounce search 300 ms. Empty and offline states from S-Patient-Empty.

## P-HMO · Patient · Use my HMO

- **Route:** `/book/pay/hmo`
- **Purpose:** Use an HMO plan: enter ID, see what is covered.
- **Build with:** TextField + coverage Card + status banner
- **Found in design:** radio → `RadioListTile or SegmentedButton` ×1; status → `Semantics(liveRegion)` ×2; text fields → `TextField` ×1; repeated rows → `ListView.builder` / `Column` from a list (×1); fixed bottom action bar → `bottomNavigationBar`
- **Screen state:** `hmo`, `step` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** P-Consent, P-Pay
- **Behaviour:** Show pending-approval state; booking stays held.

## P-Health · Health records

- **Route:** `/health`
- **Purpose:** Health records: labs, prescriptions, readings.
- **Build with:** TabBar + TabBarView of ListView.builder
- **Found in design:** tab → `TabBar` ×1; repeated rows → `ListView.builder` / `Column` from a list (×1)
- **Screen state:** `tab` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** Main, P-Find, P-Health, P-Profile
- **Behaviour:** Cache for offline. Lab PDFs open in-app.

## P-Language · Patient · Language

- **Route:** `/profile/language`
- **Purpose:** App language: English, Pidgin, Yoruba, Hausa, Igbo.
- **Build with:** RadioListTile list
- **Found in design:** switch → `Switch/SwitchListTile` ×1; radio → `RadioListTile or SegmentedButton` ×1; repeated rows → `ListView.builder` / `Column` from a list (×1); fixed bottom action bar → `bottomNavigationBar`
- **Screen state:** `lang`, `saved`, `match` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** P-Profile
- **Behaviour:** Apply instantly (Locale in app state). Strings in ARB files.

## P-Login · Patient · Sign in

- **Route:** `/login`
- **Purpose:** Phone number + SMS code sign-in.
- **Build with:** TextField (keyboardType: phone, prefix +234) > Pinput-style 6 boxes (custom Row of TextFields)
- **Found in design:** text fields → `TextField` ×1; repeated rows → `ListView.builder` / `Column` from a list (×1)
- **Screen state:** `stage` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** Main, P-Welcome
- **Behaviour:** Auto-read SMS on Android (sms_autofill). Resend after 30 s. Error under the field, never a dialog.

## P-Manage · Patient · Change consult

- **Route:** `/visits/:id/manage`
- **Purpose:** Reschedule or cancel a booking.
- **Build with:** Card + OutlinedButton/TextButton; confirm with AlertDialog
- **Found in design:** radio → `RadioListTile or SegmentedButton` ×4; status → `Semantics(liveRegion)` ×1; repeated rows → `ListView.builder` / `Column` from a list (×4); fixed bottom action bar → `bottomNavigationBar`
- **Screen state:** `mode`, `day`, `time`, `reason`, `done` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** Main
- **Behaviour:** Show refund rule before cancelling.

## P-Notifs · Patient · Notifications

- **Route:** `/profile/notifications`
- **Purpose:** Choose SMS / push / WhatsApp per alert type.
- **Build with:** SwitchListTile groups
- **Found in design:** tab → `TabBar` ×1; repeated rows → `ListView.builder` / `Column` from a list (×3)
- **Screen state:** `tab`, `allRead` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** Main
- **Behaviour:** Urgent clinical alerts cannot be switched off (disabled switch + reason).

## P-Pay · Patient · Payment

- **Route:** `/book/pay`
- **Purpose:** Choose payment: card, transfer, USSD, HMO.
- **Build with:** RadioListTile methods + summary Card; BottomAppBar CTA with price
- **Found in design:** radio → `RadioListTile or SegmentedButton` ×1; repeated rows → `ListView.builder` / `Column` from a list (×1)
- **Screen state:** `m` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** P-Book
- **Behaviour:** Use Paystack/Flutterwave SDK sheets. Never store card numbers.

## P-Privacy · Patient · Privacy

- **Route:** `/profile/privacy`
- **Purpose:** Who opened my records, sharing choices, export, delete.
- **Build with:** ListView: access log ListTiles, SwitchListTile x5, link rows
- **Found in design:** switch → `Switch/SwitchListTile` ×1; repeated rows → `ListView.builder` / `Column` from a list (×2)
- **Screen state:** `share`, `ai`, `rec`, `research`, `offers` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** P-Delete, P-Export, P-Profile
- **Behaviour:** Switches save immediately with a SnackBar undo.

## P-Profile · Patient · Profile

- **Route:** `/profile`
- **Purpose:** Profile and settings hub.
- **Build with:** ListView of ListTile rows with leading icon + chevron
- **Found in design:** switch → `Switch/SwitchListTile` ×1; repeated rows → `ListView.builder` / `Column` from a list (×1)
- **Screen state:** `reminders`, `bio` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** Main, P-Family, P-Find, P-Health, P-Profile, P-Welcome
- **Behaviour:** Each row is one tap target.

## P-Rate · Patient · Rate your consult

- **Route:** `/consult/:id/rate`
- **Purpose:** Rate the consult.
- **Build with:** Row of 5 IconButton stars + FilterChip reasons + TextField
- **Found in design:** radio → `RadioListTile or SegmentedButton` ×1; status → `Semantics(liveRegion)` ×2; text fields → `TextField` ×1; repeated rows → `ListView.builder` / `Column` from a list (×2); fixed bottom action bar → `bottomNavigationBar`
- **Screen state:** `stars`, `tags`, `sent` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** Main, P-Summary
- **Behaviour:** Skippable. Low ratings offer a support contact.

## P-Receipt · Patient · Receipt

- **Route:** `/receipt/:id`
- **Purpose:** Payment receipt.
- **Build with:** Card with rows (ListTile dense) + Share/Download buttons
- **Found in design:** repeated rows → `ListView.builder` / `Column` from a list (×2); fixed bottom action bar → `bottomNavigationBar`
- **Screen state:** `saved` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** Main, P-Profile
- **Behaviour:** PDF via printing package. Also sent by SMS.

## P-Reminders · Patient · Reminders

- **Route:** `/reminders`
- **Purpose:** Medicine and visit reminders.
- **Build with:** ListView of SwitchListTile + FAB to add; time picker showTimePicker
- **Found in design:** switch → `Switch/SwitchListTile` ×2; radio → `RadioListTile or SegmentedButton` ×1; alert → `Semantics(liveRegion) + SnackBar` ×1; text fields → `TextField` ×1; repeated rows → `ListView.builder` / `Column` from a list (×3)
- **Screen state:** `ch`, `sms`, `wa`, `push`, `voice`, `t1d`, `t1h`, `t15`, `med`, `time`, `7` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** P-Profile
- **Behaviour:** flutter_local_notifications; works offline.

## P-Summary · Patient · Visit summary

- **Route:** `/consult/:id/summary`
- **Purpose:** After the call: diagnosis, prescription, next steps.
- **Build with:** CustomScrollView of Cards; AI-written parts use the AI banner
- **Found in design:** fixed bottom action bar → `bottomNavigationBar`
- **Screen state:** `simple` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** Main, P-Book, P-Chat, P-Emergency, P-Health, P-Rate
- **Behaviour:** Doctor-signed content only. Download as PDF.

## P-Triage · Patient · Safety check

- **Route:** `/book/triage`
- **Purpose:** Safety questions before booking; red flags send to Emergency.
- **Build with:** Stepper-like PageView, RadioListTile per answer, LinearProgressIndicator
- **Found in design:** radio → `RadioListTile or SegmentedButton` ×1; checkbox → `CheckboxListTile` ×1; repeated rows → `ListView.builder` / `Column` from a list (×3); fixed bottom action bar → `bottomNavigationBar`
- **Screen state:** `who`, `flags`, `reason` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** P-Book, P-Emergency, P-Find
- **Behaviour:** Any red-flag answer routes to /emergency immediately. Answers are sent to the doctor.

## P-USSD · Patient · Pay with USSD

- **Route:** `/book/pay/ussd`
- **Purpose:** Pay by dialling a bank USSD code.
- **Build with:** Bank DropdownMenu + code Card with copy IconButton + url_launcher tel:
- **Found in design:** radio → `RadioListTile or SegmentedButton` ×1; status → `Semantics(liveRegion)` ×1; repeated rows → `ListView.builder` / `Column` from a list (×1); fixed bottom action bar → `bottomNavigationBar`
- **Screen state:** `bank`, `copied`, `paid` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** P-Pay, P-Receipt
- **Behaviour:** Poll payment status every 5 s for 10 min.

## P-Waiting · Patient · Waiting room

- **Route:** `/consult/:id/wait`
- **Purpose:** Waiting room before the doctor joins.
- **Build with:** Column with camera preview (camera pkg) + mic/cam toggles + checklist
- **Found in design:** switch → `Switch/SwitchListTile` ×1; status → `Semantics(liveRegion)` ×2; fixed bottom action bar → `bottomNavigationBar`
- **Screen state:** `cam`, `audio`, `sound` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** Main, P-Call, P-Emergency
- **Behaviour:** Test connection; offer audio-only on weak network.

## P-Welcome · Welcome to Navid

- **Route:** `/welcome`
- **Purpose:** First screen. Brand, what Navid does, start or sign in.
- **Build with:** Scaffold > SafeArea > Column; FilledButton + OutlinedButton
- **Found in design:** tab → `TabBar` ×1; repeated rows → `ListView.builder` / `Column` from a list (×1)
- **Screen state:** `i` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** D-Login, P-Login
- **Behaviour:** Language picker before sign-up. No account needed to see prices.

## W-Auth · Navid · Sign in

- **Route:** `/web/login`
- **Purpose:** Web sign-in for patients and doctors.
- **Build with:** Centered Card max 440 px
- **Found in design:** tab → `TabBar` ×1; text fields → `TextField` ×3; repeated rows → `ListView.builder` / `Column` from a list (×2)
- **Screen state:** `role` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** D-Console, W-P-Home
- **Behaviour:** Same flows as mobile.

## W-D-Inbox · Navid Clinic · Inbox

- **Route:** `/web/d/inbox`
- **Purpose:** Doctor inbox on desktop.
- **Build with:** NavigationRail + list + detail panes
- **Found in design:** tab → `TabBar` ×1; status → `Semantics(liveRegion)` ×1; text fields → `TextField` ×1; repeated rows → `ListView.builder` / `Column` from a list (×5)
- **Screen state:** `f`, `sel`, `decided`, `sent` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** D-Console, D-Patient, D-RxSafety, W-D-Inbox, W-D-Schedule, W-D-Settings
- **Behaviour:** Keyboard shortcuts j/k to move.

## W-D-Schedule · Navid Clinic · Schedule

- **Route:** `/web/d/schedule`
- **Purpose:** Doctor weekly schedule.
- **Build with:** Custom calendar grid (or syncfusion/table_calendar)
- **Found in design:** repeated rows → `ListView.builder` / `Column` from a list (×4)
- **Screen state:** `sel` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** D-Console, D-Patient, D-RxSafety, W-D-Inbox, W-D-Schedule, W-D-Settings
- **Behaviour:** Drag to block time.

## W-D-Settings · Navid Clinic · Settings

- **Route:** `/web/d/settings`
- **Purpose:** Clinic settings.
- **Build with:** NavigationRail + form sections
- **Found in design:** switch → `Switch/SwitchListTile` ×3; radio → `RadioListTile or SegmentedButton` ×1; status → `Semantics(liveRegion)` ×1; text fields → `TextField` ×2; repeated rows → `ListView.builder` / `Column` from a list (×5)
- **Screen state:** `days`, `Mon`, `Tue`, `Wed`, `Thu`, `Fri`, `Sat`, `Sun`, `fees`, `video`, `audio`, `chat`, `notifs`, `req`, `wait`, `lab`, `digest`, `sched`, `saved` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** D-Console, D-Patient, D-Profile, D-RxSafety, W-Auth, W-D-Inbox, W-D-Schedule, W-D-Settings
- **Behaviour:** Save bar appears when dirty.

## W-P-Chat · Navid · Messages

- **Route:** `/web/messages`
- **Purpose:** Patient messages on desktop.
- **Build with:** Master-detail Row
- **Found in design:** text fields → `TextField` ×1; repeated rows → `ListView.builder` / `Column` from a list (×2)
- **Screen state:** `c`, `sent` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** P-Call, P-Find, P-Health, P-Notifs, P-Profile, P-Triage, W-P-Chat, W-P-Home
- **Behaviour:** Below 840 px becomes two routes.

## W-P-Home · Navid · Patient home

- **Route:** `/web/home`
- **Purpose:** Patient home on desktop.
- **Build with:** NavigationRail + 2-column grid
- **Found in design:** checkbox → `CheckboxListTile` ×1; text fields → `TextField` ×1; repeated rows → `ListView.builder` / `Column` from a list (×3)
- **Screen state:** `taken`, `asp` (hold in a Riverpod/Bloc notifier, not in the widget)
- **Goes to:** P-Call, P-Find, P-Health, P-Notifs, P-Profile, P-Triage, W-P-Chat, W-P-Home
- **Behaviour:** Breakpoint 840 px: rail; below: NavigationBar.
