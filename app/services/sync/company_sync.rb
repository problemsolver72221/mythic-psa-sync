module Sync
  class CompanySync < BaseSync
    attr_reader :skipped_external_ids

    def initialize(client:, skip_inactive: false)
      super(client: client)
      @skip_inactive = skip_inactive
      @skipped_external_ids = Set.new
    end

    private

    def resource_name
      "companies"
    end

    def endpoint_path
      "/api/v1/organizations"
    end

    def model_class
      Company
    end

    def skip?(raw)
      return false unless @skip_inactive
      return false unless raw["active"] == false

      @skipped_external_ids << raw.fetch("id")
      true
    end

    def map_attributes(raw)
      {
        name: raw.fetch("name"),
        city: raw["city"],
        state: raw["state"],
        active: raw.fetch("active", true),
        external_ref: raw["external_ref"]
      }
    end
  end
end
