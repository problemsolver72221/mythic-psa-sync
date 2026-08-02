module Sync
  class AgreementSync < ChildSync
    private

    def resource_name
      "agreements"
    end

    def endpoint_path
      "/api/v1/agreements"
    end

    def model_class
      Agreement
    end

    def map_attributes(raw)
      {
        company_id: company_id_for!(raw.fetch("organization_id")),
        name: raw.fetch("name"),
        agreement_type: raw["type"],
        monthly_cost: raw["monthly_cost"],
        active: raw.fetch("active", true)
      }
    end
  end
end
