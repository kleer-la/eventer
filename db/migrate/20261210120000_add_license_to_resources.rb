# frozen_string_literal: true

# A Creative Commons license per resource, shown with the credits (#248).
class AddLicenseToResources < ActiveRecord::Migration[8.1]
  def change
    add_column :resources, :license, :string
  end
end
