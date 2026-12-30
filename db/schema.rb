# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_30_120000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "account_relationships", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "account_id", null: false
    t.datetime "created_at", null: false
    t.uuid "holder_id", null: false
    t.string "holder_type", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_account_relationships_on_account_id"
    t.index ["holder_type", "holder_id"], name: "index_account_relationships_on_holder"
  end

  create_table "accounting_billing_lines", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "run_id", null: false
    t.uuid "person_id", null: false
    t.string "customer_external_id"
    t.bigint "amount_cents", null: false
    t.string "status", default: "pending", null: false
    t.uuid "request_id", null: false
    t.string "external_id"
    t.text "error"
    t.datetime "sent_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["person_id"], name: "index_accounting_billing_lines_on_person_id"
    t.index ["request_id"], name: "index_accounting_billing_lines_on_request_id", unique: true
    t.index ["run_id", "person_id"], name: "index_accounting_billing_lines_on_run_id_and_person_id", unique: true
    t.index ["run_id", "status"], name: "index_accounting_billing_lines_on_run_id_and_status"
  end

  create_table "accounting_billing_runs", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "gateway_id", null: false
    t.uuid "rule_id"
    t.uuid "created_by_id"
    t.string "item_external_id", null: false
    t.bigint "amount_cents", null: false
    t.date "txn_date"
    t.date "due_on"
    t.text "memo"
    t.boolean "create_customers", default: false, null: false
    t.boolean "send_from_source", default: false, null: false
    t.string "status", default: "draft", null: false
    t.datetime "finished_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_accounting_billing_runs_on_created_by_id"
    t.index ["gateway_id"], name: "index_accounting_billing_runs_on_gateway_id"
    t.index ["rule_id"], name: "index_accounting_billing_runs_on_rule_id"
  end

  create_table "accounting_credentials", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "gateway_id", null: false
    t.text "access_token"
    t.datetime "access_token_expires_at"
    t.text "refresh_token"
    t.datetime "refresh_token_expires_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["gateway_id"], name: "index_accounting_credentials_on_gateway_id", unique: true
  end

  create_table "accounting_customer_dismissals", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "gateway_id", null: false
    t.string "customer_external_id", null: false
    t.uuid "person_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["gateway_id", "customer_external_id", "person_id"], name: "index_accounting_customer_dismissals_on_customer_and_person", unique: true
    t.index ["person_id"], name: "index_accounting_customer_dismissals_on_person_id"
  end

  create_table "accounting_customer_links", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "gateway_id", null: false
    t.string "customer_external_id", null: false
    t.uuid "person_id", null: false
    t.string "source", null: false
    t.uuid "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_accounting_customer_links_on_created_by_id"
    t.index ["gateway_id", "customer_external_id", "person_id"], name: "index_accounting_customer_links_on_customer_and_person", unique: true
    t.index ["person_id"], name: "index_accounting_customer_links_on_person_id"
  end

  create_table "accounting_person_milestones", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "rule_id", null: false
    t.uuid "person_id", null: false
    t.string "name", null: false
    t.date "due_on", null: false
    t.bigint "balance_at_most_cents"
    t.integer "balance_at_most_percent"
    t.integer "position", default: 0, null: false
    t.text "note"
    t.uuid "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_accounting_person_milestones_on_created_by_id"
    t.index ["person_id"], name: "index_accounting_person_milestones_on_person_id"
    t.index ["rule_id", "person_id"], name: "index_accounting_person_milestones_on_rule_id_and_person_id"
  end

  create_table "accounting_records", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "gateway_id", null: false
    t.string "entity_type", null: false
    t.string "external_id", null: false
    t.string "revision"
    t.jsonb "data", default: {}, null: false
    t.string "role", null: false
    t.string "customer_external_id"
    t.string "parent_external_id"
    t.string "name"
    t.string "email"
    t.string "reference"
    t.boolean "active", default: true, null: false
    t.string "number"
    t.date "txn_date"
    t.date "due_on"
    t.bigint "total_cents"
    t.bigint "balance_cents"
    t.boolean "voided", default: false, null: false
    t.jsonb "lines", default: [], null: false
    t.string "item_ids", default: [], null: false, array: true
    t.string "class_ids", default: [], null: false, array: true
    t.string "location_ids", default: [], null: false, array: true
    t.jsonb "applied_to", default: [], null: false
    t.bigint "unapplied_cents"
    t.string "pay_url"
    t.string "external_url"
    t.string "public_label"
    t.text "description"
    t.datetime "external_updated_at"
    t.datetime "deleted_at"
    t.datetime "fetched_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["class_ids"], name: "index_accounting_records_on_class_ids", using: :gin
    t.index ["gateway_id", "customer_external_id"], name: "idx_on_gateway_id_customer_external_id_4fc69e5f26"
    t.index ["gateway_id", "entity_type", "external_id"], name: "index_accounting_records_on_source_and_external_id", unique: true
    t.index ["item_ids"], name: "index_accounting_records_on_item_ids", using: :gin
    t.index ["location_ids"], name: "index_accounting_records_on_location_ids", using: :gin
    t.index ["role"], name: "index_accounting_records_on_role"
    t.index ["txn_date"], name: "index_accounting_records_on_txn_date"
  end

  create_table "accounting_reminders", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "rule_id", null: false
    t.uuid "person_id", null: false
    t.uuid "recipient_id", null: false
    t.string "milestone_key", null: false
    t.datetime "sent_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["person_id"], name: "index_accounting_reminders_on_person_id"
    t.index ["recipient_id", "sent_at"], name: "index_accounting_reminders_on_recipient_id_and_sent_at"
    t.index ["rule_id", "person_id", "recipient_id", "milestone_key"], name: "index_accounting_reminders_on_rule_person_recipient_milestone"
  end

  create_table "accounting_rule_actions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "rule_id", null: false
    t.string "action", null: false
    t.jsonb "condition", default: {}, null: false
    t.uuid "badge_id"
    t.uuid "person_field_id"
    t.string "write"
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["badge_id"], name: "index_accounting_rule_actions_on_badge_id"
    t.index ["person_field_id"], name: "index_accounting_rule_actions_on_person_field_id"
    t.index ["rule_id"], name: "index_accounting_rule_actions_on_rule_id"
  end

  create_table "accounting_rule_badge_grants", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "rule_id", null: false
    t.uuid "badge_id", null: false
    t.boolean "amounts", default: false, null: false
    t.boolean "bill", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["badge_id"], name: "index_accounting_rule_badge_grants_on_badge_id"
    t.index ["rule_id", "badge_id"], name: "index_accounting_rule_badge_grants_on_rule_id_and_badge_id", unique: true
  end

  create_table "accounting_rule_milestones", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "rule_id", null: false
    t.string "name", null: false
    t.date "due_on", null: false
    t.bigint "balance_at_most_cents"
    t.integer "balance_at_most_percent"
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["rule_id"], name: "index_accounting_rule_milestones_on_rule_id"
  end

  create_table "accounting_rule_results", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "rule_id", null: false
    t.uuid "person_id", null: false
    t.string "value", null: false
    t.bigint "amount_cents"
    t.jsonb "details", default: {}, null: false
    t.datetime "evaluated_at", null: false
    t.datetime "changed_at", null: false
    t.uuid "badge_assignment_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["badge_assignment_id"], name: "index_accounting_rule_results_on_badge_assignment_id"
    t.index ["person_id"], name: "index_accounting_rule_results_on_person_id"
    t.index ["rule_id", "person_id"], name: "index_accounting_rule_results_on_rule_id_and_person_id", unique: true
    t.index ["rule_id", "value"], name: "index_accounting_rule_results_on_rule_id_and_value"
  end

  create_table "accounting_rules", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "gateway_id", null: false
    t.string "name", null: false
    t.string "key", null: false
    t.text "description"
    t.string "kind", null: false
    t.jsonb "filters", default: {}, null: false
    t.jsonb "settings", default: {}, null: false
    t.text "code"
    t.uuid "team_id"
    t.integer "read_permission", default: 0, null: false
    t.integer "amount_permission", default: 0, null: false
    t.boolean "enabled", default: true, null: false
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["gateway_id"], name: "index_accounting_rules_on_gateway_id"
    t.index ["key"], name: "index_accounting_rules_on_key", unique: true
    t.index ["team_id"], name: "index_accounting_rules_on_team_id"
  end

  create_table "accounting_uploads", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "gateway_id", null: false
    t.uuid "created_by_id"
    t.string "filename"
    t.text "content", null: false
    t.jsonb "parsed_records", default: {}, null: false
    t.jsonb "row_errors", default: [], null: false
    t.integer "row_count", default: 0, null: false
    t.string "status", default: "previewed", null: false
    t.uuid "applied_by_id"
    t.datetime "applied_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["applied_by_id"], name: "index_accounting_uploads_on_applied_by_id"
    t.index ["created_by_id"], name: "index_accounting_uploads_on_created_by_id"
    t.index ["gateway_id"], name: "index_accounting_uploads_on_gateway_id"
  end

  create_table "accounts", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "name"
    t.uuid "team_id"
    t.datetime "updated_at", null: false
    t.index ["team_id"], name: "index_accounts_on_team_id"
  end

  create_table "action_mailbox_inbound_emails", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "message_checksum", null: false
    t.string "message_id", null: false
    t.integer "status", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["message_id", "message_checksum"], name: "index_action_mailbox_inbound_emails_uniqueness", unique: true
  end

  create_table "action_text_rich_texts", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "body"
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.uuid "record_id", null: false
    t.string "record_type", null: false
    t.datetime "updated_at", null: false
    t.index ["record_type", "record_id", "name"], name: "index_action_text_rich_texts_uniqueness", unique: true
  end

  create_table "active_storage_attachments", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "blob_id", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.uuid "record_id", null: false
    t.string "record_type", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.string "content_type"
    t.datetime "created_at", null: false
    t.string "filename", null: false
    t.string "key", null: false
    t.text "metadata"
    t.string "service_name", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
    t.index ["blob_id"], name: "index_active_storage_variant_records_on_blob_id"
  end

  create_table "announcements", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "content"
    t.datetime "created_at", null: false
    t.datetime "end_time"
    t.datetime "start_time"
    t.uuid "team_id"
    t.string "title"
    t.datetime "updated_at", null: false
    t.datetime "archived_at"
    t.index ["team_id"], name: "index_announcements_on_team_id"
  end

  create_table "approval_step_approvers", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "approval_step_id", null: false
    t.uuid "badge_id"
    t.uuid "team_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "kind", default: "badge", null: false
    t.uuid "manager_team_id"
    t.index ["approval_step_id", "kind", "badge_id", "manager_team_id", "team_id"], name: "index_approval_step_approvers_uniqueness", unique: true, nulls_not_distinct: true
    t.index ["approval_step_id"], name: "index_approval_step_approvers_on_approval_step_id"
    t.index ["badge_id"], name: "index_approval_step_approvers_on_badge_id"
    t.index ["manager_team_id"], name: "index_approval_step_approvers_on_manager_team_id"
    t.index ["team_id"], name: "index_approval_step_approvers_on_team_id"
  end

  create_table "approval_steps", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.string "plural"
    t.string "key"
    t.integer "position", default: 0, null: false
    t.boolean "active", default: true, null: false
    t.integer "minimum_cents", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "lower((name)::text)", name: "index_approval_steps_on_lower_name", unique: true
    t.index ["key"], name: "index_approval_steps_on_key", unique: true
  end

  create_table "badge_assignments", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "badge_id", null: false
    t.datetime "created_at", null: false
    t.uuid "person_id", null: false
    t.datetime "updated_at", null: false
    t.index ["badge_id", "person_id"], name: "index_badge_assignments_on_badge_id_and_person_id", unique: true
    t.index ["badge_id"], name: "index_badge_assignments_on_badge_id"
    t.index ["person_id"], name: "index_badge_assignments_on_person_id"
  end

  create_table "badge_types", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "name"
    t.datetime "updated_at", null: false
  end

  create_table "badges", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "badge_type_id", null: false
    t.string "color"
    t.datetime "created_at", null: false
    t.text "description"
    t.string "name"
    t.integer "permission", default: 0
    t.string "short"
    t.uuid "team_id"
    t.datetime "updated_at", null: false
    t.index ["badge_type_id"], name: "index_badges_on_badge_type_id"
    t.index ["team_id"], name: "index_badges_on_team_id"
  end

  create_table "budget_periods", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "ends_at"
    t.string "name"
    t.datetime "starts_at"
    t.uuid "team_id", null: false
    t.datetime "updated_at", null: false
    t.index ["team_id"], name: "index_budget_periods_on_team_id"
  end

  create_table "budget_taggings", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "budget_id", null: false
    t.datetime "created_at", null: false
    t.uuid "ledger_tag_id", null: false
    t.datetime "updated_at", null: false
    t.index ["budget_id"], name: "index_budget_taggings_on_budget_id"
    t.index ["ledger_tag_id"], name: "index_budget_taggings_on_ledger_tag_id"
  end

  create_table "budgets", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.integer "amount_cents"
    t.uuid "budget_period_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["budget_period_id"], name: "index_budgets_on_budget_period_id"
  end

  create_table "calendar_notes", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "description"
    t.datetime "end_time"
    t.string "name"
    t.uuid "noteable_id"
    t.string "noteable_type"
    t.datetime "start_time"
    t.datetime "updated_at", null: false
    t.index ["noteable_type", "noteable_id"], name: "index_calendar_notes_on_noteable"
  end

  create_table "checkin_field_responses", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "checkin_field_id", null: false
    t.uuid "checkin_id", null: false
    t.datetime "created_at", null: false
    t.string "response"
    t.datetime "updated_at", null: false
    t.index ["checkin_field_id"], name: "index_checkin_field_responses_on_checkin_field_id"
    t.index ["checkin_id"], name: "index_checkin_field_responses_on_checkin_id"
  end

  create_table "checkin_fields", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "event_type_id", null: false
    t.string "name"
    t.integer "permission", default: 0, null: false
    t.datetime "updated_at", null: false
    t.uuid "person_field_id"
    t.integer "read_permission", default: 7, null: false
    t.index ["event_type_id"], name: "index_checkin_fields_on_event_type_id"
    t.index ["person_field_id"], name: "index_checkin_fields_on_person_field_id"
  end

  create_table "checkins", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "event_id", null: false
    t.string "notes"
    t.uuid "person_id", null: false
    t.datetime "updated_at", null: false
    t.index ["event_id", "person_id"], name: "index_checkins_on_event_id_and_person_id", unique: true
    t.index ["event_id"], name: "index_checkins_on_event_id"
    t.index ["person_id"], name: "index_checkins_on_person_id"
  end

  create_table "checklist_attestations", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "person_id", null: false
    t.string "key", null: false
    t.string "statement", null: false
    t.datetime "attested_at", null: false
    t.uuid "attested_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "attested_as"
    t.index ["attested_by_id"], name: "index_checklist_attestations_on_attested_by_id"
    t.index ["person_id", "key", "attested_at"], name: "idx_on_person_id_key_attested_at_7a011ce05e"
    t.index ["person_id"], name: "index_checklist_attestations_on_person_id"
  end

  create_table "checklist_excuses", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "item_id", null: false
    t.uuid "person_id", null: false
    t.uuid "event_id"
    t.text "reason", null: false
    t.date "expires_on"
    t.uuid "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_checklist_excuses_on_created_by_id"
    t.index ["event_id"], name: "index_checklist_excuses_on_event_id"
    t.index ["item_id"], name: "index_checklist_excuses_on_item_id"
    t.index ["person_id"], name: "index_checklist_excuses_on_person_id"
  end

  create_table "checklist_grants", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "checklist_id", null: false
    t.uuid "badge_id"
    t.uuid "team_id"
    t.uuid "item_ids", default: [], null: false, array: true
    t.integer "access", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "created_by_id"
    t.boolean "overall", default: true, null: false
    t.index ["badge_id"], name: "index_checklist_grants_on_badge_id"
    t.index ["checklist_id"], name: "index_checklist_grants_on_checklist_id"
    t.index ["created_by_id"], name: "index_checklist_grants_on_created_by_id"
    t.index ["team_id"], name: "index_checklist_grants_on_team_id"
  end

  create_table "checklist_items", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "checklist_id", null: false
    t.uuid "parent_id"
    t.string "kind", null: false
    t.jsonb "config", default: {}, null: false
    t.string "label", null: false
    t.integer "position", default: 0, null: false
    t.boolean "counts", default: true, null: false
    t.date "starts_on"
    t.integer "starts_within_amount"
    t.string "starts_within_unit"
    t.date "ends_on"
    t.date "due_on"
    t.string "read_level"
    t.string "exempt_label"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "commitment_id"
    t.boolean "wrapped", default: false, null: false
    t.boolean "show_on_kiosk", default: false, null: false
    t.string "met_word"
    t.string "pending_word"
    t.string "not_met_word"
    t.string "email_level"
    t.index ["checklist_id"], name: "index_checklist_items_on_checklist_id"
    t.index ["commitment_id"], name: "index_checklist_items_on_commitment_id", unique: true
    t.index ["kind"], name: "index_checklist_items_on_kind"
    t.index ["parent_id"], name: "index_checklist_items_on_parent_id"
  end

  create_table "checklist_lists", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "checklist_id", null: false
    t.datetime "recorded_at", null: false
    t.uuid "recorded_by_id"
    t.string "note"
    t.jsonb "rows", default: [], null: false
    t.jsonb "configuration", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["checklist_id"], name: "index_checklist_lists_on_checklist_id"
    t.index ["recorded_by_id"], name: "index_checklist_lists_on_recorded_by_id"
  end

  create_table "checklist_organizers", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "checklist_id", null: false
    t.uuid "person_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["checklist_id", "person_id"], name: "index_checklist_organizers_on_checklist_id_and_person_id", unique: true
    t.index ["checklist_id"], name: "index_checklist_organizers_on_checklist_id"
    t.index ["person_id"], name: "index_checklist_organizers_on_person_id"
  end

  create_table "checklist_refreshes", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "checklist_id", null: false
    t.uuid "person_id"
    t.datetime "created_at", null: false
    t.index ["checklist_id", "person_id"], name: "index_checklist_refreshes_on_checklist_id_and_person_id", unique: true, nulls_not_distinct: true
  end

  create_table "checklist_reminders", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "checklist_id", null: false
    t.uuid "sent_by_id"
    t.datetime "sent_at", null: false
    t.integer "recipient_count", default: 0, null: false
    t.integer "guardian_count", default: 0, null: false
    t.boolean "scheduled", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["checklist_id", "sent_at"], name: "index_checklist_reminders_on_checklist_id_and_sent_at"
    t.index ["sent_by_id"], name: "index_checklist_reminders_on_sent_by_id"
  end

  create_table "checklist_results", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "checklist_id", null: false
    t.uuid "item_id"
    t.uuid "person_id", null: false
    t.integer "status", null: false
    t.string "label"
    t.string "summary"
    t.text "detail"
    t.jsonb "measures", default: {}, null: false
    t.jsonb "fix"
    t.jsonb "excuse"
    t.integer "previous_status"
    t.datetime "changed_at"
    t.datetime "computed_at", null: false
    t.boolean "stale", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["checklist_id", "item_id", "person_id"], name: "index_checklist_results_on_checklist_item_person", unique: true, nulls_not_distinct: true
    t.index ["checklist_id", "item_id", "status"], name: "index_checklist_results_on_checklist_item_status"
    t.index ["item_id"], name: "index_checklist_results_on_item_id"
    t.index ["person_id"], name: "index_checklist_results_on_person_id"
  end

  create_table "checklist_rules", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "checklist_id", null: false
    t.uuid "item_id"
    t.integer "effect", default: 0, null: false
    t.integer "target_type", default: 0, null: false
    t.uuid "team_id"
    t.uuid "badge_id"
    t.uuid "person_id"
    t.boolean "include_managers", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["badge_id"], name: "index_checklist_rules_on_badge_id"
    t.index ["checklist_id"], name: "index_checklist_rules_on_checklist_id"
    t.index ["item_id"], name: "index_checklist_rules_on_item_id"
    t.index ["person_id"], name: "index_checklist_rules_on_person_id"
    t.index ["team_id"], name: "index_checklist_rules_on_team_id"
  end

  create_table "checklists", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "team_id", null: false
    t.string "title", null: false
    t.text "description"
    t.date "starts_on"
    t.integer "starts_within_amount"
    t.string "starts_within_unit"
    t.date "ends_on"
    t.integer "status", default: 0, null: false
    t.string "read_level", default: "family", null: false
    t.datetime "next_refresh_at"
    t.datetime "computed_at"
    t.uuid "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "met_word"
    t.string "pending_word"
    t.string "not_met_word"
    t.string "exempt_word"
    t.string "email_level", default: "everything", null: false
    t.boolean "reminders_scheduled", default: false, null: false
    t.integer "reminder_every_days"
    t.integer "reminder_days_before_end"
    t.boolean "reminder_guardians", default: false, null: false
    t.boolean "reminder_via_digest", default: false, null: false
    t.index ["created_by_id"], name: "index_checklists_on_created_by_id"
    t.index ["status", "next_refresh_at"], name: "index_checklists_on_status_and_next_refresh_at"
    t.index ["team_id"], name: "index_checklists_on_team_id"
  end

  create_table "commitment_adjustments", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "commitment_id", null: false
    t.uuid "person_id", null: false
    t.integer "credits", null: false
    t.text "reason", null: false
    t.uuid "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["commitment_id"], name: "index_commitment_adjustments_on_commitment_id"
    t.index ["created_by_id"], name: "index_commitment_adjustments_on_created_by_id"
    t.index ["person_id"], name: "index_commitment_adjustments_on_person_id"
  end

  create_table "commitment_organizers", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "commitment_id", null: false
    t.uuid "person_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["commitment_id", "person_id"], name: "index_commitment_organizers_on_commitment_id_and_person_id", unique: true
    t.index ["person_id"], name: "index_commitment_organizers_on_person_id"
  end

  create_table "commitment_sources", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "commitment_id", null: false
    t.string "kind", null: false
    t.string "subject_type"
    t.uuid "subject_id"
    t.integer "per", default: 1, null: false
    t.integer "credits", default: 1, null: false
    t.integer "max_credits"
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["commitment_id"], name: "index_commitment_sources_on_commitment_id"
    t.index ["subject_type", "subject_id"], name: "index_commitment_sources_on_subject"
  end

  create_table "commitments", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "team_id", null: false
    t.string "title", null: false
    t.text "description"
    t.uuid "owing_team_id", null: false
    t.uuid "owing_badge_id"
    t.integer "base_amount", default: 1, null: false
    t.string "unit", default: "", null: false
    t.integer "counts_when", default: 0, null: false
    t.date "starts_on", null: false
    t.date "ends_on", null: false
    t.uuid "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "exempt_badge_id"
    t.uuid "group_relationship_type_id"
    t.integer "additional_amount", default: 0, null: false
    t.index ["created_by_id"], name: "index_commitments_on_created_by_id"
    t.index ["exempt_badge_id"], name: "index_commitments_on_exempt_badge_id"
    t.index ["group_relationship_type_id"], name: "index_commitments_on_group_relationship_type_id"
    t.index ["owing_badge_id"], name: "index_commitments_on_owing_badge_id"
    t.index ["owing_team_id"], name: "index_commitments_on_owing_team_id"
    t.index ["team_id"], name: "index_commitments_on_team_id"
  end

  create_table "delivery_problem_kinds", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.string "plural"
    t.string "key"
    t.integer "position", default: 0, null: false
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "lower((name)::text)", name: "index_delivery_problem_kinds_on_lower_name", unique: true
    t.index ["key"], name: "index_delivery_problem_kinds_on_key", unique: true
  end

  create_table "digest_deliveries", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "person_id", null: false
    t.date "delivered_on", null: false
    t.boolean "sent", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["delivered_on"], name: "index_digest_deliveries_on_delivered_on"
    t.index ["person_id", "delivered_on"], name: "index_digest_deliveries_on_person_id_and_delivered_on", unique: true
  end

  create_table "event_types", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "name"
    t.datetime "updated_at", null: false
    t.boolean "starts_locked", default: false, null: false
  end

  create_table "events", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.integer "checkin_limit"
    t.datetime "created_at", null: false
    t.text "description"
    t.datetime "end_time"
    t.uuid "event_type_id", null: false
    t.string "location"
    t.boolean "locked"
    t.string "name"
    t.datetime "start_time"
    t.uuid "team_id"
    t.uuid "time_clock_period_id"
    t.datetime "updated_at", null: false
    t.string "time_kind", default: "timed", null: false
    t.datetime "archived_at"
    t.index ["event_type_id"], name: "index_events_on_event_type_id"
    t.index ["team_id"], name: "index_events_on_team_id"
    t.index ["time_clock_period_id"], name: "index_events_on_time_clock_period_id"
  end

  create_table "form_audience_rules", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "form_id", null: false
    t.integer "effect", default: 0, null: false
    t.integer "target_type", default: 0, null: false
    t.uuid "team_id"
    t.uuid "badge_id"
    t.uuid "person_id"
    t.boolean "include_managers", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "checklist_id"
    t.integer "checklist_match", default: 0, null: false
    t.index ["badge_id"], name: "index_form_audience_rules_on_badge_id"
    t.index ["checklist_id"], name: "index_form_audience_rules_on_checklist_id"
    t.index ["form_id", "effect", "target_type", "team_id", "badge_id", "person_id", "checklist_id", "checklist_match"], name: "index_form_audience_rules_uniqueness", unique: true, nulls_not_distinct: true
    t.index ["form_id"], name: "index_form_audience_rules_on_form_id"
    t.index ["person_id"], name: "index_form_audience_rules_on_person_id"
    t.index ["team_id"], name: "index_form_audience_rules_on_team_id"
  end

  create_table "form_badge_grants", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "form_id", null: false
    t.uuid "badge_id", null: false
    t.integer "access", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["badge_id"], name: "index_form_badge_grants_on_badge_id"
    t.index ["form_id", "badge_id"], name: "index_form_badge_grants_on_form_id_and_badge_id", unique: true
    t.index ["form_id"], name: "index_form_badge_grants_on_form_id"
  end

  create_table "form_questions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "form_id", null: false
    t.integer "position", default: 0, null: false
    t.integer "kind", default: 0, null: false
    t.string "label"
    t.text "body"
    t.string "key", null: false
    t.integer "data_type", default: 0, null: false
    t.jsonb "options", default: {}, null: false
    t.uuid "person_field_id"
    t.integer "profile_mode"
    t.boolean "required", default: false, null: false
    t.integer "read_permission"
    t.integer "write_permission"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "signer"
    t.uuid "event_id"
    t.index ["event_id"], name: "index_form_questions_on_event_id"
    t.index ["form_id", "key"], name: "index_form_questions_on_form_id_and_key", unique: true
    t.index ["form_id"], name: "index_form_questions_on_form_id"
    t.index ["person_field_id"], name: "index_form_questions_on_person_field_id"
  end

  create_table "form_reminders", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "form_id", null: false
    t.uuid "sent_by_id"
    t.datetime "sent_at", null: false
    t.integer "recipient_count", default: 0, null: false
    t.jsonb "filter", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "guardian_count"
    t.boolean "guardians_included"
    t.index ["form_id"], name: "index_form_reminders_on_form_id"
    t.index ["sent_by_id"], name: "index_form_reminders_on_sent_by_id"
  end

  create_table "form_responses", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "form_id", null: false
    t.uuid "subject_id", null: false
    t.uuid "active_submission_id"
    t.integer "status", default: 0, null: false
    t.boolean "update_in_progress", default: false, null: false
    t.datetime "last_reminded_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["active_submission_id"], name: "index_form_responses_on_active_submission_id"
    t.index ["form_id", "subject_id"], name: "index_form_responses_on_form_id_and_subject_id", unique: true
    t.index ["form_id"], name: "index_form_responses_on_form_id"
    t.index ["subject_id"], name: "index_form_responses_on_subject_id"
  end

  create_table "form_signatures", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "form_submission_id", null: false
    t.uuid "form_question_id", null: false
    t.uuid "signer_id", null: false
    t.integer "signer_role", null: false
    t.string "typed_name", null: false
    t.datetime "signed_at", null: false
    t.string "content_digest", null: false
    t.string "ip_address"
    t.string "user_agent"
    t.datetime "revoked_at"
    t.uuid "revoked_by_id"
    t.string "revoked_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["form_question_id"], name: "index_form_signatures_on_form_question_id"
    t.index ["form_submission_id", "form_question_id"], name: "index_form_signatures_one_standing", unique: true, where: "(revoked_at IS NULL)"
    t.index ["form_submission_id"], name: "index_form_signatures_on_form_submission_id"
    t.index ["revoked_by_id"], name: "index_form_signatures_on_revoked_by_id"
    t.index ["signer_id"], name: "index_form_signatures_on_signer_id"
  end

  create_table "form_submissions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "form_response_id", null: false
    t.integer "number", null: false
    t.integer "status", default: 0, null: false
    t.jsonb "answers", default: {}, null: false
    t.integer "form_version", null: false
    t.uuid "based_on_id"
    t.uuid "created_by_id"
    t.uuid "submitted_by_id"
    t.datetime "submitted_at"
    t.datetime "activated_at"
    t.boolean "entered_late", default: false, null: false
    t.jsonb "profile_skipped", default: [], null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "content", default: {}, null: false
    t.index ["answers"], name: "index_form_submissions_on_answers", using: :gin
    t.index ["based_on_id"], name: "index_form_submissions_on_based_on_id"
    t.index ["created_by_id"], name: "index_form_submissions_on_created_by_id"
    t.index ["form_response_id", "number"], name: "index_form_submissions_on_form_response_id_and_number", unique: true
    t.index ["form_response_id"], name: "index_form_submissions_on_form_response_id"
    t.index ["form_response_id"], name: "index_form_submissions_one_active", unique: true, where: "(status = 2)"
    t.index ["form_response_id"], name: "index_form_submissions_one_open", unique: true, where: "(status = ANY (ARRAY[0, 1]))"
    t.index ["submitted_by_id"], name: "index_form_submissions_on_submitted_by_id"
  end

  create_table "forms", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "title", null: false
    t.string "key", null: false
    t.text "description"
    t.uuid "team_id", null: false
    t.uuid "audience_badge_id"
    t.integer "respond_permission", default: 5, null: false
    t.integer "read_permission", default: 5, null: false
    t.integer "status", default: 0, null: false
    t.datetime "opens_at"
    t.datetime "closes_at"
    t.boolean "allow_updates", default: true, null: false
    t.integer "late_entry", default: 1, null: false
    t.integer "content_version", default: 1, null: false
    t.uuid "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "completion_badge_id"
    t.boolean "reconfirm_on_profile_change", default: false, null: false
    t.integer "published_version", default: 1, null: false
    t.integer "reconfirm_from_version", default: 1, null: false
    t.uuid "event_id"
    t.integer "totals_visibility", default: 0, null: false
    t.boolean "leader_todo", default: false, null: false
    t.text "reminder_message"
    t.text "guardian_reminder_message"
    t.date "expires_on"
    t.integer "valid_for_months"
    t.integer "auto_reminder_days", default: 0, null: false
    t.datetime "auto_reminded_at"
    t.index ["audience_badge_id"], name: "index_forms_on_audience_badge_id"
    t.index ["completion_badge_id"], name: "index_forms_on_completion_badge_id"
    t.index ["created_by_id"], name: "index_forms_on_created_by_id"
    t.index ["event_id"], name: "index_forms_on_event_id"
    t.index ["key"], name: "index_forms_on_key", unique: true
    t.index ["status"], name: "index_forms_on_status"
    t.index ["team_id"], name: "index_forms_on_team_id"
  end

  create_table "funding_sources", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "team_id", null: false
    t.string "name", null: false
    t.integer "kind", default: 0, null: false
    t.integer "amount_cents"
    t.date "starts_on"
    t.date "ends_on"
    t.text "restriction"
    t.string "giver"
    t.string "reference"
    t.date "report_due_on"
    t.integer "spent_outside_cents", default: 0, null: false
    t.date "spent_outside_as_of"
    t.uuid "budget_id"
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["budget_id"], name: "index_funding_sources_on_budget_id"
    t.index ["team_id"], name: "index_funding_sources_on_team_id"
  end

  create_table "gateways", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.jsonb "configuration"
    t.datetime "created_at", null: false
    t.string "name"
    t.string "type"
    t.datetime "updated_at", null: false
    t.text "secrets"
  end

  create_table "hooks", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "code"
    t.datetime "created_at", null: false
    t.string "event"
    t.string "name"
    t.datetime "updated_at", null: false
  end

  create_table "housekeeping_preferences", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "person_id", null: false
    t.string "list_key", null: false
    t.string "view", default: "current", null: false
    t.jsonb "older"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["person_id", "list_key"], name: "index_housekeeping_preferences_on_person_id_and_list_key", unique: true
  end

  create_table "housekeeping_purges", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "key", null: false
    t.date "cutoff_on", null: false
    t.integer "count", default: 0, null: false
    t.uuid "person_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["person_id"], name: "index_housekeeping_purges_on_person_id"
  end

  create_table "intake_entries", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "registration_id", null: false
    t.integer "source", default: 0, null: false
    t.text "email"
    t.string "first_name"
    t.string "last_name"
    t.text "facts"
    t.string "token_digest"
    t.datetime "expires_at"
    t.datetime "verified_at"
    t.uuid "person_id"
    t.string "created_ip_prefix"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["person_id"], name: "index_intake_entries_on_person_id"
    t.index ["registration_id", "verified_at"], name: "index_intake_entries_on_registration_id_and_verified_at"
    t.index ["registration_id"], name: "index_intake_entries_on_registration_id"
    t.index ["token_digest"], name: "index_intake_entries_on_token_digest", unique: true
  end

  create_table "intake_household_members", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "entry_id", null: false
    t.uuid "person_id"
    t.integer "role", default: 0, null: false
    t.text "facts"
    t.datetime "guardian_confirmed_at"
    t.string "token_digest"
    t.datetime "token_expires_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["entry_id"], name: "index_intake_household_members_on_entry_id"
    t.index ["person_id"], name: "index_intake_household_members_on_person_id"
    t.index ["token_digest"], name: "index_intake_household_members_on_token_digest", unique: true
  end

  create_table "intake_registration_badges", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "registration_id", null: false
    t.uuid "badge_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["badge_id"], name: "index_intake_registration_badges_on_badge_id"
    t.index ["registration_id", "badge_id"], name: "index_intake_registration_badges_unique", unique: true
    t.index ["registration_id"], name: "index_intake_registration_badges_on_registration_id"
  end

  create_table "intake_registration_teams", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "registration_id", null: false
    t.uuid "team_id", null: false
    t.integer "kind", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["registration_id", "team_id", "kind"], name: "index_intake_registration_teams_unique", unique: true
    t.index ["registration_id"], name: "index_intake_registration_teams_on_registration_id"
    t.index ["team_id"], name: "index_intake_registration_teams_on_team_id"
  end

  create_table "intake_registrations", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "team_id", null: false
    t.string "title", null: false
    t.string "slug", null: false
    t.text "description"
    t.datetime "opens_at", null: false
    t.datetime "closes_at"
    t.boolean "self_service", default: true, null: false
    t.boolean "kiosk", default: false, null: false
    t.uuid "checklist_id"
    t.boolean "gate_approval", default: false, null: false
    t.boolean "pick_one_required", default: false, null: false
    t.uuid "guardian_relationship_type_id"
    t.uuid "successor_id"
    t.uuid "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "kiosk_field_ids", default: [], null: false, array: true
    t.index ["checklist_id"], name: "index_intake_registrations_on_checklist_id"
    t.index ["created_by_id"], name: "index_intake_registrations_on_created_by_id"
    t.index ["guardian_relationship_type_id"], name: "index_intake_registrations_on_guardian_relationship_type_id"
    t.index ["slug"], name: "index_intake_registrations_on_slug", unique: true
    t.index ["successor_id"], name: "index_intake_registrations_on_successor_id"
    t.index ["team_id"], name: "index_intake_registrations_on_team_id"
  end

  create_table "item_reading_types", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "item_id", null: false
    t.uuid "reading_type_id", null: false
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["item_id", "reading_type_id"], name: "index_item_reading_types_on_item_id_and_reading_type_id", unique: true
    t.index ["reading_type_id"], name: "index_item_reading_types_on_reading_type_id"
  end

  create_table "item_sources", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "item_id", null: false
    t.string "vendor_name", null: false
    t.string "vendor_part_number"
    t.string "url"
    t.boolean "preferred", default: false, null: false
    t.text "note"
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "vendor_id"
    t.index ["item_id"], name: "index_item_sources_on_item_id"
    t.index ["vendor_id"], name: "index_item_sources_on_vendor_id"
  end

  create_table "item_unit_events", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "item_unit_id", null: false
    t.string "action", null: false
    t.uuid "from_location_id"
    t.uuid "to_location_id"
    t.uuid "from_unit_id"
    t.uuid "to_unit_id"
    t.uuid "via_unit_id"
    t.jsonb "readings", default: {}, null: false
    t.boolean "confirmed", default: false, null: false
    t.uuid "person_id"
    t.uuid "recorded_by_id"
    t.uuid "reverses_id"
    t.text "note"
    t.datetime "created_at", null: false
    t.uuid "condition_before_id"
    t.uuid "condition_after_id"
    t.index ["action", "created_at"], name: "index_item_unit_events_on_action_and_created_at"
    t.index ["condition_after_id"], name: "index_item_unit_events_on_condition_after_id"
    t.index ["condition_before_id"], name: "index_item_unit_events_on_condition_before_id"
    t.index ["from_location_id"], name: "index_item_unit_events_on_from_location_id"
    t.index ["from_unit_id"], name: "index_item_unit_events_on_from_unit_id"
    t.index ["item_unit_id", "created_at"], name: "index_item_unit_events_on_item_unit_id_and_created_at"
    t.index ["person_id"], name: "index_item_unit_events_on_person_id"
    t.index ["recorded_by_id"], name: "index_item_unit_events_on_recorded_by_id"
    t.index ["reverses_id"], name: "index_item_unit_events_on_reverses_id", unique: true
    t.index ["to_location_id"], name: "index_item_unit_events_on_to_location_id"
    t.index ["to_unit_id"], name: "index_item_unit_events_on_to_unit_id"
    t.index ["via_unit_id"], name: "index_item_unit_events_on_via_unit_id"
  end

  create_table "item_units", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "item_id", null: false
    t.string "code"
    t.string "serial_number"
    t.string "name"
    t.uuid "location_id", null: false
    t.uuid "installed_in_id"
    t.text "condition_note"
    t.date "in_service_on"
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "unit_condition_id", null: false
    t.index ["code"], name: "index_item_units_on_code"
    t.index ["installed_in_id"], name: "index_item_units_on_installed_in_id"
    t.index ["item_id"], name: "index_item_units_on_item_id"
    t.index ["location_id"], name: "index_item_units_on_location_id"
    t.index ["unit_condition_id"], name: "index_item_units_on_unit_condition_id"
  end

  create_table "items", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "team_id", null: false
    t.string "name", null: false
    t.text "description"
    t.string "category"
    t.string "manufacturer"
    t.string "manufacturer_part_number"
    t.boolean "tracked", default: false, null: false
    t.uuid "home_location_id"
    t.integer "reorder_point"
    t.integer "reorder_quantity"
    t.string "url"
    t.text "note"
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "stock_unit_id", null: false
    t.index ["home_location_id"], name: "index_items_on_home_location_id"
    t.index ["manufacturer_part_number"], name: "index_items_on_manufacturer_part_number"
    t.index ["stock_unit_id"], name: "index_items_on_stock_unit_id"
    t.index ["team_id", "active"], name: "index_items_on_team_id_and_active"
  end

  create_table "kiosk_devices", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.string "secret_digest"
    t.string "pairing_code_digest"
    t.datetime "pairing_expires_at"
    t.datetime "last_seen_at"
    t.datetime "revoked_at"
    t.uuid "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_kiosk_devices_on_created_by_id"
    t.index ["pairing_code_digest"], name: "index_kiosk_devices_on_pairing_code_digest", unique: true
  end

  create_table "ledger_entries", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.integer "amount_cents", default: 0
    t.boolean "approved"
    t.datetime "created_at", null: false
    t.uuid "created_by_id", null: false
    t.string "created_by_type", null: false
    t.boolean "failed", default: false
    t.boolean "finalized", default: true
    t.uuid "ledger_id", null: false
    t.jsonb "metadata"
    t.uuid "parent_id"
    t.string "remark"
    t.boolean "transfer_mirror", default: false
    t.datetime "updated_at", null: false
    t.index ["created_by_type", "created_by_id"], name: "index_ledger_entries_on_created_by"
    t.index ["ledger_id"], name: "index_ledger_entries_on_ledger_id"
    t.index ["parent_id"], name: "index_ledger_entries_on_parent_id"
  end

  create_table "ledger_entry_linkings", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "ledger_entry_id", null: false
    t.uuid "ledger_entry_link_id", null: false
    t.datetime "updated_at", null: false
    t.index ["ledger_entry_id"], name: "index_ledger_entry_linkings_on_ledger_entry_id"
    t.index ["ledger_entry_link_id"], name: "index_ledger_entry_linkings_on_ledger_entry_link_id"
  end

  create_table "ledger_entry_links", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "ledger_ownerships", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "ledger_id", null: false
    t.uuid "owner_id", null: false
    t.string "owner_type", null: false
    t.datetime "updated_at", null: false
    t.index ["ledger_id"], name: "index_ledger_ownerships_on_ledger_id"
    t.index ["owner_type", "owner_id"], name: "index_ledger_ownerships_on_owner"
  end

  create_table "ledger_taggings", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "ledger_entry_id", null: false
    t.uuid "ledger_tag_id", null: false
    t.datetime "updated_at", null: false
    t.index ["ledger_entry_id"], name: "index_ledger_taggings_on_ledger_entry_id"
    t.index ["ledger_tag_id"], name: "index_ledger_taggings_on_ledger_tag_id"
  end

  create_table "ledger_tags", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "color"
    t.datetime "created_at", null: false
    t.string "name"
    t.datetime "updated_at", null: false
  end

  create_table "ledgers", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.integer "balance_cents", default: 0
    t.datetime "created_at", null: false
    t.jsonb "metadata", default: {}, null: false
    t.string "name"
    t.uuid "team_id", null: false
    t.datetime "updated_at", null: false
    t.index ["team_id"], name: "index_ledgers_on_team_id"
  end

  create_table "lego_lottery_drawing_tickets", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "lego_lottery_drawing_id", null: false
    t.uuid "person_id", null: false
    t.jsonb "selections", default: {}, null: false
    t.datetime "updated_at", null: false
    t.integer "weight"
    t.index ["lego_lottery_drawing_id"], name: "index_lego_lottery_drawing_tickets_on_lego_lottery_drawing_id"
    t.index ["person_id"], name: "index_lego_lottery_drawing_tickets_on_person_id"
  end

  create_table "lego_lottery_drawings", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true
    t.datetime "created_at", null: false
    t.text "description"
    t.uuid "eligible_team_ids", default: [], array: true
    t.string "name"
    t.boolean "open", default: false
    t.uuid "target_team_ids", default: [], array: true
    t.datetime "updated_at", null: false
  end

  create_table "location_types", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.string "plural"
    t.string "key"
    t.integer "position", default: 0, null: false
    t.boolean "active", default: true, null: false
    t.boolean "holds_stock", default: true, null: false
    t.boolean "holds_installed_parts", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "lower((name)::text)", name: "index_location_types_on_lower_name", unique: true
    t.index ["key"], name: "index_location_types_on_key", unique: true
  end

  create_table "locations", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "team_id", null: false
    t.uuid "parent_id"
    t.string "name", null: false
    t.string "code"
    t.text "note"
    t.integer "position", default: 0, null: false
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "location_type_id", null: false
    t.index ["location_type_id"], name: "index_locations_on_location_type_id"
    t.index ["parent_id"], name: "index_locations_on_parent_id"
    t.index ["team_id", "active"], name: "index_locations_on_team_id_and_active"
    t.index ["team_id"], name: "index_locations_on_team_id"
  end

  create_table "mailbox_assignments", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "mailbox_id", null: false
    t.uuid "target_id", null: false
    t.string "target_type", null: false
    t.datetime "updated_at", null: false
    t.index ["mailbox_id"], name: "index_mailbox_assignments_on_mailbox_id"
    t.index ["target_type", "target_id"], name: "index_mailbox_assignments_on_target"
  end

  create_table "mailbox_messages", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "body"
    t.datetime "created_at", null: false
    t.string "from"
    t.uuid "mailbox_id", null: false
    t.string "subject"
    t.datetime "updated_at", null: false
    t.index ["mailbox_id"], name: "index_mailbox_messages_on_mailbox_id"
  end

  create_table "mailboxes", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "address"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "mcp_tool_calls", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "user_id", null: false
    t.uuid "oauth_application_id"
    t.string "tool", null: false
    t.jsonb "arguments", default: {}, null: false
    t.string "outcome", null: false
    t.string "error_message"
    t.string "changed_type"
    t.uuid "changed_id"
    t.integer "duration_ms"
    t.datetime "created_at", null: false
    t.jsonb "changed_records", default: [], null: false
    t.index ["created_at"], name: "index_mcp_tool_calls_on_created_at"
    t.index ["oauth_application_id"], name: "index_mcp_tool_calls_on_oauth_application_id"
    t.index ["user_id"], name: "index_mcp_tool_calls_on_user_id"
  end

  create_table "membership_applications", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "message"
    t.uuid "person_id", null: false
    t.datetime "reviewed_at"
    t.text "reviewer_notes"
    t.integer "status", default: 0, null: false
    t.uuid "team_id", null: false
    t.datetime "updated_at", null: false
    t.uuid "registration_id"
    t.integer "source", default: 0, null: false
    t.jsonb "intake_placement"
    t.index ["person_id", "team_id"], name: "index_membership_applications_on_person_id_and_team_id_pending", unique: true, where: "(status = 0)"
    t.index ["person_id"], name: "index_membership_applications_on_person_id"
    t.index ["registration_id"], name: "index_membership_applications_on_registration_id"
    t.index ["team_id"], name: "index_membership_applications_on_team_id"
  end

  create_table "memberships", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "inherited_id"
    t.boolean "manager", default: false
    t.uuid "person_id", null: false
    t.uuid "team_id", null: false
    t.datetime "updated_at", null: false
    t.index ["inherited_id"], name: "index_memberships_on_inherited_id"
    t.index ["person_id"], name: "index_memberships_on_person_id"
    t.index ["team_id", "person_id"], name: "index_memberships_on_team_id_and_person_id", unique: true
    t.index ["team_id"], name: "index_memberships_on_team_id"
  end

  create_table "menu_pins", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "user_id", null: false
    t.string "path_key", null: false
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id", "path_key"], name: "index_menu_pins_on_user_id_and_path_key", unique: true
  end

  create_table "notice_preferences", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "person_id", null: false
    t.string "key", null: false
    t.string "delivery", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["person_id", "key"], name: "index_notice_preferences_on_person_id_and_key", unique: true
  end

  create_table "oauth_access_grants", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "application_id", null: false
    t.datetime "created_at", null: false
    t.integer "expires_in", null: false
    t.text "redirect_uri", null: false
    t.uuid "resource_owner_id", null: false
    t.datetime "revoked_at"
    t.string "scopes", default: "", null: false
    t.string "token", null: false
    t.string "code_challenge"
    t.string "code_challenge_method"
    t.index ["application_id"], name: "index_oauth_access_grants_on_application_id"
    t.index ["resource_owner_id"], name: "index_oauth_access_grants_on_resource_owner_id"
    t.index ["token"], name: "index_oauth_access_grants_on_token", unique: true
  end

  create_table "oauth_access_tokens", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "application_id", null: false
    t.datetime "created_at", null: false
    t.integer "expires_in"
    t.string "previous_refresh_token", default: "", null: false
    t.string "refresh_token"
    t.uuid "resource_owner_id"
    t.datetime "revoked_at"
    t.string "scopes"
    t.string "token", null: false
    t.index ["application_id"], name: "index_oauth_access_tokens_on_application_id"
    t.index ["refresh_token"], name: "index_oauth_access_tokens_on_refresh_token", unique: true
    t.index ["resource_owner_id"], name: "index_oauth_access_tokens_on_resource_owner_id"
    t.index ["token"], name: "index_oauth_access_tokens_on_token", unique: true
  end

  create_table "oauth_applications", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "confidential", default: true, null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.text "redirect_uri", null: false
    t.string "scopes", default: "", null: false
    t.string "secret", null: false
    t.string "uid", null: false
    t.datetime "updated_at", null: false
    t.index ["uid"], name: "index_oauth_applications_on_uid", unique: true
  end

  create_table "operations", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "code"
    t.string "color"
    t.datetime "created_at", null: false
    t.string "icon"
    t.string "model"
    t.string "name"
    t.string "permission"
    t.string "scope"
    t.datetime "updated_at", null: false
    t.text "view"
  end

  create_table "order_approvals", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "order_request_id", null: false
    t.string "step_key", null: false
    t.uuid "approver_id", null: false
    t.integer "decision", null: false
    t.text "comment"
    t.datetime "cleared_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["approver_id"], name: "index_order_approvals_on_approver_id"
    t.index ["order_request_id"], name: "index_order_approvals_on_order_request_id"
  end

  create_table "order_deliveries", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "order_line_id", null: false
    t.integer "quantity", null: false
    t.uuid "received_by_id", null: false
    t.date "received_on", null: false
    t.text "note"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "delivery_problem_kind_id"
    t.index ["delivery_problem_kind_id"], name: "index_order_deliveries_on_delivery_problem_kind_id"
    t.index ["order_line_id"], name: "index_order_deliveries_on_order_line_id"
    t.index ["received_by_id"], name: "index_order_deliveries_on_received_by_id"
  end

  create_table "order_lines", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "order_request_id", null: false
    t.integer "position", default: 0, null: false
    t.text "description"
    t.string "manufacturer"
    t.string "manufacturer_part_number"
    t.uuid "vendor_id"
    t.string "other_vendor_name"
    t.string "other_vendor_reason"
    t.string "vendor_part_number"
    t.string "url"
    t.integer "quantity", default: 1, null: false
    t.string "unit"
    t.integer "units_per"
    t.integer "estimated_unit_price_cents"
    t.integer "actual_unit_price_cents"
    t.integer "status", default: 0, null: false
    t.uuid "purchase_id"
    t.uuid "funding_source_id"
    t.date "expected_on"
    t.string "item_type"
    t.uuid "item_id"
    t.text "note"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["funding_source_id"], name: "index_order_lines_on_funding_source_id"
    t.index ["item_type", "item_id"], name: "index_order_lines_on_item"
    t.index ["order_request_id"], name: "index_order_lines_on_order_request_id"
    t.index ["purchase_id"], name: "index_order_lines_on_purchase_id"
    t.index ["status"], name: "index_order_lines_on_status"
    t.index ["vendor_id"], name: "index_order_lines_on_vendor_id"
  end

  create_table "order_notice_marks", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "order_request_id", null: false
    t.string "kind", null: false
    t.string "detail"
    t.datetime "sent_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["order_request_id", "kind"], name: "index_order_notice_marks_on_order_request_id_and_kind", unique: true
    t.index ["order_request_id"], name: "index_order_notice_marks_on_order_request_id"
  end

  create_table "order_notice_preferences", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "person_id", null: false
    t.integer "buyer_notices", default: 0, null: false
    t.date "digest_sent_on"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["person_id"], name: "index_order_notice_preferences_on_person_id", unique: true
  end

  create_table "order_request_events", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "order_request_id", null: false
    t.uuid "order_line_id"
    t.uuid "actor_id"
    t.string "action", null: false
    t.string "step_key"
    t.jsonb "field_changes", default: {}, null: false
    t.text "comment"
    t.datetime "created_at", null: false
    t.index ["actor_id"], name: "index_order_request_events_on_actor_id"
    t.index ["order_line_id"], name: "index_order_request_events_on_order_line_id"
    t.index ["order_request_id", "created_at"], name: "index_order_request_events_on_order_request_id_and_created_at"
    t.index ["order_request_id"], name: "index_order_request_events_on_order_request_id"
  end

  create_table "order_request_watchers", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "order_request_id", null: false
    t.uuid "person_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["order_request_id", "person_id"], name: "index_order_request_watchers_on_order_request_id_and_person_id", unique: true
    t.index ["order_request_id"], name: "index_order_request_watchers_on_order_request_id"
    t.index ["person_id"], name: "index_order_request_watchers_on_person_id"
  end

  create_table "order_requests", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "team_id", null: false
    t.uuid "requested_by_id", null: false
    t.string "title"
    t.text "purpose"
    t.date "needed_by"
    t.integer "status", default: 0, null: false
    t.uuid "funding_source_id"
    t.integer "estimated_shipping_cents", default: 0, null: false
    t.integer "approved_total_cents"
    t.datetime "submitted_at"
    t.datetime "approved_at"
    t.datetime "closed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "asap", default: false, null: false
    t.index ["funding_source_id"], name: "index_order_requests_on_funding_source_id"
    t.index ["requested_by_id"], name: "index_order_requests_on_requested_by_id"
    t.index ["status"], name: "index_order_requests_on_status"
    t.index ["team_id"], name: "index_order_requests_on_team_id"
  end

  create_table "order_summary_sends", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "person_id", null: false
    t.date "sent_on", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["person_id"], name: "index_order_summary_sends_on_person_id", unique: true
  end

  create_table "pages", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "content"
    t.datetime "created_at", null: false
    t.boolean "dynamic", default: false
    t.string "editor", default: "admin"
    t.uuid "team_id"
    t.string "title"
    t.datetime "updated_at", null: false
    t.string "viewer", default: "user"
    t.boolean "show_in_menu", default: false, null: false
    t.index ["team_id"], name: "index_pages_on_team_id"
  end

  create_table "payment_methods", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.string "plural"
    t.string "key"
    t.integer "position", default: 0, null: false
    t.boolean "active", default: true, null: false
    t.boolean "reimburse", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "lower((name)::text)", name: "index_payment_methods_on_lower_name", unique: true
    t.index ["key"], name: "index_payment_methods_on_key", unique: true
  end

  create_table "people", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "address"
    t.text "bio"
    t.date "birthday"
    t.datetime "created_at", null: false
    t.string "dietary_restrictions"
    t.string "display_name"
    t.string "first_name"
    t.string "gender"
    t.string "last_name"
    t.string "phone_number"
    t.string "shirt_size"
    t.datetime "updated_at", null: false
    t.uuid "user_id"
    t.index ["user_id"], name: "index_people_on_user_id"
  end

  create_table "person_field_badge_grants", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "person_field_id", null: false
    t.uuid "badge_id", null: false
    t.integer "access", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["badge_id"], name: "index_person_field_badge_grants_on_badge_id"
    t.index ["person_field_id", "badge_id"], name: "idx_on_person_field_id_badge_id_1cbc5590b3", unique: true
    t.index ["person_field_id"], name: "index_person_field_badge_grants_on_person_field_id"
  end

  create_table "person_field_groups", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "person_field_values", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "person_id", null: false
    t.uuid "person_field_id", null: false
    t.text "value"
    t.uuid "updated_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["person_field_id"], name: "index_person_field_values_on_person_field_id"
    t.index ["person_id", "person_field_id"], name: "index_person_field_values_on_person_id_and_person_field_id", unique: true
    t.index ["person_id"], name: "index_person_field_values_on_person_id"
    t.index ["updated_by_id"], name: "index_person_field_values_on_updated_by_id"
  end

  create_table "person_fields", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.string "key", null: false
    t.integer "data_type", default: 0, null: false
    t.jsonb "options", default: {}, null: false
    t.text "help_text"
    t.integer "read_permission", default: 0, null: false
    t.integer "write_permission", default: 0, null: false
    t.uuid "team_id"
    t.uuid "person_field_group_id"
    t.integer "position", default: 0, null: false
    t.boolean "required", default: false, null: false
    t.boolean "show_on_profile", default: true, null: false
    t.datetime "archived_at"
    t.string "system_source"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "keep_out_of_email", default: false, null: false
    t.index ["key"], name: "index_person_fields_on_key", unique: true
    t.index ["person_field_group_id"], name: "index_person_fields_on_person_field_group_id"
    t.index ["system_source"], name: "index_person_fields_on_system_source", unique: true
    t.index ["team_id"], name: "index_person_fields_on_team_id"
  end

  create_table "phone_clock_in_codes", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "person_id", null: false
    t.string "digest", null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.index ["digest"], name: "index_phone_clock_in_codes_on_digest", unique: true
    t.index ["person_id"], name: "index_phone_clock_in_codes_on_person_id"
  end

  create_table "phone_sign_ins", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "user_id", null: false
    t.string "digest", null: false
    t.datetime "last_used_at", null: false
    t.datetime "created_at", null: false
    t.index ["digest"], name: "index_phone_sign_ins_on_digest", unique: true
    t.index ["user_id"], name: "index_phone_sign_ins_on_user_id"
  end

  create_table "print_colors", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.string "plural"
    t.string "key"
    t.integer "position", default: 0, null: false
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "lower((name)::text)", name: "index_print_colors_on_lower_name", unique: true
    t.index ["key"], name: "index_print_colors_on_key", unique: true
  end

  create_table "print_files", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "print_part_id", null: false
    t.integer "kind", default: 0, null: false
    t.integer "version", default: 1, null: false
    t.string "filename", null: false
    t.bigint "byte_size", null: false
    t.uuid "uploaded_by_id"
    t.decimal "size_x", precision: 8, scale: 2
    t.decimal "size_y", precision: 8, scale: 2
    t.decimal "size_z", precision: 8, scale: 2
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["print_part_id", "version"], name: "index_print_files_on_model_version", unique: true, where: "(kind = 0)"
    t.index ["print_part_id"], name: "index_print_files_on_print_part_id"
    t.index ["uploaded_by_id"], name: "index_print_files_on_uploaded_by_id"
  end

  create_table "print_jobs", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "print_part_id", null: false
    t.uuid "person_id", null: false
    t.uuid "printer_id"
    t.uuid "print_file_id"
    t.uuid "pickup_place_id"
    t.integer "quantity", null: false
    t.integer "status", default: 0, null: false
    t.date "expected_on"
    t.decimal "grams", precision: 8, scale: 1
    t.string "filament_owner"
    t.text "note"
    t.datetime "taken_at"
    t.datetime "started_at"
    t.datetime "printed_at"
    t.datetime "ready_at"
    t.datetime "collected_at"
    t.datetime "given_back_at"
    t.datetime "rejected_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "print_material_id"
    t.uuid "print_color_id"
    t.decimal "planned_grams", precision: 8, scale: 1
    t.index ["person_id"], name: "index_print_jobs_on_person_id"
    t.index ["pickup_place_id"], name: "index_print_jobs_on_pickup_place_id"
    t.index ["print_color_id"], name: "index_print_jobs_on_print_color_id"
    t.index ["print_file_id"], name: "index_print_jobs_on_print_file_id"
    t.index ["print_material_id"], name: "index_print_jobs_on_print_material_id"
    t.index ["print_part_id"], name: "index_print_jobs_on_print_part_id"
    t.index ["printer_id"], name: "index_print_jobs_on_printer_id"
    t.index ["status"], name: "index_print_jobs_on_status"
  end

  create_table "print_materials", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.string "plural"
    t.string "key"
    t.integer "position", default: 0, null: false
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "lower((name)::text)", name: "index_print_materials_on_lower_name", unique: true
    t.index ["key"], name: "index_print_materials_on_key", unique: true
  end

  create_table "print_notice_marks", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "print_request_id", null: false
    t.uuid "print_job_id"
    t.string "kind", null: false
    t.string "detail"
    t.datetime "sent_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["print_job_id", "kind"], name: "index_print_notice_marks_on_print_job_id_and_kind", unique: true
    t.index ["print_request_id", "kind"], name: "index_print_notice_marks_on_request_and_kind", unique: true, where: "(print_job_id IS NULL)"
  end

  create_table "print_nozzle_types", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.string "plural"
    t.string "key"
    t.integer "position", default: 0, null: false
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "lower((name)::text)", name: "index_print_nozzle_types_on_lower_name", unique: true
    t.index ["key"], name: "index_print_nozzle_types_on_key", unique: true
  end

  create_table "print_parts", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "print_request_id", null: false
    t.integer "position", default: 0, null: false
    t.string "name", null: false
    t.integer "quantity", default: 1, null: false
    t.string "url"
    t.uuid "print_material_id"
    t.uuid "print_color_id"
    t.uuid "print_strength_id"
    t.string "units"
    t.string "orientation"
    t.string "supports"
    t.decimal "layer_height", precision: 4, scale: 2
    t.integer "walls"
    t.integer "infill_percent"
    t.text "must_fit"
    t.text "finishing"
    t.text "note"
    t.boolean "waiting_for_file", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["print_color_id"], name: "index_print_parts_on_print_color_id"
    t.index ["print_material_id"], name: "index_print_parts_on_print_material_id"
    t.index ["print_request_id"], name: "index_print_parts_on_print_request_id"
    t.index ["print_strength_id"], name: "index_print_parts_on_print_strength_id"
  end

  create_table "print_pickup_places", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.string "plural"
    t.string "key"
    t.integer "position", default: 0, null: false
    t.boolean "active", default: true, null: false
    t.boolean "handed_over", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "lower((name)::text)", name: "index_print_pickup_places_on_lower_name", unique: true
    t.index ["key"], name: "index_print_pickup_places_on_key", unique: true
  end

  create_table "print_request_events", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "print_request_id", null: false
    t.uuid "print_part_id"
    t.uuid "print_job_id"
    t.uuid "actor_id"
    t.string "action", null: false
    t.jsonb "field_changes", default: {}, null: false
    t.text "comment"
    t.datetime "created_at", null: false
    t.index ["actor_id"], name: "index_print_request_events_on_actor_id"
    t.index ["print_job_id"], name: "index_print_request_events_on_print_job_id"
    t.index ["print_part_id"], name: "index_print_request_events_on_print_part_id"
    t.index ["print_request_id", "created_at"], name: "index_print_request_events_on_print_request_id_and_created_at"
  end

  create_table "print_request_followers", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "print_request_id", null: false
    t.uuid "person_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["person_id"], name: "index_print_request_followers_on_person_id"
    t.index ["print_request_id", "person_id"], name: "idx_on_print_request_id_person_id_61cadf8192", unique: true
  end

  create_table "print_requests", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.serial "number", null: false
    t.uuid "requested_by_id", null: false
    t.string "title"
    t.text "purpose"
    t.date "needed_by"
    t.integer "status", default: 0, null: false
    t.boolean "do_first", default: false, null: false
    t.boolean "keep_files", default: false, null: false
    t.datetime "submitted_at"
    t.datetime "finished_at"
    t.datetime "files_cleared_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "asap", default: false, null: false
    t.index ["number"], name: "index_print_requests_on_number", unique: true
    t.index ["requested_by_id"], name: "index_print_requests_on_requested_by_id"
    t.index ["status"], name: "index_print_requests_on_status"
  end

  create_table "print_strengths", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.string "plural"
    t.string "key"
    t.integer "position", default: 0, null: false
    t.boolean "active", default: true, null: false
    t.string "description"
    t.decimal "layer_height", precision: 4, scale: 2
    t.integer "walls"
    t.integer "infill_percent"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "lower((name)::text)", name: "index_print_strengths_on_lower_name", unique: true
    t.index ["key"], name: "index_print_strengths_on_key", unique: true
  end

  create_table "print_summary_sends", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "person_id", null: false
    t.date "sent_on", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["person_id"], name: "index_print_summary_sends_on_person_id", unique: true
  end

  create_table "printer_materials", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "printer_id", null: false
    t.uuid "print_material_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["print_material_id"], name: "index_printer_materials_on_print_material_id"
    t.index ["printer_id", "print_material_id"], name: "index_printer_materials_on_printer_id_and_print_material_id", unique: true
  end

  create_table "printer_nozzles", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "printer_id", null: false
    t.decimal "size", precision: 4, scale: 2, null: false
    t.uuid "print_nozzle_type_id"
    t.boolean "default", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["print_nozzle_type_id"], name: "index_printer_nozzles_on_print_nozzle_type_id"
    t.index ["printer_id", "size", "print_nozzle_type_id"], name: "index_printer_nozzles_on_size_and_type", unique: true
    t.index ["printer_id", "size"], name: "index_printer_nozzles_on_size_without_type", unique: true, where: "(print_nozzle_type_id IS NULL)"
    t.index ["printer_id"], name: "index_printer_nozzles_on_default", unique: true, where: "\"default\""
  end

  create_table "printers", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.uuid "owner_id"
    t.string "model"
    t.decimal "bed_x", precision: 7, scale: 1
    t.decimal "bed_y", precision: 7, scale: 1
    t.decimal "bed_z", precision: 7, scale: 1
    t.boolean "taking_prints", default: true, null: false
    t.boolean "active", default: true, null: false
    t.text "note"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["owner_id"], name: "index_printers_on_owner_id"
  end

  create_table "purchases", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "vendor_id"
    t.string "other_vendor_name"
    t.uuid "buyer_id", null: false
    t.string "vendor_order_number"
    t.date "ordered_on"
    t.integer "shipping_cents", default: 0, null: false
    t.integer "tax_cents", default: 0, null: false
    t.uuid "reimburse_to_id"
    t.string "tracking_url"
    t.date "expected_on"
    t.uuid "ledger_entry_id"
    t.text "note"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "payment_method_id"
    t.index ["buyer_id"], name: "index_purchases_on_buyer_id"
    t.index ["ledger_entry_id"], name: "index_purchases_on_ledger_entry_id"
    t.index ["payment_method_id"], name: "index_purchases_on_payment_method_id"
    t.index ["reimburse_to_id"], name: "index_purchases_on_reimburse_to_id"
    t.index ["vendor_id"], name: "index_purchases_on_vendor_id"
  end

  create_table "push_preferences", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "user_id", null: false
    t.string "enabled_topics", default: [], null: false, array: true
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_push_preferences_on_user_id", unique: true
  end

  create_table "push_subscriptions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "user_id", null: false
    t.text "endpoint", null: false
    t.string "p256dh", null: false
    t.string "auth", null: false
    t.string "device_label"
    t.datetime "last_sent_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["endpoint"], name: "index_push_subscriptions_on_endpoint", unique: true
    t.index ["user_id"], name: "index_push_subscriptions_on_user_id"
  end

  create_table "questions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "closed", default: false, null: false
    t.text "content", null: false
    t.datetime "created_at", null: false
    t.uuid "person_id", null: false
    t.uuid "team_id", null: false
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.index ["created_at"], name: "index_questions_on_created_at"
    t.index ["person_id"], name: "index_questions_on_person_id"
    t.index ["team_id"], name: "index_questions_on_team_id"
  end

  create_table "reading_types", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.string "plural"
    t.string "key"
    t.integer "position", default: 0, null: false
    t.boolean "active", default: true, null: false
    t.string "unit_label"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "lower((name)::text)", name: "index_reading_types_on_lower_name", unique: true
    t.index ["key"], name: "index_reading_types_on_key", unique: true
  end

  create_table "relationship_types", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "child_label"
    t.datetime "created_at", null: false
    t.string "parent_label"
    t.integer "permission", default: 0, null: false
    t.datetime "updated_at", null: false
    t.integer "guardianship", default: 0, null: false
    t.boolean "show_contact_details", default: false, null: false
  end

  create_table "relationships", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "child_id", null: false
    t.datetime "created_at", null: false
    t.uuid "parent_id", null: false
    t.uuid "relationship_type_id", null: false
    t.datetime "updated_at", null: false
    t.index ["child_id"], name: "index_relationships_on_child_id"
    t.index ["parent_id"], name: "index_relationships_on_parent_id"
    t.index ["relationship_type_id"], name: "index_relationships_on_relationship_type_id"
  end

  create_table "replies", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "content", null: false
    t.datetime "created_at", null: false
    t.uuid "parent_id"
    t.uuid "person_id", null: false
    t.uuid "question_id", null: false
    t.datetime "updated_at", null: false
    t.index ["created_at"], name: "index_replies_on_created_at"
    t.index ["parent_id"], name: "index_replies_on_parent_id"
    t.index ["person_id"], name: "index_replies_on_person_id"
    t.index ["question_id"], name: "index_replies_on_question_id"
  end

  create_table "reply_votes", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "person_id", null: false
    t.uuid "question_id", null: false
    t.uuid "reply_id", null: false
    t.datetime "updated_at", null: false
    t.index ["person_id", "question_id"], name: "index_reply_votes_on_person_id_and_question_id", unique: true
    t.index ["person_id"], name: "index_reply_votes_on_person_id"
    t.index ["question_id"], name: "index_reply_votes_on_question_id"
    t.index ["reply_id"], name: "index_reply_votes_on_reply_id"
  end

  create_table "reports", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "code"
    t.datetime "created_at", null: false
    t.string "name"
    t.datetime "updated_at", null: false
  end

  create_table "sent_emails", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "gateway_id"
    t.uuid "person_id"
    t.string "about_type"
    t.uuid "about_id"
    t.string "address", null: false
    t.string "subject"
    t.string "job_id"
    t.string "provider_message_id"
    t.string "status", default: "sending", null: false
    t.datetime "sent_at"
    t.datetime "delivered_at"
    t.datetime "problem_at"
    t.text "problem_detail"
    t.datetime "first_clicked_at"
    t.integer "click_count", default: 0, null: false
    t.text "first_clicked_url"
    t.datetime "opened_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["about_type", "about_id"], name: "index_sent_emails_on_about"
    t.index ["created_at"], name: "index_sent_emails_on_created_at"
    t.index ["gateway_id", "provider_message_id"], name: "index_sent_emails_on_gateway_id_and_provider_message_id", unique: true
    t.index ["gateway_id"], name: "index_sent_emails_on_gateway_id"
    t.index ["job_id"], name: "index_sent_emails_on_job_id", unique: true
    t.index ["person_id"], name: "index_sent_emails_on_person_id"
  end

  create_table "shortcuts", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "color"
    t.datetime "created_at", null: false
    t.string "icon"
    t.string "name"
    t.string "target"
    t.uuid "team_id", null: false
    t.datetime "updated_at", null: false
    t.index ["team_id"], name: "index_shortcuts_on_team_id"
  end

  create_table "signup_audience_rules", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "signup_sheet_id", null: false
    t.integer "effect", default: 0, null: false
    t.integer "target_type", default: 0, null: false
    t.uuid "team_id"
    t.uuid "badge_id"
    t.uuid "person_id"
    t.boolean "include_managers", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "created_by_id"
    t.index ["badge_id"], name: "index_signup_audience_rules_on_badge_id"
    t.index ["created_by_id"], name: "index_signup_audience_rules_on_created_by_id"
    t.index ["person_id"], name: "index_signup_audience_rules_on_person_id"
    t.index ["signup_sheet_id", "effect", "target_type", "team_id", "badge_id", "person_id"], name: "index_signup_audience_rules_uniqueness", unique: true, nulls_not_distinct: true
    t.index ["signup_sheet_id"], name: "index_signup_audience_rules_on_signup_sheet_id"
    t.index ["team_id"], name: "index_signup_audience_rules_on_team_id"
  end

  create_table "signup_position_rules", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "signup_position_id", null: false
    t.integer "kind", default: 0, null: false
    t.uuid "badge_ids", default: [], null: false, array: true
    t.integer "min_age"
    t.integer "max_age"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.uuid "team_ids", default: [], null: false, array: true
    t.uuid "checklist_id"
    t.boolean "accept_pending", default: false, null: false
    t.index ["checklist_id"], name: "index_signup_position_rules_on_checklist_id"
    t.index ["signup_position_id"], name: "index_signup_position_rules_on_signup_position_id"
  end

  create_table "signup_positions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "signup_sheet_id", null: false
    t.string "name", null: false
    t.text "description"
    t.integer "kind", default: 0, null: false
    t.string "unit"
    t.integer "capacity"
    t.string "question"
    t.boolean "question_required", default: false, null: false
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["signup_sheet_id"], name: "index_signup_positions_on_signup_sheet_id"
  end

  create_table "signup_sheet_events", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "signup_sheet_id", null: false
    t.uuid "event_id", null: false
    t.boolean "created_by_sheet", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["event_id"], name: "index_signup_sheet_events_on_event_id"
    t.index ["signup_sheet_id", "event_id"], name: "index_signup_sheet_events_on_signup_sheet_id_and_event_id", unique: true
  end

  create_table "signup_sheet_organizers", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "signup_sheet_id", null: false
    t.uuid "person_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["person_id"], name: "index_signup_sheet_organizers_on_person_id"
    t.index ["signup_sheet_id", "person_id"], name: "index_signup_sheet_organizers_on_signup_sheet_id_and_person_id", unique: true
  end

  create_table "signup_sheets", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "team_id", null: false
    t.string "title", null: false
    t.text "description"
    t.string "contact"
    t.integer "status", default: 0, null: false
    t.uuid "event_type_id"
    t.integer "names_permission", default: 0, null: false
    t.uuid "others_relationship_type_ids", default: [], null: false, array: true
    t.integer "on_behalf_of_mode", default: 0, null: false
    t.integer "cancel_cutoff_hours", default: 0, null: false
    t.integer "reminder_days", default: 2, null: false
    t.uuid "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "mention_in_infodump", default: false, null: false
    t.index ["created_by_id"], name: "index_signup_sheets_on_created_by_id"
    t.index ["event_type_id"], name: "index_signup_sheets_on_event_type_id"
    t.index ["status"], name: "index_signup_sheets_on_status"
    t.index ["team_id"], name: "index_signup_sheets_on_team_id"
  end

  create_table "signup_slots", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "signup_position_id", null: false
    t.uuid "event_id", null: false
    t.integer "capacity"
    t.boolean "disabled", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["event_id"], name: "index_signup_slots_on_event_id"
    t.index ["signup_position_id", "event_id"], name: "index_signup_slots_on_signup_position_id_and_event_id", unique: true
  end

  create_table "signups", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "signup_slot_id", null: false
    t.uuid "person_id", null: false
    t.uuid "signed_up_by_id"
    t.uuid "on_behalf_of_id"
    t.integer "quantity"
    t.text "answer"
    t.text "note"
    t.integer "status", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "reminded_at"
    t.uuid "fulfilled_by_checkin_id"
    t.boolean "placed_by_organizer", default: false, null: false
    t.index ["fulfilled_by_checkin_id"], name: "index_signups_on_fulfilled_by_checkin_id"
    t.index ["on_behalf_of_id"], name: "index_signups_on_on_behalf_of_id"
    t.index ["person_id"], name: "index_signups_on_person_id"
    t.index ["signed_up_by_id"], name: "index_signups_on_signed_up_by_id"
    t.index ["signup_slot_id", "status"], name: "index_signups_on_signup_slot_id_and_status"
  end

  create_table "solid_cache_entries", force: :cascade do |t|
    t.integer "byte_size", null: false
    t.datetime "created_at", null: false
    t.binary "key", null: false
    t.bigint "key_hash", null: false
    t.binary "value", null: false
    t.index ["byte_size"], name: "index_solid_cache_entries_on_byte_size"
    t.index ["key_hash", "byte_size"], name: "index_solid_cache_entries_on_key_hash_and_byte_size"
    t.index ["key_hash"], name: "index_solid_cache_entries_on_key_hash", unique: true
  end

  create_table "solid_queue_blocked_executions", force: :cascade do |t|
    t.string "concurrency_key", null: false
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.bigint "job_id", null: false
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.index ["concurrency_key", "priority", "job_id"], name: "index_solid_queue_blocked_executions_for_release"
    t.index ["expires_at", "concurrency_key"], name: "index_solid_queue_blocked_executions_for_maintenance"
    t.index ["job_id"], name: "index_solid_queue_blocked_executions_on_job_id", unique: true
  end

  create_table "solid_queue_claimed_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.bigint "process_id"
    t.index ["job_id"], name: "index_solid_queue_claimed_executions_on_job_id", unique: true
    t.index ["process_id", "job_id"], name: "index_solid_queue_claimed_executions_on_process_id_and_job_id"
  end

  create_table "solid_queue_failed_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "error"
    t.bigint "job_id", null: false
    t.index ["job_id"], name: "index_solid_queue_failed_executions_on_job_id", unique: true
  end

  create_table "solid_queue_jobs", force: :cascade do |t|
    t.string "active_job_id"
    t.text "arguments"
    t.string "class_name", null: false
    t.string "concurrency_key"
    t.datetime "created_at", null: false
    t.datetime "finished_at"
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.datetime "scheduled_at"
    t.datetime "updated_at", null: false
    t.index ["active_job_id"], name: "index_solid_queue_jobs_on_active_job_id"
    t.index ["class_name"], name: "index_solid_queue_jobs_on_class_name"
    t.index ["finished_at"], name: "index_solid_queue_jobs_on_finished_at"
    t.index ["queue_name", "finished_at"], name: "index_solid_queue_jobs_for_filtering"
    t.index ["scheduled_at", "finished_at"], name: "index_solid_queue_jobs_for_alerting"
  end

  create_table "solid_queue_pauses", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "queue_name", null: false
    t.index ["queue_name"], name: "index_solid_queue_pauses_on_queue_name", unique: true
  end

  create_table "solid_queue_processes", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "hostname"
    t.string "kind", null: false
    t.datetime "last_heartbeat_at", null: false
    t.text "metadata"
    t.string "name"
    t.integer "pid", null: false
    t.bigint "supervisor_id"
    t.index ["last_heartbeat_at"], name: "index_solid_queue_processes_on_last_heartbeat_at"
    t.index ["supervisor_id"], name: "index_solid_queue_processes_on_supervisor_id"
  end

  create_table "solid_queue_ready_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.index ["job_id"], name: "index_solid_queue_ready_executions_on_job_id", unique: true
    t.index ["priority", "job_id"], name: "index_solid_queue_poll_all"
    t.index ["queue_name", "priority", "job_id"], name: "index_solid_queue_poll_by_queue"
  end

  create_table "solid_queue_recurring_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.datetime "run_at", null: false
    t.string "task_key", null: false
    t.index ["job_id"], name: "index_solid_queue_recurring_executions_on_job_id", unique: true
    t.index ["task_key", "run_at"], name: "index_solid_queue_recurring_executions_on_task_key_and_run_at", unique: true
  end

  create_table "solid_queue_recurring_tasks", force: :cascade do |t|
    t.text "arguments"
    t.string "class_name"
    t.string "command", limit: 2048
    t.datetime "created_at", null: false
    t.text "description"
    t.string "key", null: false
    t.integer "priority", default: 0
    t.string "queue_name"
    t.string "schedule", null: false
    t.boolean "static", default: true, null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_solid_queue_recurring_tasks_on_key", unique: true
    t.index ["static"], name: "index_solid_queue_recurring_tasks_on_static"
  end

  create_table "solid_queue_scheduled_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.datetime "scheduled_at", null: false
    t.index ["job_id"], name: "index_solid_queue_scheduled_executions_on_job_id", unique: true
    t.index ["scheduled_at", "priority", "job_id"], name: "index_solid_queue_dispatch_all"
  end

  create_table "solid_queue_semaphores", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.string "key", null: false
    t.datetime "updated_at", null: false
    t.integer "value", default: 1, null: false
    t.index ["expires_at"], name: "index_solid_queue_semaphores_on_expires_at"
    t.index ["key", "value"], name: "index_solid_queue_semaphores_on_key_and_value"
    t.index ["key"], name: "index_solid_queue_semaphores_on_key", unique: true
  end

  create_table "stock_levels", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "item_id", null: false
    t.uuid "location_id", null: false
    t.integer "quantity", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["item_id", "location_id"], name: "index_stock_levels_on_item_id_and_location_id", unique: true
    t.index ["location_id"], name: "index_stock_levels_on_location_id"
  end

  create_table "stock_movements", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "item_id", null: false
    t.uuid "location_id", null: false
    t.string "kind", null: false
    t.integer "quantity", null: false
    t.integer "counted_quantity"
    t.uuid "person_id"
    t.uuid "recorded_by_id"
    t.string "reason"
    t.text "note"
    t.uuid "move_group_id"
    t.uuid "reverses_id"
    t.datetime "created_at", null: false
    t.index ["item_id", "location_id", "created_at"], name: "idx_on_item_id_location_id_created_at_9e6101443e"
    t.index ["location_id", "created_at"], name: "index_stock_movements_on_location_id_and_created_at"
    t.index ["move_group_id"], name: "index_stock_movements_on_move_group_id"
    t.index ["person_id"], name: "index_stock_movements_on_person_id"
    t.index ["recorded_by_id"], name: "index_stock_movements_on_recorded_by_id"
    t.index ["reverses_id"], name: "index_stock_movements_on_reverses_id", unique: true
  end

  create_table "stock_units", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.string "plural"
    t.string "key"
    t.integer "position", default: 0, null: false
    t.boolean "active", default: true, null: false
    t.boolean "default", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "lower((name)::text)", name: "index_stock_units_on_lower_name", unique: true
    t.index ["default"], name: "index_stock_units_one_default", unique: true, where: "\"default\""
    t.index ["key"], name: "index_stock_units_on_key", unique: true
  end

  create_table "team_types", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "icon"
    t.string "manager_title", default: "Manager", null: false
    t.string "name"
    t.datetime "updated_at", null: false
  end

  create_table "teams", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "color"
    t.datetime "created_at", null: false
    t.text "description"
    t.integer "join_permission", default: 0
    t.string "name"
    t.uuid "parent_id"
    t.uuid "parent_team_id"
    t.uuid "team_type_id", null: false
    t.datetime "updated_at", null: false
    t.index ["parent_id"], name: "index_teams_on_parent_id"
    t.index ["parent_team_id"], name: "index_teams_on_parent_team_id"
    t.index ["team_type_id"], name: "index_teams_on_team_type_id"
  end

  create_table "themes", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "css_variables"
    t.text "custom_css"
    t.string "pwa_background_color", default: "#ffffff"
    t.string "pwa_theme_color", default: "#ffffff"
    t.datetime "updated_at", null: false
    t.string "brand_color"
    t.string "background_color"
    t.string "surface_color"
    t.string "text_color"
  end

  create_table "time_clock_periods", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.date "end_time"
    t.string "name"
    t.integer "permission", default: 0, null: false
    t.date "start_time"
    t.uuid "team_id"
    t.datetime "updated_at", null: false
    t.index ["team_id"], name: "index_time_clock_periods_on_team_id"
  end

  create_table "time_clock_punches", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "end_time"
    t.string "note"
    t.uuid "person_id", null: false
    t.datetime "start_time"
    t.uuid "time_clock_period_id"
    t.datetime "updated_at", null: false
    t.index ["person_id"], name: "index_time_clock_punches_on_person_id"
    t.index ["time_clock_period_id"], name: "index_time_clock_punches_on_time_clock_period_id"
  end

  create_table "tokens", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.uuid "tokenable_id"
    t.string "tokenable_type"
    t.datetime "updated_at", null: false
    t.string "value"
    t.index ["tokenable_type", "tokenable_id"], name: "index_tokens_on_tokenable"
    t.index ["value"], name: "index_tokens_on_value", unique: true
  end

  create_table "transactions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "account_id", null: false
    t.integer "amount_cents"
    t.string "comment"
    t.datetime "created_at", null: false
    t.uuid "created_by_id", null: false
    t.string "created_by_type", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_transactions_on_account_id"
    t.index ["created_by_type", "created_by_id"], name: "index_transactions_on_created_by"
  end

  create_table "unit_conditions", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.string "plural"
    t.string "key"
    t.integer "position", default: 0, null: false
    t.boolean "active", default: true, null: false
    t.boolean "needs_attention", default: false, null: false
    t.boolean "out_of_service", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "lower((name)::text)", name: "index_unit_conditions_on_lower_name", unique: true
    t.index ["key"], name: "index_unit_conditions_on_key", unique: true
  end

  create_table "users", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "admin", default: false
    t.boolean "architect", default: false, null: false
    t.datetime "created_at", null: false
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.string "provider"
    t.datetime "remember_created_at"
    t.datetime "reset_password_sent_at"
    t.string "reset_password_token"
    t.string "uid"
    t.datetime "updated_at", null: false
    t.integer "failed_attempts", default: 0, null: false
    t.datetime "locked_at"
    t.string "session_token", default: -> { "(gen_random_uuid())::text" }, null: false
    t.boolean "kiosk", default: false, null: false
    t.datetime "intake_login_verified_at"
    t.string "color_mode"
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
  end

  create_table "variables", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "klass"
    t.string "name"
    t.text "raw_value"
    t.datetime "updated_at", null: false
  end

  create_table "vendors", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "name", null: false
    t.string "website"
    t.string "domains", default: [], null: false, array: true
    t.string "part_number_pattern"
    t.text "account_note"
    t.boolean "preferred", default: false, null: false
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_vendors_on_name"
  end

  create_table "widgets", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "title"
    t.boolean "show_title", default: true, null: false
    t.text "content"
    t.boolean "dynamic", default: false, null: false
    t.text "stylesheet"
    t.string "style_mode", default: "theme", null: false
    t.text "javascript"
    t.integer "refresh_seconds", default: 0, null: false
    t.string "placement", default: "right", null: false
    t.integer "position", default: 0, null: false
    t.string "viewer", default: "user", null: false
    t.uuid "team_id"
    t.boolean "enabled", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["team_id"], name: "index_widgets_on_team_id"
  end

  add_foreign_key "account_relationships", "accounts"
  add_foreign_key "accounting_billing_lines", "accounting_billing_runs", column: "run_id", on_delete: :cascade
  add_foreign_key "accounting_billing_lines", "people", on_delete: :cascade
  add_foreign_key "accounting_billing_runs", "accounting_rules", column: "rule_id", on_delete: :nullify
  add_foreign_key "accounting_billing_runs", "gateways", on_delete: :cascade
  add_foreign_key "accounting_billing_runs", "people", column: "created_by_id", on_delete: :nullify
  add_foreign_key "accounting_credentials", "gateways", on_delete: :cascade
  add_foreign_key "accounting_customer_dismissals", "gateways", on_delete: :cascade
  add_foreign_key "accounting_customer_dismissals", "people", on_delete: :cascade
  add_foreign_key "accounting_customer_links", "gateways", on_delete: :cascade
  add_foreign_key "accounting_customer_links", "people", column: "created_by_id", on_delete: :nullify
  add_foreign_key "accounting_customer_links", "people", on_delete: :cascade
  add_foreign_key "accounting_person_milestones", "accounting_rules", column: "rule_id", on_delete: :cascade
  add_foreign_key "accounting_person_milestones", "people", column: "created_by_id", on_delete: :nullify
  add_foreign_key "accounting_person_milestones", "people", on_delete: :cascade
  add_foreign_key "accounting_records", "gateways", on_delete: :cascade
  add_foreign_key "accounting_reminders", "accounting_rules", column: "rule_id", on_delete: :cascade
  add_foreign_key "accounting_reminders", "people", column: "recipient_id", on_delete: :cascade
  add_foreign_key "accounting_reminders", "people", on_delete: :cascade
  add_foreign_key "accounting_rule_actions", "accounting_rules", column: "rule_id", on_delete: :cascade
  add_foreign_key "accounting_rule_actions", "badges", on_delete: :cascade
  add_foreign_key "accounting_rule_actions", "person_fields", on_delete: :cascade
  add_foreign_key "accounting_rule_badge_grants", "accounting_rules", column: "rule_id", on_delete: :cascade
  add_foreign_key "accounting_rule_badge_grants", "badges", on_delete: :cascade
  add_foreign_key "accounting_rule_milestones", "accounting_rules", column: "rule_id", on_delete: :cascade
  add_foreign_key "accounting_rule_results", "accounting_rules", column: "rule_id", on_delete: :cascade
  add_foreign_key "accounting_rule_results", "badge_assignments", on_delete: :nullify
  add_foreign_key "accounting_rule_results", "people", on_delete: :cascade
  add_foreign_key "accounting_rules", "gateways", on_delete: :cascade
  add_foreign_key "accounting_rules", "teams", on_delete: :nullify
  add_foreign_key "accounting_uploads", "gateways", on_delete: :cascade
  add_foreign_key "accounting_uploads", "people", column: "applied_by_id", on_delete: :nullify
  add_foreign_key "accounting_uploads", "people", column: "created_by_id", on_delete: :nullify
  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "approval_step_approvers", "approval_steps", on_delete: :cascade
  add_foreign_key "approval_step_approvers", "badges", on_delete: :cascade
  add_foreign_key "approval_step_approvers", "teams", column: "manager_team_id", on_delete: :cascade
  add_foreign_key "approval_step_approvers", "teams", on_delete: :cascade
  add_foreign_key "badge_assignments", "badges"
  add_foreign_key "badge_assignments", "people"
  add_foreign_key "badges", "badge_types"
  add_foreign_key "budget_periods", "teams"
  add_foreign_key "budget_taggings", "budgets"
  add_foreign_key "budget_taggings", "ledger_tags"
  add_foreign_key "budgets", "budget_periods"
  add_foreign_key "checkin_field_responses", "checkin_fields"
  add_foreign_key "checkin_field_responses", "checkins"
  add_foreign_key "checkin_fields", "event_types"
  add_foreign_key "checkin_fields", "person_fields"
  add_foreign_key "checkins", "events"
  add_foreign_key "checkins", "people"
  add_foreign_key "checklist_attestations", "people", column: "attested_by_id", on_delete: :nullify
  add_foreign_key "checklist_attestations", "people", on_delete: :cascade
  add_foreign_key "checklist_excuses", "checklist_items", column: "item_id"
  add_foreign_key "checklist_excuses", "events", on_delete: :cascade
  add_foreign_key "checklist_excuses", "people", column: "created_by_id", on_delete: :nullify
  add_foreign_key "checklist_excuses", "people", on_delete: :cascade
  add_foreign_key "checklist_grants", "badges"
  add_foreign_key "checklist_grants", "checklists"
  add_foreign_key "checklist_grants", "people", column: "created_by_id", on_delete: :nullify
  add_foreign_key "checklist_grants", "teams"
  add_foreign_key "checklist_items", "checklist_items", column: "parent_id"
  add_foreign_key "checklist_items", "checklists"
  add_foreign_key "checklist_items", "commitments"
  add_foreign_key "checklist_lists", "checklists"
  add_foreign_key "checklist_lists", "people", column: "recorded_by_id", on_delete: :nullify
  add_foreign_key "checklist_organizers", "checklists"
  add_foreign_key "checklist_organizers", "people", on_delete: :cascade
  add_foreign_key "checklist_refreshes", "checklists", on_delete: :cascade
  add_foreign_key "checklist_reminders", "checklists", on_delete: :cascade
  add_foreign_key "checklist_reminders", "people", column: "sent_by_id", on_delete: :nullify
  add_foreign_key "checklist_results", "checklist_items", column: "item_id", on_delete: :cascade
  add_foreign_key "checklist_results", "checklists"
  add_foreign_key "checklist_results", "people", on_delete: :cascade
  add_foreign_key "checklist_rules", "badges"
  add_foreign_key "checklist_rules", "checklist_items", column: "item_id"
  add_foreign_key "checklist_rules", "checklists"
  add_foreign_key "checklist_rules", "people", on_delete: :nullify
  add_foreign_key "checklist_rules", "teams"
  add_foreign_key "checklists", "people", column: "created_by_id", on_delete: :nullify
  add_foreign_key "checklists", "teams"
  add_foreign_key "commitment_adjustments", "commitments", on_delete: :cascade
  add_foreign_key "commitment_adjustments", "people", column: "created_by_id", on_delete: :nullify
  add_foreign_key "commitment_adjustments", "people", on_delete: :cascade
  add_foreign_key "commitment_organizers", "commitments", on_delete: :cascade
  add_foreign_key "commitment_organizers", "people", on_delete: :cascade
  add_foreign_key "commitment_sources", "commitments", on_delete: :cascade
  add_foreign_key "commitments", "badges", column: "exempt_badge_id"
  add_foreign_key "commitments", "badges", column: "owing_badge_id"
  add_foreign_key "commitments", "people", column: "created_by_id", on_delete: :nullify
  add_foreign_key "commitments", "relationship_types", column: "group_relationship_type_id"
  add_foreign_key "commitments", "teams"
  add_foreign_key "commitments", "teams", column: "owing_team_id"
  add_foreign_key "digest_deliveries", "people", on_delete: :cascade
  add_foreign_key "events", "event_types"
  add_foreign_key "events", "time_clock_periods"
  add_foreign_key "form_audience_rules", "badges", on_delete: :cascade
  add_foreign_key "form_audience_rules", "checklists"
  add_foreign_key "form_audience_rules", "forms", on_delete: :cascade
  add_foreign_key "form_audience_rules", "people", on_delete: :cascade
  add_foreign_key "form_audience_rules", "teams", on_delete: :cascade
  add_foreign_key "form_badge_grants", "badges", on_delete: :cascade
  add_foreign_key "form_badge_grants", "forms", on_delete: :cascade
  add_foreign_key "form_questions", "events", on_delete: :nullify
  add_foreign_key "form_questions", "forms", on_delete: :cascade
  add_foreign_key "form_questions", "person_fields"
  add_foreign_key "form_reminders", "forms", on_delete: :cascade
  add_foreign_key "form_reminders", "people", column: "sent_by_id", on_delete: :nullify
  add_foreign_key "form_responses", "form_submissions", column: "active_submission_id", on_delete: :nullify
  add_foreign_key "form_responses", "forms", on_delete: :cascade
  add_foreign_key "form_responses", "people", column: "subject_id", on_delete: :cascade
  add_foreign_key "form_signatures", "form_questions"
  add_foreign_key "form_signatures", "form_submissions", on_delete: :cascade
  add_foreign_key "form_signatures", "people", column: "revoked_by_id", on_delete: :nullify
  add_foreign_key "form_signatures", "people", column: "signer_id"
  add_foreign_key "form_submissions", "form_responses", on_delete: :cascade
  add_foreign_key "form_submissions", "form_submissions", column: "based_on_id", on_delete: :nullify
  add_foreign_key "form_submissions", "people", column: "created_by_id", on_delete: :nullify
  add_foreign_key "form_submissions", "people", column: "submitted_by_id", on_delete: :nullify
  add_foreign_key "forms", "badges", column: "audience_badge_id"
  add_foreign_key "forms", "badges", column: "completion_badge_id", on_delete: :nullify
  add_foreign_key "forms", "events", on_delete: :nullify
  add_foreign_key "forms", "people", column: "created_by_id", on_delete: :nullify
  add_foreign_key "forms", "teams"
  add_foreign_key "funding_sources", "budgets"
  add_foreign_key "funding_sources", "teams"
  add_foreign_key "housekeeping_preferences", "people", on_delete: :cascade
  add_foreign_key "housekeeping_purges", "people", on_delete: :nullify
  add_foreign_key "intake_entries", "intake_registrations", column: "registration_id", on_delete: :cascade
  add_foreign_key "intake_entries", "people", on_delete: :nullify
  add_foreign_key "intake_household_members", "intake_entries", column: "entry_id", on_delete: :cascade
  add_foreign_key "intake_household_members", "people", on_delete: :nullify
  add_foreign_key "intake_registration_badges", "badges", on_delete: :cascade
  add_foreign_key "intake_registration_badges", "intake_registrations", column: "registration_id", on_delete: :cascade
  add_foreign_key "intake_registration_teams", "intake_registrations", column: "registration_id", on_delete: :cascade
  add_foreign_key "intake_registration_teams", "teams", on_delete: :cascade
  add_foreign_key "intake_registrations", "checklists"
  add_foreign_key "intake_registrations", "intake_registrations", column: "successor_id", on_delete: :nullify
  add_foreign_key "intake_registrations", "people", column: "created_by_id", on_delete: :nullify
  add_foreign_key "intake_registrations", "relationship_types", column: "guardian_relationship_type_id", on_delete: :nullify
  add_foreign_key "intake_registrations", "teams", on_delete: :cascade
  add_foreign_key "item_reading_types", "items"
  add_foreign_key "item_reading_types", "reading_types"
  add_foreign_key "item_sources", "items"
  add_foreign_key "item_sources", "vendors", on_delete: :nullify
  add_foreign_key "item_unit_events", "item_unit_events", column: "reverses_id"
  add_foreign_key "item_unit_events", "item_units"
  add_foreign_key "item_unit_events", "item_units", column: "from_unit_id"
  add_foreign_key "item_unit_events", "item_units", column: "to_unit_id"
  add_foreign_key "item_unit_events", "item_units", column: "via_unit_id"
  add_foreign_key "item_unit_events", "locations", column: "from_location_id"
  add_foreign_key "item_unit_events", "locations", column: "to_location_id"
  add_foreign_key "item_unit_events", "people", column: "recorded_by_id", on_delete: :nullify
  add_foreign_key "item_unit_events", "people", on_delete: :nullify
  add_foreign_key "item_unit_events", "unit_conditions", column: "condition_after_id"
  add_foreign_key "item_unit_events", "unit_conditions", column: "condition_before_id"
  add_foreign_key "item_units", "item_units", column: "installed_in_id"
  add_foreign_key "item_units", "items"
  add_foreign_key "item_units", "locations"
  add_foreign_key "item_units", "unit_conditions"
  add_foreign_key "items", "locations", column: "home_location_id"
  add_foreign_key "items", "stock_units"
  add_foreign_key "items", "teams"
  add_foreign_key "kiosk_devices", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "ledger_entries", "ledgers"
  add_foreign_key "ledger_entry_linkings", "ledger_entries"
  add_foreign_key "ledger_entry_linkings", "ledger_entry_links"
  add_foreign_key "ledger_ownerships", "ledgers"
  add_foreign_key "ledger_taggings", "ledger_entries"
  add_foreign_key "ledger_taggings", "ledger_tags"
  add_foreign_key "ledgers", "teams"
  add_foreign_key "lego_lottery_drawing_tickets", "lego_lottery_drawings"
  add_foreign_key "lego_lottery_drawing_tickets", "people"
  add_foreign_key "locations", "location_types"
  add_foreign_key "locations", "locations", column: "parent_id"
  add_foreign_key "locations", "teams"
  add_foreign_key "mailbox_assignments", "mailboxes"
  add_foreign_key "mailbox_messages", "mailboxes"
  add_foreign_key "mcp_tool_calls", "oauth_applications", on_delete: :nullify
  add_foreign_key "mcp_tool_calls", "users"
  add_foreign_key "membership_applications", "intake_registrations", column: "registration_id", on_delete: :nullify
  add_foreign_key "membership_applications", "people"
  add_foreign_key "membership_applications", "teams"
  add_foreign_key "memberships", "people"
  add_foreign_key "memberships", "teams"
  add_foreign_key "memberships", "teams", column: "inherited_id"
  add_foreign_key "menu_pins", "users", on_delete: :cascade
  add_foreign_key "notice_preferences", "people", on_delete: :cascade
  add_foreign_key "oauth_access_grants", "oauth_applications", column: "application_id"
  add_foreign_key "oauth_access_grants", "users", column: "resource_owner_id"
  add_foreign_key "oauth_access_tokens", "oauth_applications", column: "application_id"
  add_foreign_key "oauth_access_tokens", "users", column: "resource_owner_id"
  add_foreign_key "order_approvals", "order_requests"
  add_foreign_key "order_approvals", "people", column: "approver_id"
  add_foreign_key "order_deliveries", "delivery_problem_kinds"
  add_foreign_key "order_deliveries", "order_lines"
  add_foreign_key "order_deliveries", "people", column: "received_by_id"
  add_foreign_key "order_lines", "funding_sources"
  add_foreign_key "order_lines", "order_requests"
  add_foreign_key "order_lines", "purchases"
  add_foreign_key "order_lines", "vendors"
  add_foreign_key "order_notice_marks", "order_requests"
  add_foreign_key "order_notice_preferences", "people"
  add_foreign_key "order_request_events", "order_lines"
  add_foreign_key "order_request_events", "order_requests"
  add_foreign_key "order_request_events", "people", column: "actor_id"
  add_foreign_key "order_request_watchers", "order_requests"
  add_foreign_key "order_request_watchers", "people"
  add_foreign_key "order_requests", "funding_sources"
  add_foreign_key "order_requests", "people", column: "requested_by_id"
  add_foreign_key "order_requests", "teams"
  add_foreign_key "order_summary_sends", "people", on_delete: :cascade
  add_foreign_key "person_field_badge_grants", "badges", on_delete: :cascade
  add_foreign_key "person_field_badge_grants", "person_fields"
  add_foreign_key "person_field_values", "people"
  add_foreign_key "person_field_values", "people", column: "updated_by_id", on_delete: :nullify
  add_foreign_key "person_field_values", "person_fields"
  add_foreign_key "person_fields", "person_field_groups"
  add_foreign_key "person_fields", "teams"
  add_foreign_key "phone_clock_in_codes", "people", on_delete: :cascade
  add_foreign_key "phone_sign_ins", "users", on_delete: :cascade
  add_foreign_key "print_files", "people", column: "uploaded_by_id"
  add_foreign_key "print_files", "print_parts"
  add_foreign_key "print_jobs", "people"
  add_foreign_key "print_jobs", "print_colors"
  add_foreign_key "print_jobs", "print_files"
  add_foreign_key "print_jobs", "print_materials"
  add_foreign_key "print_jobs", "print_parts"
  add_foreign_key "print_jobs", "print_pickup_places", column: "pickup_place_id"
  add_foreign_key "print_jobs", "printers"
  add_foreign_key "print_notice_marks", "print_jobs", on_delete: :cascade
  add_foreign_key "print_notice_marks", "print_requests"
  add_foreign_key "print_parts", "print_colors"
  add_foreign_key "print_parts", "print_materials"
  add_foreign_key "print_parts", "print_requests"
  add_foreign_key "print_parts", "print_strengths"
  add_foreign_key "print_request_events", "people", column: "actor_id"
  add_foreign_key "print_request_events", "print_jobs", on_delete: :nullify
  add_foreign_key "print_request_events", "print_parts", on_delete: :nullify
  add_foreign_key "print_request_events", "print_requests"
  add_foreign_key "print_request_followers", "people"
  add_foreign_key "print_request_followers", "print_requests"
  add_foreign_key "print_requests", "people", column: "requested_by_id"
  add_foreign_key "print_summary_sends", "people", on_delete: :cascade
  add_foreign_key "printer_materials", "print_materials"
  add_foreign_key "printer_materials", "printers"
  add_foreign_key "printer_nozzles", "print_nozzle_types"
  add_foreign_key "printer_nozzles", "printers"
  add_foreign_key "printers", "people", column: "owner_id"
  add_foreign_key "purchases", "ledger_entries"
  add_foreign_key "purchases", "payment_methods"
  add_foreign_key "purchases", "people", column: "buyer_id"
  add_foreign_key "purchases", "people", column: "reimburse_to_id"
  add_foreign_key "purchases", "vendors"
  add_foreign_key "push_preferences", "users", on_delete: :cascade
  add_foreign_key "push_subscriptions", "users", on_delete: :cascade
  add_foreign_key "questions", "people"
  add_foreign_key "questions", "teams"
  add_foreign_key "relationships", "people", column: "child_id"
  add_foreign_key "relationships", "people", column: "parent_id"
  add_foreign_key "relationships", "relationship_types"
  add_foreign_key "replies", "people"
  add_foreign_key "replies", "questions"
  add_foreign_key "reply_votes", "people"
  add_foreign_key "reply_votes", "questions"
  add_foreign_key "reply_votes", "replies"
  add_foreign_key "sent_emails", "gateways", on_delete: :nullify
  add_foreign_key "sent_emails", "people", on_delete: :nullify
  add_foreign_key "shortcuts", "teams"
  add_foreign_key "signup_audience_rules", "badges", on_delete: :cascade
  add_foreign_key "signup_audience_rules", "people", column: "created_by_id", on_delete: :nullify
  add_foreign_key "signup_audience_rules", "people", on_delete: :cascade
  add_foreign_key "signup_audience_rules", "signup_sheets", on_delete: :cascade
  add_foreign_key "signup_audience_rules", "teams", on_delete: :cascade
  add_foreign_key "signup_position_rules", "checklists"
  add_foreign_key "signup_position_rules", "signup_positions", on_delete: :cascade
  add_foreign_key "signup_positions", "signup_sheets", on_delete: :cascade
  add_foreign_key "signup_sheet_events", "events"
  add_foreign_key "signup_sheet_events", "signup_sheets", on_delete: :cascade
  add_foreign_key "signup_sheet_organizers", "people", on_delete: :cascade
  add_foreign_key "signup_sheet_organizers", "signup_sheets", on_delete: :cascade
  add_foreign_key "signup_sheets", "event_types", on_delete: :nullify
  add_foreign_key "signup_sheets", "people", column: "created_by_id", on_delete: :nullify
  add_foreign_key "signup_sheets", "teams"
  add_foreign_key "signup_slots", "events"
  add_foreign_key "signup_slots", "signup_positions"
  add_foreign_key "signups", "people", column: "on_behalf_of_id", on_delete: :nullify
  add_foreign_key "signups", "people", column: "signed_up_by_id", on_delete: :nullify
  add_foreign_key "signups", "people", on_delete: :cascade
  add_foreign_key "signups", "signup_slots"
  add_foreign_key "solid_queue_blocked_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_claimed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_failed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_ready_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_recurring_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_scheduled_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "stock_levels", "items"
  add_foreign_key "stock_levels", "locations"
  add_foreign_key "stock_movements", "items"
  add_foreign_key "stock_movements", "locations"
  add_foreign_key "stock_movements", "people", column: "recorded_by_id", on_delete: :nullify
  add_foreign_key "stock_movements", "people", on_delete: :nullify
  add_foreign_key "stock_movements", "stock_movements", column: "reverses_id"
  add_foreign_key "teams", "team_types"
  add_foreign_key "teams", "teams", column: "parent_id"
  add_foreign_key "teams", "teams", column: "parent_team_id"
  add_foreign_key "time_clock_periods", "teams"
  add_foreign_key "time_clock_punches", "people"
  add_foreign_key "time_clock_punches", "time_clock_periods"
  add_foreign_key "transactions", "accounts"
end
