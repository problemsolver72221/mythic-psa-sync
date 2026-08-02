require "rails_helper"

RSpec.describe Agreement, type: :model do
  it "has a valid factory" do
    expect(build(:agreement)).to be_valid
  end

  describe "validations" do
    subject { build(:agreement) }

    it { is_expected.to validate_presence_of(:external_id) }
    it { is_expected.to validate_presence_of(:name) }

    it { is_expected.to validate_numericality_of(:monthly_cost).is_greater_than_or_equal_to(0) }

    it "requires external_id to be unique within the same source" do
      create(:agreement, external_id: "agr_1", source: "mythic_psa")
      duplicate = build(:agreement, external_id: "agr_1", source: "mythic_psa")

      expect(duplicate).not_to be_valid
    end
  end

  describe "associations" do
    it { is_expected.to belong_to(:company) }
  end

  describe "#archived?" do
    it "is true once archived_at is set" do
      expect(build(:agreement, archived_at: Time.current)).to be_archived
      expect(build(:agreement, archived_at: nil)).not_to be_archived
    end
  end
end
