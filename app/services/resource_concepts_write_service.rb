# frozen_string_literal: true

# Loads the cards of a concepts resource in one call: each entry is upserted by
# slug + lang (only the fields given are touched) or removed with _destroy.
# Everything runs in a savepoint that only survives a confirmed, error-free
# call, so a preview or one bad card saves nothing.
#
# related_slugs, translation_slug and the links marked in the text ([[slug]])
# are checked in a second pass, once every card of the call exists, so new
# cards can point at each other. new_slug renames a card and rewrites what points to it in the
# same language: related_slugs and the [[slug]] marks of every card.
class ResourceConceptsWriteService
  FIELDS = %i[position name question stage definition analogy misconception correction practice media
              seo_title seo_description].freeze
  LONG = %w[definition analogy misconception correction practice media].freeze

  def initialize(ability:, resource:, concepts:)
    @ability = ability
    @resource = resource
    @entries = Array(concepts).map { |entry| entry.to_h.symbolize_keys }
    @errors = []
    @results = []
    @renames = []
  end

  def call(confirm: false)
    return failure if refused?

    ResourceConcept.transaction(requires_new: true) do
      apply
      raise ActiveRecord::Rollback unless confirm && @errors.empty?
    end
    return failure if @errors.any?

    { status: confirm ? 'saved' : 'preview', resource: @resource.slug, concepts: @results, warnings: warnings,
      note: confirm ? nil : 'Nothing was saved. Call again with confirm=true to apply these changes.' }.compact
  end

  private

  def refused?
    @errors << 'Nothing to do: pass `concepts`, a list of cards.' if @entries.empty?
    @errors << 'Your role cannot edit resources.' unless @ability.can?(:update, Resource)
    @errors << 'Your role can delete concepts (_destroy) only while the resource is not published.' if refused_destroy?
    @errors.any?
  end

  def refused_destroy?
    @entries.any? { |e| e[:_destroy] } && !@ability.can?(:destroy, ResourceConcept.new(resource: @resource))
  end

  def apply
    pending = @entries.filter_map { |entry| upsert(entry) }
    pending.each { |concept, entry| relate(concept, entry) }
  end

  def upsert(entry)
    concept = find_concept(entry)
    return destroy(concept) if entry[:_destroy]
    return missing(concept, 'rename') if entry[:new_slug].present? && concept.new_record?
    return taken(concept, entry[:new_slug]) if taken?(concept, entry[:new_slug])

    action = concept.new_record? ? 'create' : 'update'
    concept.assign_attributes(entry.slice(*FIELDS))
    old_slug = rename(concept, entry[:new_slug]) if entry[:new_slug].present?
    concept.position = next_position(concept.lang) if concept.new_record? && entry[:position].nil?
    concept.defer_link_check = true
    return invalid(concept) unless concept.save

    result = { slug: concept.slug, lang: concept.lang, action:, changes: shown(concept.saved_changes) }
    result.merge!(action: 'rename', from: old_slug, renamed_in: repoint(concept, old_slug)) if old_slug
    @results << result
    [concept, entry]
  end

  # Gives the card its new slug, and its own marks pointing to itself; answers
  # the old slug.
  def rename(concept, new_slug)
    old_slug = concept.slug
    concept.slug = new_slug.to_s.parameterize
    rewrite(concept, old_slug, concept.slug)
    @renames << [concept.lang, old_slug, concept.slug]
    old_slug
  end

  # The other cards of the language that relate or link to the old slug, now
  # pointing to the new one; answers their slugs.
  def repoint(concept, old_slug)
    @resource.concepts.where(lang: concept.lang).where.not(id: concept.id).filter_map do |card|
      next unless rewrite(card, old_slug, concept.slug)

      card.defer_link_check = true
      card.save ? card.slug : invalid(card)
    end
  end

  def rewrite(card, old_slug, new_slug)
    mark = /\[\[\s*#{Regexp.escape(old_slug)}\s*(\|[^\]]*)?\]\]/
    if card.related.include?(old_slug)
      card.related_slugs = card.related.map { |s| s == old_slug ? new_slug : s }.join(',')
    end
    ResourceConcept::LINKABLE_FIELDS.each do |field|
      card[field] = card[field].to_s.gsub(mark) { "[[#{new_slug}#{Regexp.last_match(1)}]]" } if card[field]
    end
    card.changed?
  end

  def find_concept(entry)
    slug = (entry[:slug].presence || entry[:name].to_s).parameterize
    @resource.concepts.find_or_initialize_by(lang: entry[:lang].presence || 'es', slug:)
  end

  def relate(concept, entry)
    concept.defer_link_check = false
    assign_pointers(concept, entry)
    return invalid(concept) unless concept.save

    result = @results.find { |r| r[:slug] == concept.slug && r[:lang] == concept.lang }
    result[:changes].merge!(shown(concept.saved_changes))
  end

  # What points to other cards, assigned once every card of the call exists.
  def assign_pointers(concept, entry)
    concept.related_slugs = Array(entry[:related_slugs]).join(',') if entry.key?(:related_slugs)
    concept.translation_slug = entry[:translation_slug] if entry.key?(:translation_slug)
  end

  def taken?(concept, new_slug)
    return false if new_slug.blank?

    slug = new_slug.to_s.parameterize
    slug != concept.slug && @resource.concepts.exists?(lang: concept.lang, slug:)
  end

  def taken(concept, new_slug)
    @errors << "#{concept.slug} (#{concept.lang}): cannot rename it to #{new_slug.to_s.parameterize}, " \
               'another card of this language has that slug'
    nil
  end

  def missing(concept, verb)
    @errors << "#{concept.slug} (#{concept.lang}): no such concept to #{verb}"
    nil
  end

  def destroy(concept)
    if concept.new_record?
      missing(concept, 'delete')
    else
      concept.destroy!
      @results << { slug: concept.slug, lang: concept.lang, action: 'destroy' }
    end
    nil
  end

  def next_position(lang)
    (@resource.concepts.where(lang:).maximum(:position) || 0) + 1
  end

  def invalid(concept)
    @errors << "#{concept.slug.presence || concept.name} (#{concept.lang}): #{concept.errors.full_messages.join('; ')}"
    nil
  end

  def shown(changes)
    changes.except('id', 'resource_id', 'created_at', 'updated_at', 'lang', 'slug').to_h do |field, (_, value)|
      [field, LONG.include?(field) ? value.to_s.truncate(120) : value]
    end
  end

  def warnings
    warnings = []
    unless @resource.concepts?
      warnings << "The resource's format is '#{@resource.format}': the site shows cards only for format 'concepts'."
    end
    warnings + moved_pages + dangling_relations
  end

  # A published card lives at its own URL on the site, which a rename changes.
  def moved_pages
    return [] unless @resource.published

    @renames.map do |lang, old_slug, new_slug|
      base = "/#{lang}/#{lang == 'es' ? 'recursos' : 'resources'}/#{@resource.slug}"
      "#{old_slug} (#{lang}) moves from #{base}/#{old_slug} to #{base}/#{new_slug}: the old URL answers 404, " \
        'so outside links to it break.'
    end
  end

  # A card deleted in this call may still be related to, or linked from the
  # text of, another one.
  def dangling_relations
    @resource.concepts.reload.group_by(&:lang).flat_map do |lang, cards|
      slugs = cards.map(&:slug)
      cards.filter_map do |card|
        missing = (card.related | card.linked_slugs) - slugs
        "#{card.slug} (#{lang}) still relates or links to #{missing.join(', ')}, which does not exist" if missing.any?
      end
    end
  end

  def failure
    { status: 'invalid', errors: @errors, note: 'Nothing was saved.' }
  end
end
