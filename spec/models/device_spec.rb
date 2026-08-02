require "rails_helper"

RSpec.describe Device, type: :model do
  it "has a valid factory" do
    expect(build(:device)).to be_valid
  end

  describe "validations" do
    subject { build(:device) }

    it { is_expected.to validate_presence_of(:external_id) }
    it { is_expected.to validate_presence_of(:name) }

    it "requires external_id to be unique within the same source" do
      create(:device, external_id: "cfg_1", source: "mythic_psa")
      duplicate = build(:device, external_id: "cfg_1", source: "mythic_psa")

      expect(duplicate).not_to be_valid
    end
  end

  describe "associations" do
    it { is_expected.to belong_to(:company) }
  end

  describe "#archived?" do
    it "is true once archived_at is set" do
      expect(build(:device, archived_at: Time.current)).to be_archived
      expect(build(:device, archived_at: nil)).not_to be_archived
    end
  end
end
