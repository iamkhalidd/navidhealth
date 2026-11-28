# Navid API plan

Go API + PostgreSQL. One service, one database, for the patient app, the doctor app, pharmacies, labs and admins.

Schema: `db/migrations/000001_init.up.sql`.

## Stack

| Part | Choice |
|---|---|
| Language | Go 1.24+ |
| HTTP | `net/http` + `chi` router |
| Database | PostgreSQL 16+, `pgx/v5` driver, queries written in SQL and generated with `sqlc` |
| Migrations | `golang-migrate` (files in `db/migrations`) |
| Background jobs | `River` (runs on Postgres, no Redis needed) |
| Realtime | WebSockets (`coder/websocket`), fanned out with Postgres `LISTEN/NOTIFY` |
| Video | LiveKit (self-hosted); the API only issues room tokens |
| Payments | Paystack (card, USSD, transfer) + webhooks |
| SMS | Termii (sign-in codes, receipts, export links) |
| Push | Firebase Cloud Messaging |
| Files | S3-compatible bucket, encrypted, short-lived signed links |
| Config | env vars, checked at start-up |
| Logs / errors | `log/slog` JSON logs, Sentry, OpenTelemetry traces |
| API contract | OpenAPI 3.1 file (`api/openapi.yaml`), Dart client generated for both apps |

## Folder layout

```
backend/
  cmd/api/          main.go: HTTP server
  cmd/worker/       main.go: River jobs (same code, separate process)
  internal/
    auth/           OTP, passwords, TOTP, JWT, sessions, role checks
    patients/       profile, family, allergies, vitals, consent, settings
    doctors/        directory, profile, availability, applications
    consults/       slots, holds, booking, reschedule, waiting room, video tokens
    payments/       Paystack, USSD, HMO, receipts, refunds, webhooks
    clinical/       notes, prescriptions + safety checks, labs, escalations, requests
    messages/       conversations, messages, read state
    notify/         notifications, prefs, push, SMS
    partners/       pharmacies, labs, code checks
    admin/          approvals, support, overview metrics
    audit/          access log writer + reader
    realtime/       WebSocket hub
    platform/       db, config, storage, errors, middleware
  db/migrations/    SQL migrations
  db/queries/       SQL for sqlc
  api/openapi.yaml
  docs/
```

## Conventions

- Base URL `/v1`. JSON in and out. Field names `snake_case`.
- Money in kobo (integers). Times in ISO 8601 UTC; the apps show WAT.
- Errors: `{"error": {"code": "slot_taken", "message": "That time was just booked."}}`. The `message` is safe to show the user.
- Lists use cursor paging: `?limit=20&cursor=...`, reply has `next_cursor`.
- Writes that apps may retry (booking, payment start, sending a message) take an `Idempotency-Key` header or a `client_id`.
- Every read or change of a patient's clinical data writes one `access_log` row, in the same transaction.

## Sign-in and roles

| Who | How |
|---|---|
| Patient | Phone → 6-digit SMS code (expires 10 min, 5 tries, resend after 30 s) |
| Doctor | MDCN folio + password → TOTP or SMS code. Biometric unlock is device-side only |
| Pharmacist / lab | Email + password → TOTP |
| Admin | Email + password → TOTP, web only |

- Access token: JWT, 15 min, holds `user_id`, `role`, `session_id`.
- Refresh token: random, 30 days, stored hashed in `sessions`, rotated on every use. Reuse of an old one revokes the session.
- A patient can act for a family member only if `patient_guardians` links them.

## Endpoints

### Auth

| Method | Path | Notes |
|---|---|---|
| POST | `/auth/otp` | `{phone, purpose}` → sends code. Rate-limited per phone and IP |
| POST | `/auth/otp/verify` | `{phone, code}` → tokens. Creates the account on first sign-in |
| POST | `/auth/login` | Doctors/staff/admin: `{folio or email, password}` → `{challenge_id}` |
| POST | `/auth/2fa` | `{challenge_id, code}` → tokens |
| POST | `/auth/refresh` | Rotate refresh token |
| POST | `/auth/logout` | Revoke this session |
| GET | `/me` | User, role, patient or doctor profile, unread counts |
| POST | `/me/devices` | Register FCM token |

### Patient profile, family, settings

