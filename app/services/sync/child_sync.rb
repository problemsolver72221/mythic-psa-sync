module Sync
  # Base for syncs whose records belong to an organization (contacts,
  # devices, agreements). Adds the ability to cleanly skip records that
  # belong to an organization that was itself intentionally filtered out
  # (e.g. by CompanySync's skip_inactive option), so that "parent wasn't
  # synced on purpose" reports as skipped rather than a data-integrity
  # failure. A record whose organization_id matches nothing at all -- not
  # even a filtered one -- still fails loudly, since that indicates a real
  # inconsistency in the upstream data.
  class ChildSync < BaseSync
    def initialize(client:, filtered_organization_ids: Set.new)
      super(client: client)
      @filtered_organization_ids = filtered_organization_ids
    end

    private

    attr_reader :filtered_organization_ids

    def skip?(raw)
      filtered_organization_ids.include?(raw["organization_id"])
    end
  end
end
