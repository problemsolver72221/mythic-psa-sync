module Sync
  SOURCE = "mythic_psa".freeze

  # Raised when a child record (contact/device/agreement) references a
  # parent organization we don't have locally. Should only happen if the
  # upstream data is inconsistent, or organizations are being filtered out
  # (see CompanySync's skip_inactive option) -- either way it's reported as
  # a per-record failure rather than aborting the whole sync.
  class UnknownCompanyError < StandardError; end

  # Shared upsert/archive machinery for syncing one MythicPSA list endpoint
  # into one local model. Subclasses supply the endpoint, the model, and how
  # to map a raw API record onto model attributes; this class handles
  # pagination consumption, idempotent create-or-update, change detection,
  # per-record error isolation, and archiving records that disappeared
  # upstream.
  class BaseSync
    def initialize(client:)
      @client = client
      @result = Result.new(resource_name)
    end

    def call
      seen_external_ids = Set.new

      client.each_record(endpoint_path) do |raw|
        external_id = raw.fetch("id")
        seen_external_ids << external_id

        if skip?(raw)
          result.record_skipped!
          next
        end

        begin
          process_record(raw, external_id)
        rescue StandardError => e
          result.record_failed!(external_id, e.message)
        end
      end

      archive_missing(seen_external_ids)
      result
    end

    private

    attr_reader :client, :result

    def process_record(raw, external_id)
      record = model_class.find_or_initialize_by(source: SOURCE, external_id: external_id)
      was_new = record.new_record?

      record.assign_attributes(map_attributes(raw))
      record.archived_at = nil if record.archived_at.present?

      if was_new
        record.save!
        result.record_created!
      elsif record.changed?
        record.save!
        result.record_updated!
      else
        result.record_unchanged!
      end
    end

    # Anything still locally active that wasn't in this page-walk no longer
    # exists upstream -- soft-delete it rather than leaving stale data.
    def archive_missing(seen_external_ids)
      model_class
        .where(source: SOURCE, archived_at: nil)
        .where.not(external_id: seen_external_ids.to_a)
        .find_each do |record|
          record.update!(archived_at: Time.current)
          result.record_archived!
        end
    end

    # Override to intentionally exclude certain upstream records from local
    # storage (e.g. inactive organizations) without treating their absence
    # as a deletion.
    def skip?(_raw)
      false
    end

    def company_id_for!(organization_external_id)
      company_ids_by_external_id.fetch(organization_external_id) do
        raise UnknownCompanyError,
          "no local Company for MythicPSA organization_id=#{organization_external_id.inspect}"
      end
    end

    def company_ids_by_external_id
      @company_ids_by_external_id ||= Company.where(source: SOURCE).pluck(:external_id, :id).to_h
    end

    def resource_name
      raise NotImplementedError
    end

    def endpoint_path
      raise NotImplementedError
    end

    def model_class
      raise NotImplementedError
    end

    def map_attributes(_raw)
      raise NotImplementedError
    end
  end
end