| Method | Path | Notes |
|---|---|---|
| GET / PATCH | `/me/patient` | Name, date of birth, sex, blood group |
| GET / POST | `/me/family` | List / add family members (guardian consent for under-18s) |
| GET / PUT | `/me/settings` | Display, data saver, language, privacy switches |
| GET / PUT | `/me/notification-prefs` | Per alert and channel. Urgent clinical alerts can't be turned off |
| POST | `/me/consent` | `{version, record_consults, ai_notes, share_with_gp, help_research}` |
| GET | `/me/access-log` | Who opened my records (P-Privacy) |
| POST | `/me/exports` | `{format: pdf or fhir}` → job; SMS link when ready, valid 7 days |
| POST | `/me/delete` | Needs an SMS code. Starts the 30-day undo |
| POST | `/me/delete/undo` | Cancels deletion before the close date |

### Doctors directory and booking

| Method | Path | Notes |
|---|---|---|
| GET | `/doctors` | `?q=&specialty=&mode=&language=&available_now=` |
| GET | `/doctors/{id}` | Profile, rating, languages, modes, fee |
| GET | `/doctors/{id}/slots` | `?from=&to=&mode=` free slots from availability − blocks − bookings |
| POST | `/triage` | Answers → `{red_flag, route}`. Red flag → emergency, no booking |
| POST | `/consults` | `{doctor_id, patient_id, mode, start, reason, triage_answers}` → status `held` for 5 min |
| GET | `/consults` | `?scope=upcoming or past` |
| GET | `/consults/{id}` | One consult, with payment and note status |
| POST | `/consults/{id}/reschedule` | New slot; old one is released in the same transaction |
| POST | `/consults/{id}/cancel` | Shows refund rule first (`GET /consults/{id}/cancel-quote`) |
| POST | `/consults/{id}/rating` | `{stars, comment}` |

### Payments

| Method | Path | Notes |
|---|---|---|
| POST | `/consults/{id}/payments` | `{method}` → Paystack access code (card/transfer) or USSD code. Prices include fees |
| GET | `/payments/{id}` | Status. USSD screen polls every 5 s for 10 min |
| POST | `/consults/{id}/payments/hmo` | `{provider, member_id}` → covered / pending approval. Booking stays held |
| GET | `/payments/{id}/receipt` | JSON + PDF link. Also sent by SMS |
| POST | `/webhooks/paystack` | Signature checked, stored in `payment_events`, processed once |

Card numbers never touch our servers; Paystack's sheet collects them.

### The live consult

| Method | Path | Notes |
|---|---|---|
| POST | `/consults/{id}/join` | Patient: needs consent + payment; opens 10 min before. Returns LiveKit token |
| POST | `/consults/{id}/admit` | Doctor lets the patient in |
| POST | `/consults/{id}/recording` | Patient allows/denies. Recording only after Allow |
| POST | `/consults/{id}/end` | Ends the call; status → `note_to_sign` |
| POST | `/consults/{id}/escalate` | Urgency, reasons, facility; SMS summary to patient |
| GET | `/consults/{id}/summary` | Patient: only the doctor-signed note. PDF link |

### Doctor work

| Method | Path | Notes |
|---|---|---|
| GET | `/d/today` | Queue, next consult, alerts |
| GET | `/d/schedule` | `?week=` bookings + blocks |
| POST / DELETE | `/d/blocks` | Block time |
| GET / PUT | `/d/availability` | Weekly hours. Applies to new bookings only |
| PATCH | `/d/profile` | Bio, fee, modes, languages, online switch |
| GET | `/d/patients/{id}` | Chart. Writes access log |
| POST | `/d/patients/{id}/emergency-access` | Needs a reason. Logged as emergency |
| GET / PUT | `/d/consults/{id}/note` | Save draft. Each change logged in `consult_note_edits` |
| POST | `/d/consults/{id}/note/ai-draft` | Asks the AI service. Draft only; never signs |
| POST | `/d/consults/{id}/note/sign` | Locks the note; patient summary becomes visible |
| POST | `/d/rx/check` | Items → safety checks (allergy = stop, interactions, max dose) |
| POST | `/d/consults/{id}/prescriptions` | Signs; returns pharmacy code. Allergy stop can't be passed; warnings need a reason |
| POST | `/d/consults/{id}/lab-orders` | Tests + lab → order code |
| GET | `/d/inbox` | Threads and requests, urgent first |
| POST | `/d/requests/{id}/resolve` | Approve refill / sign result / issue sick note, or decline |
| GET | `/d/audit` | My chart-access log |
| POST | `/d/applications` | Doctor sign-up with documents. Account stays pending |

### Health records (patient)

| Method | Path | Notes |
|---|---|---|
| GET | `/health/labs` | Only results a doctor has signed and released |
| GET | `/health/prescriptions` | With pharmacy codes and status |
| GET / POST | `/health/vitals` | Readings |
| GET | `/health/today-meds` | Today's medicines |
| PUT / DELETE | `/health/today-meds/{item_id}` | Tick / untick |
| GET / POST / PATCH | `/reminders` | Medicine and visit reminders |

