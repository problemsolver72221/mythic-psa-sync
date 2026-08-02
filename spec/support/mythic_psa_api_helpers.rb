module MythicPsaApiHelpers
  BASE_URL = MythicPsa::Client::DEFAULT_BASE_URL

  def json_headers
    { "Content-Type" => "application/json" }
  end

  def stub_me(body: { "status" => "ok", "account" => { "id" => "acct_1", "name" => "Test Account" } })
    stub_request(:get, "#{BASE_URL}/api/v1/me").to_return(status: 200, body: body.to_json, headers: json_headers)
  end

  def stub_me_auth_failure(message: "invalid or missing api key")
    stub_request(:get, "#{BASE_URL}/api/v1/me")
      .to_return(status: 200, body: { status: "error", message: message }.to_json, headers: json_headers)
  end

  # pages: an array of arrays of raw record hashes; each inner array becomes
  # one page of the paginated response, wired together with next_cursor.
  def stub_list(endpoint, pages)
    total = pages.flatten(1).size
    cursor = nil

    pages.each_with_index do |records, index|
      next_cursor = index == pages.length - 1 ? nil : "cursor_#{index + 1}"
      query = cursor ? { limit: 100, cursor: cursor } : { limit: 100 }

      stub_request(:get, "#{BASE_URL}/api/v1/#{endpoint}")
        .with(query: query)
        .to_return(
          status: 200,
          body: { data: records, next_cursor: next_cursor, total: total }.to_json,
          headers: json_headers
        )

      cursor = next_cursor
    end
  end

  def mythic_org(id:, name: "Acme Co", city: "Austin", state: "TX", active: true, external_ref: "MYT-1000")
    { "id" => id, "name" => name, "city" => city, "state" => state, "active" => active, "external_ref" => external_ref }
  end

  def mythic_contact(id:, organization_id:, name: "Jane Doe", email: "jane@example.com", role: "primary", active: true)
    {
      "id" => id, "organization_id" => organization_id, "name" => name,
      "email" => email, "role" => role, "active" => active
    }
  end

  def mythic_configuration(
    id:, organization_id:, name: "SERVER-0001", configuration_type: "Server",
    serial_number: "ABC123", status: "active", last_seen_at: "2025-07-13T17:52:09Z"
  )
    {
      "id" => id, "organization_id" => organization_id, "name" => name,
      "configuration_type" => configuration_type, "serial_number" => serial_number,
      "status" => status, "last_seen_at" => last_seen_at
    }
  end

  def mythic_agreement(id:, organization_id:, name: "Managed Services Agreement", type: "Managed Services", monthly_cost: "1500", active: true)
    {
      "id" => id, "organization_id" => organization_id, "name" => name,
      "type" => type, "monthly_cost" => monthly_cost, "active" => active
    }
  end
end

RSpec.configure do |config|
  config.include MythicPsaApiHelpers
end
