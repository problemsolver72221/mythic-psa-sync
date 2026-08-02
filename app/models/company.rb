class Company < ApplicationRecord
  has_many :contacts, dependent: :destroy
  has_many :devices, dependent: :destroy
  has_many :agreements, dependent: :destroy

  validates :external_id, presence: true, uniqueness: { scope: :source }
  validates :name, presence: true

  scope :active, -> { where(active: true) }
  scope :archived, -> { where.not(archived_at: nil) }
  scope :not_archived, -> { where(archived_at: nil) }

  def archived?
    archived_at.present?
  end
end
