# frozen_string_literal: true

# One card of a "concepts" resource. The stage is free text; stages are read in
# the order of the first position of their concepts.
class ResourceConcept < ApplicationRecord
  LANGS = %w[es en].freeze
  # The text fields where [[slug]] or [[slug|texto]] links to another card of
  # the same resource and language; the site turns the mark into the link
  # (kleer-la/website17#433), the API sends the text as it is (#226).
  LINKABLE_FIELDS = %i[definition analogy misconception correction practice].freeze
  LINK_HINT = 'Enlace a otra ficha: [[slug]] muestra su nombre, [[slug|texto]] muestra el texto'
  MEDIA_HINT = 'Optional visual: Markdown or HTML, SVG and CSS. No scripts, frames, forms, ' \
               'event handlers (onclick…) or javascript: links'
  TRANSLATION_HINT = 'Slug of this card in the other language; both cards get paired. Empty -> none'
  LINK_MARK = /\[\[([^\]|]+)(?:\|[^\]]*)?\]\]/
  # The site renders media as is, Markdown first (#245): what it renders is
  # what MediaHtmlPolicy checks.
  MEDIA_MARKDOWN = Redcarpet::Markdown.new(Redcarpet::Render::HTML.new(hard_wrap: true), autolink: true)

  belongs_to :resource, touch: true
  extend FriendlyId
  friendly_id :name, use: %i[slugged scoped], scope: %i[resource lang]

  validates :name, :stage, :definition, presence: true
  validates :lang, inclusion: { in: LANGS }
  # What search results show of a description (Article uses the same limit).
  validates :seo_description, length: { maximum: 160 }
  normalizes :seo_title, :seo_description, :translation_slug, with: ->(value) { value.strip.presence }
  validates :slug, uniqueness: { scope: %i[resource_id lang] }
  validate :related_concepts_exist
  validate :media_runs_no_code, if: :media_changed?
  validate :linked_concepts_exist, unless: :defer_link_check
  validate :translation_exists, unless: :defer_link_check
  # A pair is kept on both cards, so either side answers it: pairing, renaming
  # or deleting one side updates the other.
  after_save :pair_translation, if: -> { saved_change_to_translation_slug? || saved_change_to_slug? }
  after_destroy :unpair_translation

  # Loading several cards in one call, the links are checked once all of them
  # exist, so new cards can link to each other (ResourceConceptsWriteService).
  attr_accessor :defer_link_check

  def should_generate_new_friendly_id?
    slug.blank?
  end

  def resolve_friendly_id_conflict(candidates)
    candidates.first
  end

  # The slug repeats across languages, so the admin addresses a card by id.
  def to_param
    id&.to_s
  end

  def related
    related_slugs.to_s.split(',').map(&:strip).compact_blank
  end

  # The slugs a field links to; the slug of every card it links to, given none.
  def linked_slugs(field = nil)
    fields = field ? [field] : LINKABLE_FIELDS
    fields.flat_map { |f| public_send(f).to_s.scan(LINK_MARK).flatten.map(&:strip) }.uniq
  end

  def as_api_json
    as_json(only: %i[slug lang position name question stage definition analogy misconception
                     correction practice media seo_title seo_description translation_slug updated_at])
      .merge('related_slugs' => related)
  end

  def self.ransackable_attributes(_auth_object = nil)
    %w[lang name position slug stage resource_id]
  end

  def self.ransackable_associations(_auth_object = nil)
    []
  end

  def other_lang
    (LANGS - [lang]).first
  end

  # The cards of the other language of this resource.
  def translations
    ResourceConcept.where(resource_id:, lang: other_lang)
  end

  private

  def translation_exists
    return if translation_slug.nil? || resource.nil? || translations.exists?(slug: translation_slug)

    errors.add(:translation_slug, "no es un concepto de este recurso en '#{other_lang}': #{translation_slug}")
  end

  # The card it was paired with lets go, the new one points back, and a card of
  # this language that pointed to the new one lets go of it.
  def pair_translation
    release_old_translation
    return if translation_slug.nil?

    translations.where(slug: translation_slug).update_all(translation_slug: slug, updated_at: Time.current)
    ResourceConcept.where(resource_id:, lang:, translation_slug:).where.not(id:).update_all(translation_slug: nil)
  end

  def release_old_translation
    old_translation, = saved_change_to_translation_slug
    return if old_translation.nil?

    old_slug, = saved_change_to_slug
    translations.where(slug: old_translation, translation_slug: [slug, old_slug].compact)
                .update_all(translation_slug: nil)
  end

  def unpair_translation
    translations.where(translation_slug: slug).update_all(translation_slug: nil)
  end

  def related_concepts_exist
    return if related.empty? || resource.nil?

    known = ResourceConcept.where(resource_id:, lang:).pluck(:slug)
    missing = related - known - [slug]
    return if missing.empty?

    errors.add(:related_slugs, "no son conceptos de este recurso en '#{lang}': #{missing.join(', ')}")
  end

  def linked_concepts_exist
    return if resource.nil? || linked_slugs.empty?

    known = ResourceConcept.where(resource_id:, lang:).pluck(:slug) + [slug]
    LINKABLE_FIELDS.each do |field|
      missing = linked_slugs(field) - known
      next if missing.empty?

      errors.add(field, "enlaza a conceptos que no son de este recurso en '#{lang}': #{missing.join(', ')}")
    end
  end

  def media_runs_no_code
    return if media.blank?

    MediaHtmlPolicy.violations(MEDIA_MARKDOWN.render(media)).each do |problem|
      errors.add(:media, "cannot have #{problem}")
    end
  end
end
