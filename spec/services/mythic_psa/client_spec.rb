require "rails_helper"

RSpec.describe MythicPsa::Client do
  let(:base_url) { "https://mythic-psa-mock.example" }
  let(:api_key) { "test_key" }
  let(:sleeps) { [] }
  # A no-op sleeper that just records the delay it was asked for, so specs
  # exercising retry/backoff run instantly instead of actually sleeping.
  let(:sleeper) { ->(seconds) { sleeps << seconds } }

  subject(:client) do
    described_class.new(base_url: base_url, api_key: api_key, max_attempts: 3, logger: nil, sleeper: sleeper)
  end

  describe "#test_connection!" do
    it "returns the account when the API reports ok" do
      stub_request(:get, "#{base_url}/api/v1/me")
        .with(headers: { "X-Api-Key" => api_key })
        .to_return(
          status: 200,
          body: { status: "ok", account: { "id" => "acct_1", "name" => "Acme" } }.to_json,
          headers: { "Content-Type" => "application/json" }
        )

      expect(client.test_connection!).to eq({ "id" => "acct_1", "name" => "Acme" })
    end

    it "raises AuthenticationError on a proper 401" do
      stub_request(:get, "#{base_url}/api/v1/me")
        .to_return(
          status: 401,
          body: { status: "error", message: "invalid or missing api key" }.to_json,
          headers: { "Content-Type" => "application/json" }
        )

      expect { client.test_connection! }.to raise_error(MythicPsa::AuthenticationError, /invalid or missing api key/)
    end

    it "raises AuthenticationError when the API reports an error inside a 200 (observed live quirk)" do
      # MythicPSA's real /api/v1/me endpoint returns HTTP 200 even for a bad
      # key, with the failure only visible in the JSON body -- the client
      # must not trust the HTTP status alone.
      stub_request(:get, "#{base_url}/api/v1/me")
        .to_return(
          status: 200,
          body: { status: "error", message: "invalid or missing api key" }.to_json,
          headers: { "Content-Type" => "application/json" }
        )

      expect { client.test_connection! }.to raise_error(MythicPsa::AuthenticationError, /invalid or missing api key/)
    end

    it "does not retry authentication failures" do
      stub = stub_request(:get, "#{base_url}/api/v1/me")
        .to_return(status: 401, body: { status: "error", message: "nope" }.to_json,
                    headers: { "Content-Type" => "application/json" })

      expect { client.test_connection! }.to raise_error(MythicPsa::AuthenticationError)
      expect(stub).to have_been_requested.times(1)
    end
  end

  describe "#each_record" do
    let(:path) { "/api/v1/organizations" }

    def page_body(data, next_cursor)
      { data: data, next_cursor: next_cursor, total: 8 }.to_json
    end

    it "follows next_cursor across every page" do
      stub_request(:get, "#{base_url}#{path}")
        .with(query: { limit: 100 })
        .to_return(status: 200, body: page_body([ { "id" => "org_1" } ], "cursor_2"),
                    headers: { "Content-Type" => "application/json" })

      stub_request(:get, "#{base_url}#{path}")
        .with(query: { limit: 100, cursor: "cursor_2" })
        .to_return(status: 200, body: page_body([ { "id" => "org_2" } ], "cursor_3"),
                    headers: { "Content-Type" => "application/json" })

      stub_request(:get, "#{base_url}#{path}")
        .with(query: { limit: 100, cursor: "cursor_3" })
        .to_return(status: 200, body: page_body([ { "id" => "org_3" } ], nil),
                    headers: { "Content-Type" => "application/json" })

      ids = client.each_record(path).map { |r| r["id"] }
      expect(ids).to eq(%w[org_1 org_2 org_3])
    end

    it "stops as soon as next_cursor is blank" do
      stub_request(:get, "#{base_url}#{path}")
        .with(query: { limit: 100 })
        .to_return(status: 200, body: page_body([ { "id" => "org_1" } ], ""),
                    headers: { "Content-Type" => "application/json" })

      expect(client.each_record(path).to_a.size).to eq(1)
    end

    it "sends the API key and optional scenario header on every page" do
      scenario_client = described_class.new(
        base_url: base_url, api_key: api_key, scenario: "deletions",
        max_attempts: 3, logger: nil, sleeper: sleeper
      )

      req = stub_request(:get, "#{base_url}#{path}")
        .with(query: { limit: 100 }, headers: { "X-Api-Key" => api_key, "X-Mythic-Scenario" => "deletions" })
        .to_return(status: 200, body: page_body([], nil), headers: { "Content-Type" => "application/json" })

      scenario_client.each_record(path).to_a
      expect(req).to have_been_requested
    end

    it "retries on 429 honoring the Retry-After header, then succeeds" do
      stub_request(:get, "#{base_url}#{path}")
        .with(query: { limit: 100 })
        .to_return(
          { status: 429, body: { status: "error", message: "rate limit exceeded; retry after 1s" }.to_json,
            headers: { "Content-Type" => "application/json", "Retry-After" => "1" } },
          { status: 200, body: page_body([ { "id" => "org_1" } ], nil), headers: { "Content-Type" => "application/json" } }
        )

      ids = client.each_record(path).map { |r| r["id"] }

      expect(ids).to eq([ "org_1" ])
      expect(sleeps).to eq([ 1.0 ])
    end

    it "retries on a transient 500 with exponential backoff, then succeeds" do
      stub_request(:get, "#{base_url}#{path}")
        .with(query: { limit: 100 })
        .to_return(
          { status: 500, body: "boom" },
          { status: 200, body: page_body([ { "id" => "org_1" } ], nil), headers: { "Content-Type" => "application/json" } }
        )

      ids = client.each_record(path).map { |r| r["id"] }

      expect(ids).to eq([ "org_1" ])
      expect(sleeps).to eq([ 0.5 ])
    end

    it "retries on a connection failure, then succeeds" do
      stub_request(:get, "#{base_url}#{path}")
        .with(query: { limit: 100 })
        .to_raise(Faraday::ConnectionFailed)
        .then
        .to_return(status: 200, body: page_body([ { "id" => "org_1" } ], nil),
                    headers: { "Content-Type" => "application/json" })

      ids = client.each_record(path).map { |r| r["id"] }
      expect(ids).to eq([ "org_1" ])
    end

    it "gives up and raises TransientApiError after max_attempts" do
      stub_request(:get, "#{base_url}#{path}")
        .with(query: { limit: 100 })
        .to_return(status: 503, body: "unavailable")

      expect { client.each_record(path).to_a }.to raise_error(MythicPsa::TransientApiError)
      expect(sleeps.size).to eq(2) # 3 attempts, 2 waits in between
    end

    it "raises ApiError immediately (no retries) on a non-retryable 4xx" do
      stub = stub_request(:get, "#{base_url}#{path}")
        .with(query: { limit: 100 })
        .to_return(status: 400, body: { status: "error", message: "invalid cursor" }.to_json,
                    headers: { "Content-Type" => "application/json" })

      expect { client.each_record(path).to_a }.to raise_error(MythicPsa::ApiError, /invalid cursor/)
      expect(stub).to have_been_requested.times(1)
    end
  end
end
