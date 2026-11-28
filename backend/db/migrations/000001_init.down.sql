DROP TABLE IF EXISTS
  access_log, data_exports, ticket_messages, support_tickets, user_settings,
  reminders, notification_prefs, notifications, messages, conversation_members,
  conversations, care_requests, escalations, facilities, lab_results,
  lab_order_tests, lab_orders, lab_tests, medication_doses, prescription_items,
  prescriptions, partner_staff, partners, drug_interactions, drugs,
  consult_note_edits, consult_notes, files, ratings, refunds, payment_events,
  payments, consults, time_blocks, availability_rules, doctor_reviews, doctors,
  consents, hmo_memberships, vitals, conditions, allergies, patient_guardians,
  patients, device_tokens, sessions, otp_codes, users
CASCADE;

DROP FUNCTION IF EXISTS access_log_readonly();
DROP FUNCTION IF EXISTS set_updated_at();

DROP TYPE IF EXISTS
  user_role, user_status, otp_purpose, consult_mode, consult_status,
  doctor_status, pay_method, pay_status, refund_status, rx_status,
  partner_type, partner_status, request_kind, request_status, urgency,
  access_action, access_area, ticket_kind, ticket_status, export_format,
  job_status, notify_channel;
