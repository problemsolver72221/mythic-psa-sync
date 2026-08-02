class Contact < ApplicationRecord
  belongs_to :company

  validates :external_id, presence: true, uniqueness: { scope: :source }
  validates :name, presence: true

  scope :not_archived, -> { where(archived_at: nil) }

  def archived?
    archived_at.present?
  end
end
