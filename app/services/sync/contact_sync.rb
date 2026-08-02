module Sync
  class ContactSync < ChildSync
    private

    def resource_name
      "contacts"
    end

    def endpoint_path
      "/api/v1/contacts"
    end

    def model_class
      Contact
    end

    def map_attributes(raw)
      {
        company_id: company_id_for!(raw.fetch("organization_id")),
        name: raw.fetch("name"),
        email: raw["email"],
        role: raw["role"],
        active: raw.fetch("active", true)
      }
    end
  end
end
