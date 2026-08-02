class Agreement < ApplicationRecord
  belongs_to :company

  validates :external_id, presence: true, uniqueness: { scope: :source }
  validates :name, presence: true
  validates :monthly_cost, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true

  scope :not_archived, -> { where(archived_at: nil) }

  def archived?
    archived_at.present?
  end
end
