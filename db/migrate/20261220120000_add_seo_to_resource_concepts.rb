# frozen_string_literal: true

# A card's own title and description for search results. Empty, the site
# builds them from the name and the definition.
class AddSeoToResourceConcepts < ActiveRecord::Migration[8.1]
  def change
    add_column :resource_concepts, :seo_title, :string
    add_column :resource_concepts, :seo_description, :string
  end
end