### Messages

| Method | Path | Notes |
|---|---|---|
| GET | `/conversations` | With last message and unread count |
| GET | `/conversations/{id}/messages` | Paged, newest first |
| POST | `/conversations/{id}/messages` | `{client_id, body, file_id?}`; safe to retry |
| POST | `/conversations/{id}/read` | Marks read up to now |
| POST | `/files` | Get an upload link; `POST /files/{id}/complete` after upload |
| GET | `/files/{id}` | Short-lived download link. Writes access log if clinical |

### Notifications

| Method | Path | Notes |
|---|---|---|
| GET | `/notifications` | Paged |
| POST | `/notifications/{id}/read` · `/notifications/read-all` | |

### Pharmacy and lab partners

| Method | Path | Notes |
|---|---|---|
| GET | `/pharmacy/prescriptions/{code}` | Valid / used / expired, medicine and quantity. No patient history |
| POST | `/pharmacy/prescriptions/{code}/dispense` | Marks used, once |
| GET | `/lab/orders/{code}` | Tests to run |
| POST | `/lab/orders/{code}/results` | Upload PDF; goes to the doctor to sign |

### Admin (web, 2FA)

| Method | Path | Notes |
|---|---|---|
| GET | `/admin/overview` | Metrics against targets, funnel, queues |
| GET | `/admin/doctors` | Applicants with checks |
| POST | `/admin/doctors/{id}/review` | Approve (all checks pass; 2 approvals in first month), ask more, reject with reason |
| GET / POST / PATCH | `/admin/partners` | Pending until all four items received. Pause hides at once |
| GET | `/admin/support` · `/admin/support/{id}` | Tickets |
| POST | `/admin/refunds` · `/admin/refunds/{id}/approve` | Over ₦20,000 needs a second admin (enforced in the database too) |
| GET | `/admin/audit` | Full access log; `?format=csv` |

## Realtime

One WebSocket per signed-in app: `GET /v1/ws` (token in the first message, not the URL).

| Event | To | When |
|---|---|---|
| `message.new` | Both sides of a conversation | A message is sent |
| `conversation.read` | The other side | Read receipts |
| `consult.status` | Patient + doctor | Waiting, admitted, ended |
| `queue.updated` | Doctor | Patient joins waiting room, booking added or cancelled |
| `payment.updated` | Payer | Webhook confirmed payment |
| `notification.new` | User | Any new notification |

Servers pass events between instances with Postgres `LISTEN/NOTIFY`, so no extra broker is needed at first.

## Background jobs (River)

| Job | When |
|---|---|
| Release expired holds | Every minute (`held` past `hold_expires_at` → `expired`) |
| Consult reminders | 30 min and 10 min before (push + SMS by prefs) |
| USSD / transfer payment check | Until paid or 10 min |
| Build data export | On request; SMS link, delete after 7 days |
| Close deleted accounts | Daily: after 30 days, remove personal data, keep what law requires |
| Expire prescriptions | Daily |
| Send receipts and visit summaries | After payment / after note is signed |
| Medicine reminders | Per reminder times |

## Security

- TLS everywhere. Data encrypted at rest (database disk + bucket).
- Passwords: argon2id. OTPs and refresh tokens stored only as hashes.
- Rate limits on sign-in, OTP, and messaging.
- Every handler checks role **and** ownership (a patient only reaches their own and their family's records; a doctor only reaches patients they have a consult or request with, unless emergency access with a reason).
- Webhooks check Paystack's signature and are processed once.
- No card numbers, no bank details typed into our systems.
- Backups daily with point-in-time recovery; restore tested monthly.
- Check NDPA rules on where health data may be stored before choosing the hosting region.

## Build order

1. Skeleton: config, database, migrations, errors, logging, health check, CI.
2. Auth: patient OTP, doctor password + 2FA, sessions.
3. Doctors directory, slots, booking holds, consults.
4. Payments: Paystack card/transfer, webhooks, receipts; then USSD and HMO.
5. Waiting room, LiveKit tokens, realtime events.
6. Notes, prescriptions with safety checks, summaries, pharmacy code check.
7. Messages, notifications, push.
8. Health records, labs, reminders, family.
9. Privacy: access log, exports, account deletion.
10. Admin: approvals, partners, support, refunds, overview.
11. Swap the Flutter apps' demo data for the generated API client, screen by screen.
