# frozen_string_literal: true

class CreateSolidOpsJobTables < ActiveRecord::Migration[7.1]
  def change
    create_table :solid_ops_job_failures do |t|
      t.string :active_job_id, null: false
      t.string :job_class, null: false
      t.string :queue_name
      t.integer :attempt, null: false
      t.string :exception_class, null: false
      t.text :message
      t.text :backtrace
      t.datetime :failed_at, null: false

      t.index %i[active_job_id attempt]
      t.index :failed_at
    end

    create_table :solid_ops_job_statuses do |t|
      t.string :active_job_id, null: false
      t.string :job_class, null: false
      t.string :state, null: false
      t.bigint :progress, null: false, default: 0
      t.bigint :total
      t.string :message
      t.timestamps

      t.index :active_job_id, unique: true
      t.index :updated_at
    end

    create_table :solid_ops_unique_locks do |t|
      t.string :digest, null: false, limit: 64
      t.string :active_job_id, null: false
      t.string :job_class, null: false
      t.datetime :expires_at, null: false
      t.datetime :created_at, null: false

      t.index :digest, unique: true
      t.index :expires_at
    end
  end
end
