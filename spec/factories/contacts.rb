FactoryBot.define do
  factory :contact do
    company
    sequence(:external_id) { |n| "con_#{n}" }
    sequence(:name) { |n| "Contact #{n}" }
    sequence(:email) { |n| "contact#{n}@example.com" }
    role { "primary" }
    active { true }
    archived_at { nil }
  end
end
