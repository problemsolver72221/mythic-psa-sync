module Sync
  # The end-of-run report: what account we synced, how long it took, and
  # per-resource created/updated/unchanged/archived/skipped/failed counts.
  class Summary
    attr_reader :account, :results, :duration

    def initialize(account:, results:, duration:)
      @account = account
      @results = results
      @duration = duration
    end

    def success?
      results.all? { |r| r.failed.zero? }
    end

    def to_h
      {
        account: account,
        duration_seconds: duration.round(2),
        resources: results.map(&:to_h)
      }
    end

    def to_s
      header = "MythicPSA sync summary -- account: #{account['name'] || account['id']} (#{duration.round(2)}s)"
      rows = results.map do |r|
        row = format(
          "  %-11s created=%-4d updated=%-4d unchanged=%-4d archived=%-4d skipped=%-4d failed=%-4d",
          r.resource, r.created, r.updated, r.unchanged, r.archived, r.skipped, r.failed
        )
        error_lines = r.errors.map { |e| "      ! #{e[:external_id]}: #{e[:message]}" }
        [ row, *error_lines ].join("\n")
      end

      [ header, *rows ].join("\n")
    end
  end
end
