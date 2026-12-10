# frozen_string_literal: true

# Cross references between contents — what an article, resource, service, area,
# course type or page recommends, and who points at one: one tool, four operations.
class RecommendationsTool < AuthenticatedTool
  tool_name 'recommendations'
  requires_permission :read, RecommendedContent

  OPERATIONS = %w[list add remove referrers].freeze

  description <<~MD
    What one entity recommends: the cross references an article, resource,
    service, service area, course type or page points at, in relevance order. Relevance
    decides both the order shown and the level the reader sees: under 100 is
    'initial', 100 to 199 'intermediate', 200 and up 'advanced'.

    operation=list (default): what source_type/source_id recommends.
    operation=add: makes the source recommend target_type/target_id. Pointing
    at something already recommended changes its relevance order instead of
    duplicating it; relevance_order defaults to 50 and has to be at least 1.
    operation=remove: stops the source from recommending the target. Only the
    cross reference goes away; neither entity is touched.
    operation=referrers: who points at target_type/target_id — the entities
    that recommend it (recommended_by) and the texts that link its page
    (mentioned_in: type, id, field and a fragment around the link), across
    articles, courses, resources and their cards, page sections, services,
    areas and news, rich text included. A longer slug that starts the same is
    not counted. With text instead of a target, it finds that slug or URL in
    the same texts. Before retiring a content: redirect it (redirect_url) and
    update whoever this lists.

    Writes take two steps: confirm=false (the default) previews without saving.
    Editing recommendations counts as editing the source, so it needs
    permission to update that source — recommending from a Service, for
    instance, is beyond what a content user may do.
  MD

  arguments do
    optional(:operation).filled(:string).description("'list' (default), 'add' or 'remove'")
    optional(:source_type).filled(:string)
                          .description('list/add/remove: Article | Resource | EventType | Service | ServiceArea | Page')
    optional(:source_id).filled(:string)
                        .description('list/add/remove: slug, numeric id, or name/title of the recommending entity')
    optional(:target_type).filled(:string)
                          .description('add/remove/referrers: Article | Resource | EventType | Service | ' \
                                       'ServiceArea | Page')
    optional(:target_id).filled(:string)
                        .description('add/remove/referrers: slug, id, or name/title of the recommended entity')
    optional(:text).filled(:string).description('referrers: a slug or URL to find in the texts, instead of a target')
    optional(:relevance_order).filled(:integer).description('add: order and level; 1 or more, defaults to 50')
    optional(:confirm).filled(:bool).description('add/remove: false (default) = preview only; true = save')
  end

  def call(operation: 'list', **args)
    return unknown_operation(operation) unless OPERATIONS.include?(operation)
    return referrers(**args) if operation == 'referrers'

    from_source(operation, **args)
  end

  private

  def from_source(operation, source_type: nil, source_id: nil, **args)
    return no_source(operation) if source_type.blank? || source_id.blank?

    service = RecommendationService.new(ability: ability, source_type: source_type, source_id: source_id)
    return service.list.to_json if operation == 'list'
    return unauthorized(:update, RecommendedContent) unless ability.can?(:update, RecommendedContent)

    operation == 'add' ? add(service, **args) : remove(service, **args)
  end

  def no_source(operation) = { status: 'error', errors: ["#{operation} needs source_type and source_id"] }.to_json

  def referrers(target_type: nil, target_id: nil, text: nil, **)
    ContentReferencesService.new(ability: ability)
                            .referrers(target_type: target_type, target_id: target_id, text: text).to_json
  end

  def add(service, target_type: nil, target_id: nil, relevance_order: nil, confirm: false, **)
    service.add(target_type: target_type, target_id: target_id, confirm: confirm,
                **{ relevance_order: relevance_order }.compact).to_json
  end

  def remove(service, target_type: nil, target_id: nil, confirm: false, **)
    service.remove(target_type: target_type, target_id: target_id, confirm: confirm).to_json
  end
end
