class CreateCompanies < ActiveRecord::Migration[7.2]
  def change
    create_table :companies do |t|
      t.string :source, null: false, default: "mythic_psa"
      t.string :external_id, null: false
      t.string :name, null: false
      t.string :city
      t.string :state
      t.boolean :active, null: false, default: true
      t.datetime :archived_at
      t.string :external_ref

      t.timestamps
    end
    add_index :companies, [ :source, :external_id ], unique: true
  end
end
