class CreateTranscriptions < ActiveRecord::Migration[8.1]
  def change
    create_table :transcriptions do |t|
      t.string :status, null: false, default: "queued"
      t.boolean :speakers, null: false, default: false
      t.float :duration
      t.text :text
      t.json :words, null: false, default: []
      t.json :turns, null: false, default: []
      t.text :error
      t.timestamps
    end
  end
end
