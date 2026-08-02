module Sync
  # Orchestrates a full sync: verify the connection, then import parents
  # before children so foreign keys always resolve.
  class Runner
    def initialize(client: MythicPsa::Client.new, skip_inactive_organizations: false)
      @client = client
      @skip_inactive_organizations = skip_inactive_organizations
    end

    # Raises MythicPsa::AuthenticationError (and writes nothing) if the
    # connection test fails. Raises MythicPsa::ApiError if a resource sync
    # hits an unrecoverable API error after retries are exhausted.
    def call
      started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      account = client.test_connection!

      company_sync = CompanySync.new(client: client, skip_inactive: skip_inactive_organizations)
      company_result = company_sync.call
      filtered_organization_ids = company_sync.skipped_external_ids

      results = [
        company_result,
        ContactSync.new(client: client, filtered_organization_ids: filtered_organization_ids).call,
        DeviceSync.new(client: client, filtered_organization_ids: filtered_organization_ids).call,
        AgreementSync.new(client: client, filtered_organization_ids: filtered_organization_ids).call
      ]

      duration = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at
      Summary.new(account: account, results: results, duration: duration)
    end

    private

    attr_reader :client, :skip_inactive_organizations
  end
end
