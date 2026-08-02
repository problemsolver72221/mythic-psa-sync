module Sync
  # Tally of what happened to one resource type during a sync run.
  class Result
    attr_reader :resource, :created, :updated, :unchanged, :archived, :skipped, :failed, :errors

    def initialize(resource)
      @resource = resource
      @created = 0
      @updated = 0
      @unchanged = 0
      @archived = 0
      @skipped = 0
      @failed = 0
      @errors = []
    end

    def record_created!
      @created += 1
    end

    def record_updated!
      @updated += 1
    end

    def record_unchanged!
      @unchanged += 1
    end

    def record_archived!
      @archived += 1
    end

    def record_skipped!
      @skipped += 1
    end

    def record_failed!(external_id, message)
      @failed += 1
      @errors << { external_id: external_id, message: message }
    end

    def total_seen
      created + updated + unchanged + skipped + failed
    end

    def to_h
      {
        resource: resource,
        created: created,
        updated: updated,
        unchanged: unchanged,
        archived: archived,
        skipped: skipped,
        failed: failed,
        errors: errors
      }
    end
  end
end
