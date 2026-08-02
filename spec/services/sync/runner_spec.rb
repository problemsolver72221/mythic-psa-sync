require "rails_helper"

RSpec.describe Sync::Runner do
  let(:client) do
    MythicPsa::Client.new(base_url: MythicPsaApiHelpers::BASE_URL, api_key: "test_key", sleeper: ->(_seconds) { })
  end

  def resource_result(summary, name)
    summary.results.find { |r| r.resource == name }
  end

  describe "connection test" do
    it "aborts before writing any data when the connection test fails" do
      stub_me_auth_failure

      expect { described_class.new(client: client).call }.to raise_error(MythicPsa::AuthenticationError)

      expect(Company.count).to eq(0)
      expect(WebMock).not_to have_requested(:get, /organizations|contacts|configurations|agreements/)
    end
  end

  describe "a full sync" do
    before do
      stub_me
      stub_list("organizations", [ [ mythic_org(id: "org_1") ] ])
      stub_list("contacts", [ [ mythic_contact(id: "con_1", organization_id: "org_1") ] ])
      stub_list("configurations", [ [ mythic_configuration(id: "cfg_1", organization_id: "org_1") ] ])
      stub_list("agreements", [ [ mythic_agreement(id: "agr_1", organization_id: "org_1") ] ])
    end

    it "imports every resource and attaches children to the right company" do
      summary = described_class.new(client: client).call

      company = Company.find_by(external_id: "org_1")
      expect(company).to be_present
      expect(Contact.sole.company).to eq(company)
      expect(Device.sole.company).to eq(company)
      expect(Agreement.sole.company).to eq(company)

      created = summary.results.to_h { |r| [ r.resource, r.created ] }
      expect(created).to eq("companies" => 1, "contacts" => 1, "devices" => 1, "agreements" => 1)
    end
  end

  describe "pagination" do
    it "imports every record across multiple pages, not just the first" do
      stub_me
      stub_list("organizations", [ [ mythic_org(id: "org_1") ], [ mythic_org(id: "org_2") ], [ mythic_org(id: "org_3") ] ])
      stub_list("contacts", [ [] ])
      stub_list("configurations", [ [] ])
      stub_list("agreements", [ [] ])

      described_class.new(client: client).call

      expect(Company.pluck(:external_id)).to contain_exactly("org_1", "org_2", "org_3")
    end
  end

  describe "idempotency" do
    before do
      stub_me
      stub_list("organizations", [ [ mythic_org(id: "org_1", city: "Austin") ] ])
      stub_list("contacts", [ [ mythic_contact(id: "con_1", organization_id: "org_1") ] ])
      stub_list("configurations", [ [ mythic_configuration(id: "cfg_1", organization_id: "org_1") ] ])
      stub_list("agreements", [ [ mythic_agreement(id: "agr_1", organization_id: "org_1") ] ])
    end

    it "creates nothing new and reports unchanged when run twice with unchanged data" do
      described_class.new(client: client).call
      summary2 = described_class.new(client: client).call

      expect(Company.count).to eq(1)
      expect(Contact.count).to eq(1)
      expect(Device.count).to eq(1)
      expect(Agreement.count).to eq(1)

      created = summary2.results.map(&:created)
      unchanged = summary2.results.to_h { |r| [ r.resource, r.unchanged ] }
      expect(created).to all(eq(0))
      expect(unchanged).to eq("companies" => 1, "contacts" => 1, "devices" => 1, "agreements" => 1)
    end

    it "updates only records whose fields actually changed upstream" do
      described_class.new(client: client).call

      stub_list("organizations", [ [ mythic_org(id: "org_1", city: "Dallas") ] ])
      summary2 = described_class.new(client: client).call

      expect(Company.find_by(external_id: "org_1").city).to eq("Dallas")

      companies_result = resource_result(summary2, "companies")
      expect(companies_result.updated).to eq(1)
      expect(companies_result.unchanged).to eq(0)

      # untouched resources in the second run are still reported unchanged
      expect(resource_result(summary2, "contacts").unchanged).to eq(1)
    end
  end

  describe "resilience" do
    it "recovers from a rate-limited request and still completes the sync" do
      stub_me
      stub_request(:get, "#{MythicPsaApiHelpers::BASE_URL}/api/v1/organizations")
        .with(query: { limit: 100 })
        .to_return(
          { status: 429, body: { status: "error", message: "rate limit exceeded; retry after 1s" }.to_json,
            headers: json_headers.merge("Retry-After" => "0") },
          { status: 200, body: { data: [ mythic_org(id: "org_1") ], next_cursor: nil, total: 1 }.to_json, headers: json_headers }
        )
      stub_list("contacts", [ [] ])
      stub_list("configurations", [ [] ])
      stub_list("agreements", [ [] ])

      summary = described_class.new(client: client).call

      expect(Company.count).to eq(1)
      expect(summary.success?).to be true
    end

    it "recovers from an intermittent 500 from a downstream resource" do
      stub_me
      stub_list("organizations", [ [ mythic_org(id: "org_1") ] ])
      stub_request(:get, "#{MythicPsaApiHelpers::BASE_URL}/api/v1/agreements")
        .with(query: { limit: 100 })
        .to_return(
          { status: 500, body: "internal server error" },
          { status: 200, body: { data: [ mythic_agreement(id: "agr_1", organization_id: "org_1") ], next_cursor: nil, total: 1 }.to_json,
            headers: json_headers }
        )
      stub_list("contacts", [ [] ])
      stub_list("configurations", [ [] ])

      summary = described_class.new(client: client).call

      expect(Agreement.count).to eq(1)
      expect(summary.success?).to be true
    end

    it "surfaces an unrecoverable API error instead of silently producing a partial sync" do
      stub_me
      stub_list("organizations", [ [ mythic_org(id: "org_1") ] ])
      stub_request(:get, "#{MythicPsaApiHelpers::BASE_URL}/api/v1/contacts")
        .with(query: { limit: 100 })
        .to_return(status: 503, body: "still down")
      stub_list("configurations", [ [] ])
      stub_list("agreements", [ [] ])

      expect { described_class.new(client: client).call }.to raise_error(MythicPsa::TransientApiError)
      # companies synced fine before the failure -- partial, visible progress rather than silent data loss
      expect(Company.count).to eq(1)
    end
  end

  describe "archive on delete (bonus)" do
    it "archives a device that disappeared upstream, and reactivates it if it reappears" do
      stub_me
      stub_list("organizations", [ [ mythic_org(id: "org_1") ] ])
      stub_list("contacts", [ [] ])
      stub_list("configurations", [ [
        mythic_configuration(id: "cfg_1", organization_id: "org_1"),
        mythic_configuration(id: "cfg_2", organization_id: "org_1")
      ] ])
      stub_list("agreements", [ [] ])
      described_class.new(client: client).call
      expect(Device.count).to eq(2)

      stub_list("configurations", [ [ mythic_configuration(id: "cfg_1", organization_id: "org_1") ] ])
      summary2 = described_class.new(client: client).call

      cfg2 = Device.find_by(external_id: "cfg_2")
      expect(cfg2.archived_at).to be_present
      expect(resource_result(summary2, "devices").archived).to eq(1)

      stub_list("configurations", [ [
        mythic_configuration(id: "cfg_1", organization_id: "org_1"),
        mythic_configuration(id: "cfg_2", organization_id: "org_1")
      ] ])
      described_class.new(client: client).call
      expect(cfg2.reload.archived_at).to be_nil
    end
  end

  describe "skip inactive organizations (bonus)" do
    it "excludes inactive organizations and their children when enabled, without treating them as failures" do
      stub_me
      stub_list("organizations", [ [ mythic_org(id: "org_1", active: true), mythic_org(id: "org_2", active: false) ] ])
      stub_list("contacts", [ [
        mythic_contact(id: "con_1", organization_id: "org_1"),
        mythic_contact(id: "con_2", organization_id: "org_2")
      ] ])
      stub_list("configurations", [ [] ])
      stub_list("agreements", [ [] ])

      summary = described_class.new(client: client, skip_inactive_organizations: true).call

      expect(Company.pluck(:external_id)).to eq([ "org_1" ])
      expect(Contact.pluck(:external_id)).to eq([ "con_1" ])

      expect(resource_result(summary, "companies").skipped).to eq(1)
      contacts_result = resource_result(summary, "contacts")
      expect(contacts_result.skipped).to eq(1)
      expect(contacts_result.failed).to eq(0)
    end

    it "syncs inactive organizations by default" do
      stub_me
      stub_list("organizations", [ [ mythic_org(id: "org_1", active: false) ] ])
      stub_list("contacts", [ [] ])
      stub_list("configurations", [ [] ])
      stub_list("agreements", [ [] ])

      described_class.new(client: client).call

      expect(Company.find_by(external_id: "org_1")).to be_present
    end
  end

  describe "per-record failure isolation" do
    it "reports a failure for an orphaned child record instead of aborting the whole sync" do
      stub_me
      stub_list("organizations", [ [ mythic_org(id: "org_1") ] ])
      stub_list("contacts", [ [
        mythic_contact(id: "con_1", organization_id: "org_1"),
        mythic_contact(id: "con_orphan", organization_id: "org_missing")
      ] ])
      stub_list("configurations", [ [] ])
      stub_list("agreements", [ [] ])

      summary = described_class.new(client: client).call

      expect(Contact.count).to eq(1)
      contacts_result = resource_result(summary, "contacts")
      expect(contacts_result.failed).to eq(1)
      expect(contacts_result.errors.first[:external_id]).to eq("con_orphan")
    end
  end
end
