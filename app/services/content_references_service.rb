# frozen_string_literal: true

# What points at a content (#247): the entities that recommend it, and the texts
# that link its page. Or, given any slug or URL, the texts that contain it.
# Retiring a content takes both: a redirect, and updating whoever links it.
class ContentReferencesService
  # The text columns where one content can link another. Rich text (ActionText)
  # is searched apart, for every model that has it.
  TEXT_FIELDS = {
    'Article' => %w[body description],
    'EventType' => %w[description program recipients faq elevator_pitch learnings takeaways goal materials
                      external_site_url],
    'Resource' => %w[description_es description_en long_description_es long_description_en comments_es comments_en
                     landing_es landing_en getit_es getit_en buyit_es buyit_en redirect_url],
    'ResourceConcept' => %w[definition analogy practice misconception correction media related_slugs],
    'Section' => %w[content cta_url],
    'ServiceArea' => %w[abstract contact_text recommended_way_summary recommended_way_details
                        hero_secondary_cta_target redirect_url],
    'Service' => %w[card_description recommended_way_summary recommended_way_details redirect_url],
    'News' => %w[description url],
    'Page' => %w[canonical]
  }.freeze

  FRAGMENT_RADIUS = 60
  def initialize(ability:)
    @ability = ability
  end

  def referrers(target_type: nil, target_id: nil, text: nil)
    return search(text) if text.present? && target_type.blank?
    return error('Pass target_type and target_id, or text (a slug or URL to look for)') if target_type.blank?

    finder = RecommendationService.new(ability: @ability, source_type: target_type, source_id: target_id)
    target = finder.entity(target_type, target_id)
    return { status: 'error', errors: finder.errors } unless target

    by_target(target, finder)
  end

  private

  def by_target(target, finder)
    patterns = SiteLinkPatterns.for(target)
    { target: finder.describe(target),
      recommended_by: recommended_by(target),
      searched_for: patterns.map(&:first),
      mentioned_in: patterns.flat_map { |literal, regexp| mentions(literal, regexp) }
                            .uniq { |m| m.values_at(:type, :id, :field) },
      note: note(patterns) }.compact
  end

  def search(text)
    { searched_for: [text], mentioned_in: mentions(text, /#{Regexp.escape(text)}/i) }
  end

  def recommended_by(target)
    RecommendedContent.where(target:).includes(:source).order(:relevance_order).filter_map do |link|
      next unless link.source

      describe(link.source).merge(relevance_order: link.relevance_order,
                                  level: link.source.calculate_level(link.relevance_order))
    end
  end

  def note(patterns)
    return if patterns.any?

    'This page has no URL of its own (an overlay), so only its recommendations were searched.'
  end

  def mentions(literal, regexp)
    column_mentions(literal, regexp) + rich_text_mentions(literal, regexp)
  end

  def column_mentions(literal, regexp)
    TEXT_FIELDS.flat_map do |type, fields|
      model = type.constantize
      fields &= model.column_names
      model.matching(literal, *fields.map(&:to_sym)).flat_map do |record|
        fields.filter_map { |field| mention(record, field, record[field], regexp) }
      end
    end
  end

  def rich_text_mentions(literal, regexp)
    rich_texts = ActionText::RichText
    pattern = "%#{rich_texts.sanitize_sql_like(literal)}%"
    rich_texts.where(rich_texts.arel_table[:body].matches(pattern, '\\')).includes(:record).filter_map do |rich_text|
      next unless rich_text.record

      mention(rich_text.record, rich_text.name, rich_text.body.to_html, regexp)
    end
  end

  def mention(record, field, value, regexp)
    match = regexp.match(value.to_s)
    return unless match

    describe(record).merge(field:, fragment: fragment(value.to_s, match))
  end

  def fragment(value, match)
    from = [match.begin(0) - FRAGMENT_RADIUS, 0].max
    piece = value[from...(match.end(0) + FRAGMENT_RADIUS)].squish
    "#{'…' if from.positive?}#{piece}#{'…' if match.end(0) + FRAGMENT_RADIUS < value.length}"
  end

  def describe(record)
    { type: record.class.name, id: record.id,
      label: record.try(:title) || record.try(:title_es) || record.try(:name),
      slug: record.try(:slug),
      page_id: record.try(:page_id), resource_id: record.try(:resource_id), lang: record.try(:lang) }.compact
  end

  def error(message) = { status: 'error', errors: [message] }
end
