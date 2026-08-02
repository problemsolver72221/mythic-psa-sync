namespace :mythic_psa do
  desc "Sync organizations, contacts, configurations, and agreements from MythicPSA"
  task sync: :environment do
    skip_inactive = ActiveModel::Type::Boolean.new.cast(ENV["MYTHIC_PSA_SKIP_INACTIVE_ORGS"])
    runner = Sync::Runner.new(skip_inactive_organizations: skip_inactive)

    begin
      summary = runner.call
    rescue MythicPsa::AuthenticationError => e
      warn "Connection test failed -- aborting before writing any data: #{e.message}"
      exit 1
    rescue MythicPsa::ApiError => e
      warn "Sync aborted due to an unrecoverable MythicPSA API error: #{e.message}"
      exit 1
    end

    puts summary
    exit 1 unless summary.success?
  end
end
