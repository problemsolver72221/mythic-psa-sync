module Sync
  class DeviceSync < ChildSync
    private

    def resource_name
      "devices"
    end

    def endpoint_path
      "/api/v1/configurations"
    end

    def model_class
      Device
    end

    def map_attributes(raw)
      {
        company_id: company_id_for!(raw.fetch("organization_id")),
        name: raw.fetch("name"),
        device_type: raw["configuration_type"],
        serial_number: raw["serial_number"],
        status: raw["status"],
        last_seen_at: raw["last_seen_at"]
      }
    end
  end
end
