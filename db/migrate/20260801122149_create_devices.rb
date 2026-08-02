class CreateDevices < ActiveRecord::Migration[7.2]
  def change
    create_table :devices do |t|
      t.references :company, null: false, foreign_key: true
      t.string :source, null: false, default: "mythic_psa"
      t.string :external_id, null: false
      t.string :name, null: false
      t.string :device_type
      t.string :serial_number
      t.string :status
      t.datetime :last_seen_at
      t.datetime :archived_at

      t.timestamps
    end
    add_index :devices, [ :source, :external_id ], unique: true
  end
end
