FactoryBot.define do
  factory :agreement do
    company
    sequence(:external_id) { |n| "agr_#{n}" }
    sequence(:name) { |n| "Agreement #{n}" }
    agreement_type { "Managed Services" }
    monthly_cost { "1500.00" }
    active { true }
    archived_at { nil }
  end
end
