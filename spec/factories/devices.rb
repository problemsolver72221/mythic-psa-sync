FactoryBot.define do
  factory :device do
    company
    sequence(:external_id) { |n| "cfg_#{n}" }
    sequence(:name) { |n| "SERVER-#{n}" }
    device_type { "Server" }
    serial_number { "ABC123" }
    status { "active" }
    last_seen_at { Time.current }
    archived_at { nil }
  end
end
