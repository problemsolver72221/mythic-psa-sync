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

ActiveRecord::Schema[7.2].define(version: 2026_08_01_122152) do
  create_table "agreements", force: :cascade do |t|
    t.integer "company_id", null: false
    t.string "source", default: "mythic_psa", null: false
    t.string "external_id", null: false
    t.string "name", null: false
    t.string "agreement_type"
    t.decimal "monthly_cost", precision: 10, scale: 2
    t.boolean "active", default: true, null: false
    t.datetime "archived_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["company_id"], name: "index_agreements_on_company_id"
    t.index ["source", "external_id"], name: "index_agreements_on_source_and_external_id", unique: true
  end

  create_table "companies", force: :cascade do |t|
    t.string "source", default: "mythic_psa", null: false
    t.string "external_id", null: false
    t.string "name", null: false
    t.string "city"
    t.string "state"
    t.boolean "active", default: true, null: false
    t.datetime "archived_at"
    t.string "external_ref"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["source", "external_id"], name: "index_companies_on_source_and_external_id", unique: true
  end

  create_table "contacts", force: :cascade do |t|
    t.integer "company_id", null: false
    t.string "source", default: "mythic_psa", null: false
    t.string "external_id", null: false
    t.string "name", null: false
    t.string "email"
    t.string "role"
    t.boolean "active", default: true, null: false
    t.datetime "archived_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["company_id"], name: "index_contacts_on_company_id"
    t.index ["source", "external_id"], name: "index_contacts_on_source_and_external_id", unique: true
  end

  create_table "devices", force: :cascade do |t|
    t.integer "company_id", null: false
    t.string "source", default: "mythic_psa", null: false
    t.string "external_id", null: false
    t.string "name", null: false
    t.string "device_type"
    t.string "serial_number"
    t.string "status"
    t.datetime "last_seen_at"
    t.datetime "archived_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["company_id"], name: "index_devices_on_company_id"
    t.index ["source", "external_id"], name: "index_devices_on_source_and_external_id", unique: true
  end

  add_foreign_key "agreements", "companies"
  add_foreign_key "contacts", "companies"
  add_foreign_key "devices", "companies"
end
