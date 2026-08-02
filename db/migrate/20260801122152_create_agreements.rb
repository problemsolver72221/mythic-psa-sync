class CreateAgreements < ActiveRecord::Migration[7.2]
  def change
    create_table :agreements do |t|
      t.references :company, null: false, foreign_key: true
      t.string :source, null: false, default: "mythic_psa"
      t.string :external_id, null: false
      t.string :name, null: false
      t.string :agreement_type
      t.decimal :monthly_cost, precision: 10, scale: 2
      t.boolean :active, null: false, default: true
      t.datetime :archived_at

      t.timestamps
    end
    add_index :agreements, [ :source, :external_id ], unique: true
  end
end
