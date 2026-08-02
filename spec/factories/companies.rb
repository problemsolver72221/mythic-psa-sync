FactoryBot.define do
  factory :company do
    sequence(:external_id) { |n| "org_#{n}" }
    sequence(:name) { |n| "Company #{n}" }
    city { "Austin" }
    state { "TX" }
    active { true }
    archived_at { nil }
    external_ref { "MYT-1000" }
  end
end
