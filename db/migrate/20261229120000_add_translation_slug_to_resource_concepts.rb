# frozen_string_literal: true

# The slug of the same card in the other language, so the site can link both
# pages to each other (hreflang) and the language switch can land on the card.
class AddTranslationSlugToResourceConcepts < ActiveRecord::Migration[8.1]
  def change
    add_column :resource_concepts, :translation_slug, :string
  end
end
