require "rails_helper"

RSpec.describe Company, type: :model do
  it "has a valid factory" do
    expect(build(:company)).to be_valid
  end

  describe "validations" do
    subject { build(:company) }

    it { is_expected.to validate_presence_of(:external_id) }
    it { is_expected.to validate_presence_of(:name) }

    it "requires external_id to be unique within the same source" do
      create(:company, external_id: "org_1", source: "mythic_psa")
      duplicate = build(:company, external_id: "org_1", source: "mythic_psa")

      expect(duplicate).not_to be_valid
      expect(duplicate.errors[:external_id]).to be_present
    end

    it "allows the same external_id across different sources" do
      create(:company, external_id: "org_1", source: "mythic_psa")
      other_source = build(:company, external_id: "org_1", source: "some_other_psa")

      expect(other_source).to be_valid
    end
  end

  describe "associations" do
    it { is_expected.to have_many(:contacts).dependent(:destroy) }
    it { is_expected.to have_many(:devices).dependent(:destroy) }
    it { is_expected.to have_many(:agreements).dependent(:destroy) }
  end

  describe "scopes" do
    it "distinguishes archived from active records" do
      archived = create(:company, archived_at: Time.current)
      live = create(:company, archived_at: nil)

      expect(Company.archived).to contain_exactly(archived)
      expect(Company.not_archived).to contain_exactly(live)
    end
  end

  describe "#archived?" do
    it "is true once archived_at is set" do
      expect(build(:company, archived_at: Time.current)).to be_archived
      expect(build(:company, archived_at: nil)).not_to be_archived
    end
  end
end
