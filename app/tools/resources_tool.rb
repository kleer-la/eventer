# frozen_string_literal: true

# Resources (books, infographics, canvases, guides, games, videos…): one tool,
# five operations, so the connector lists one permission.
class ResourcesTool < AuthenticatedTool
  tool_name 'resources'
  requires_permission :read, Resource

  OPERATIONS = %w[list get create update concepts].freeze
  FORMATS = 'card | book | infographic | canvas | guide | game | assessment | video | concepts | other'
  # The texts each language has: get answers them as es: {title: …}, and
  # create/update take them that way too, or flat as title_es.
  SIDE_FIELDS = %w[title description long_description comments cover getit buyit landing preview
                   share_text tags seo_description tabtitle].freeze

  description <<~MD
    Resources: books, infographics, canvases, guides, games, videos…

    operation=list (default): summaries — id, slug, both titles, format,
    whether it is published, category, whether it can be downloaded — filtered
    by query, format, published, category. Long texts are not included.
    operation=get: one resource in full — both languages, links, tags, credits
    and the contents it recommends — by id (slug or numeric); a 'concepts'
    resource also lists its cards. Read it before editing, so the change is
    made against what is actually there.
    operation=create: title_es, description_es and format are required; the
    slug is derived from the Spanish title when omitted; unpublished unless
    published=true. Only the Spanish side is required; an empty English side
    shows untranslated on the English site, and the preview says so.
    operation=update: edits resource `id`; only the fields passed are touched,
    and any text field but the Spanish title and description can be emptied
    with "". To change part of a long text, prefer `replacements` (it patches
    long_description_es/en and comments_es/en). The credits — authors,
    translators, illustrators — are trainer names; a list given replaces the
    current one and [] empties it. `license` is a Creative Commons code;
    get also answers license_url, the page that explains it.
    operation=concepts: loads the cards of resource `id` (format 'concepts': a
    glossary shown as a map of stages, one page per card). `concepts` is a
    list; each card is matched by slug + lang (lang defaults to 'es', slug to
    the name made into a slug) and created or updated with only the fields
    given; `_destroy: true` deletes it (content and publisher roles only while
    the resource is unpublished). `new_slug` renames the card found by slug +
    lang and rewrites the related_slugs and [[slug]] marks of the cards of that
    language that point to it; on a published resource the card's URL changes,
    and the preview says so. A new card needs name, stage and
    definition, and goes last unless it has a position. Stages are free text,
    ordered by the first position of their cards. related_slugs must be cards
    of the same resource and language (cards created in the same call count).
    translation_slug pairs a card with the same card in the other language
    (the site links both pages to each other): set it on one side, the other
    follows, and renames or deletes keep the pair in step.
    In definition, analogy, misconception, correction and practice, [[slug]]
    links to another card (the site shows its name) and [[slug|texto]] shows
    `texto` instead, e.g. [[arnes|arneses]]; the same rule applies to those
    slugs, and the error names the card, the field and the slug.
    The site shows name, question, stage and those five fields as plain text:
    no HTML (it shows escaped) and no Markdown or line breaks — [[slug]] is the
    only markup. `media` takes Markdown or HTML for a visual — SVG, inline
    styles and <style> included — and the site renders it as is, so what runs
    code is refused: <script>, frames, forms, event handlers (onclick…),
    javascript: or non-image data: URLs, CSS @import or expression().
    One bad card saves nothing.

    Fields ending in _es and _en are the Spanish and English sides of the same
    thing. create/update also take them as get answers them, `es: {title, …}`
    and `en: {…}`, so a resource read in QA can be written in production as is.
    Writes take two steps: confirm=false (the default) validates and
    previews without saving; call again with confirm=true once the user agrees.
    `redirect_url` (a path like /es/recursos/otro or a full URL): the resource's
    URL answers 301 there, published or not — set it when something replaces it,
    otherwise an unpublished resource answers 404; "" removes it.
    Changing `published` needs publishing rights, as in the admin screens.
    get answers `url`: the resource's page on the website, or while it is
    unpublished its draft preview (/es/recursos/preview/<slug>, noindex), to
    check it before publishing; a draft's concept cards open inside that
    preview too.
  MD

  arguments do
    optional(:operation).filled(:string).description("'list' (default), 'get', 'create', 'update' or 'concepts'")
    optional(:id).filled(:string).description('get/update/concepts: resource slug (preferred) or numeric id')
    optional(:query).filled(:string).description('list: substring matched against either title')
    optional(:format).filled(:string).description("#{FORMATS} (list: filter)")
    optional(:published).filled(:bool)
                        .description('list: filter. create/update: publish (or unpublish). Needs publishing rights')
    optional(:category).filled(:string).description('Category name (list: filter)')
    optional(:limit).filled(:integer).description("list: how many (default #{DEFAULT_LIMIT}, max #{MAX_LIMIT})")
    optional(:title_es).filled(:string).description('Spanish title, 2 to 100 characters')
    optional(:title_en).value(:string).description('English title')
    optional(:description_es).filled(:string).description('Spanish summary, at most 220 characters')
    optional(:description_en).value(:string).description('English summary')
    optional(:license).value(:string)
                      .description("Creative Commons license: #{Resource::LICENSES.keys.join(', ')}; " \
                                   '"" removes it. Shown with the authors at the foot of each concepts card')
    optional(:redirect_url).value(:string).description('Where its URL answers 301: a path or a full URL; "" removes it')
    optional(:slug).filled(:string).description('URL slug; derived from the Spanish title when omitted')
    optional(:slug_en).value(:string).description('Its own slug for the English page (/en/resources/<slug_en>); ' \
                                                  'without it English uses `slug`. May equal `slug`; "" empties it')
    optional(:long_description_es).value(:string).description('Spanish long description')
    optional(:long_description_en).value(:string).description('English long description')
    optional(:comments_es).value(:string).description('Spanish notes shown on the page')
    optional(:comments_en).value(:string).description('English notes shown on the page')
    optional(:cover_es).value(:string).description('Spanish cover image URL')
    optional(:cover_en).value(:string).description('English cover image URL')
    optional(:getit_es).value(:string)
                       .description('Spanish download link. On the site it turns the page into a download form ' \
                                    '(name, email, reCAPTCHA) and the link is sent by email; the resource counts as ' \
                                    'downloadable. Leave it out for a page without the form')
    optional(:getit_en).value(:string).description('English download link (see getit_es)')
    optional(:buyit_es).value(:string).description('Spanish purchase link')
    optional(:buyit_en).value(:string).description('English purchase link')
    optional(:landing_es).value(:string)
                         .description("Spanish landing page URL. With no getit, the site shows a 'Más info' button " \
                                      'linking here; a youtu.be URL is embedded as a video instead')
    optional(:landing_en).value(:string).description('English landing page URL (see landing_es)')
    optional(:preview_es).value(:string).description('Spanish preview link')
    optional(:preview_en).value(:string).description('English preview link')
    optional(:share_text_es).value(:string).description('Spanish sharing text')
    optional(:share_text_en).value(:string).description('English sharing text')
    optional(:tags_es).value(:string).description('Spanish tags')
    optional(:tags_en).value(:string).description('English tags')
    optional(:seo_description_es).value(:string).description('Spanish SEO description')
    optional(:seo_description_en).value(:string).description('English SEO description')
    optional(:tabtitle_es).value(:string).description('Spanish browser tab title')
    optional(:tabtitle_en).value(:string).description('English browser tab title')
    optional(:authors).array(:string).description('create/update: authors, trainer names exactly as in the admin. ' \
                                                  'Replaces the list; [] empties it')
    optional(:translators).array(:string).description('create/update: translators, as authors')
    optional(:illustrators).array(:string).description('create/update: illustrators, as authors')
    optional(:concepts).array(:hash) do
      optional(:slug).filled(:string).description('Card slug, its URL on the site; key with lang')
      optional(:lang).filled(:string).description("'es' (default) or 'en'")
      optional(:position).filled(:integer).description('Reading order within the language')
      optional(:name).filled(:string).description("Concept name, e.g. 'Token'")
      optional(:question).value(:string).description("The question it answers, e.g. '¿Qué es un token?'")
      optional(:stage).filled(:string).description("Stage of the map, e.g. 'Cómo se fabrica'")
      optional(:definition).filled(:string).description('What it is, in plain words')
      optional(:analogy).value(:string).description('An image to remember it')
      optional(:misconception).value(:string).description('The common misunderstanding (shown struck through)')
      optional(:correction).value(:string).description('What is true instead')
      optional(:practice).value(:string).description('What changes in practice')
      optional(:media).value(:string).description('Optional visual: Markdown, HTML, SVG or CSS; nothing that runs code')
      optional(:related_slugs).array(:string).description('Slugs of related cards; [] empties it')
      optional(:seo_title).value(:string).description('Title in search results; "" removes it. Empty, the site ' \
                                                      'builds one from the name')
      optional(:seo_description).value(:string).description('Description in search results, up to 160 ' \
                                                            'characters; "" removes it. Empty, the site uses ' \
                                                            'the definition')
      optional(:translation_slug).value(:string).description('Slug of this card in the other language; pairs ' \
                                                             'both cards. "" unpairs it')
      optional(:_destroy).filled(:bool).description('true deletes the card')
      optional(:new_slug).filled(:string).description('Renames the card found by slug + lang, and what points to it')
    end.description('concepts: the cards to create, update or delete')
    %w[es en].each do |lang|
      optional(lang.to_sym).hash do
        ResourcesTool::SIDE_FIELDS.each { |field| optional(field.to_sym).maybe(:string) }
      end.description("create/update: the #{lang} texts in the shape get answers them " \
                      "(title, description, …), instead of or as well as the *_#{lang} fields")
    end
    optional(:confirm).filled(:bool).description('create/update: false (default) = preview only; true = save')
    instance_exec(&ApplicationTool::REPLACEMENTS)
    instance_exec(&ApplicationTool::CLEAR)
  end

  LIST_FILTERS = %i[query format published category].freeze

  # A client holding a schema from before `concepts` existed sends the list as
  # its JSON text; read it as the list it is instead of refusing it. fast-mcp
  # validates the arguments twice, in authorized? and before call.
  def authorized?(**args) = super(**listed_concepts(args))
  def call_with_schema_validation!(**args) = super(**listed_concepts(args))

  def call(operation: 'list', id: nil, confirm: false, limit: DEFAULT_LIMIT, **fields)
    case operation
    when 'list' then list(limit: limit, **fields.slice(*LIST_FILTERS))
    when 'get' then get(find(id))
    when 'create' then write(nil, confirm: confirm, **fields)
    when 'update' then write(find(id), confirm: confirm, **fields)
    when 'concepts' then write_concepts(find(id), confirm: confirm, concepts: fields[:concepts])
    else unknown_operation(operation)
    end
  rescue ActiveRecord::RecordNotFound
    error("No resource with slug or id #{id.inspect}")
  end

  private

  def listed_concepts(args)
    return args unless args[:concepts].is_a?(String)

    args.merge(concepts: JSON.parse(args[:concepts]))
  rescue JSON::ParserError
    args
  end

  def find(id)
    raise ActiveRecord::RecordNotFound if id.blank?

    Resource.find_by_any_slug(id)
  end

  def list(limit:, format: nil, **filters)
    return unknown_format(format) if format.present? && Resource.formats.exclude?(format)

    scope = filtered(Resource.includes(:category).order(updated_at: :desc), format: format, **filters)
    resources = scope.limit(limit.clamp(1, MAX_LIMIT)).map { |resource| summary(resource) }
    listing(:resources, resources, total: scope.count, narrow: 'query, format, published or category')
  end

  def filtered(scope, query: nil, format: nil, published: nil, category: nil)
    scope = scope.matching(query, :title_es, :title_en) if query.present?
    scope = scope.where(format: format) if format.present?
    scope = scope.where(published: published) unless published.nil?
    scope = scope.joins(:category).where(categories: { name: category }) if category.present?
    scope
  end

  def unknown_format(format)
    error("Unknown format #{format.inspect}. Valid ones: #{Resource.formats.keys.join(', ')}")
  end

  def summary(resource)
    { id: resource.id, slug: resource.slug, slug_en: resource.slug_en,
      title_es: resource.title_es, title_en: resource.title_en,
      format: resource.format, published: resource.published, redirect_url: resource.redirect_url,
      category: resource.category_name, downloadable: resource.downloadable, updated_at: resource.updated_at }
  end

  def get(resource)
    { id: resource.id, slug: resource.slug, slug_en: resource.slug_en, format: resource.format,
      published: resource.published, redirect_url: resource.redirect_url, category: resource.category_name,
      downloadable: resource.downloadable, url: ServiceArea.site_url(resource.site_path),
      es: side(resource, 'es'), en: side(resource, 'en'), updated_at: resource.updated_at }
      .merge(credits(resource))
      .merge(recommends: resource.recommended_contents.includes(:target).map { |content| recommendation(content) })
      .merge(resource.concepts? ? { concepts: resource.concepts.map(&:as_api_json) } : {})
      .to_json
  end

  def credits(resource)
    { authors: resource.authors.map(&:name), translators: resource.translators.map(&:name),
      illustrators: resource.illustrators.map(&:name),
      license: resource.license, license_url: resource.license_url }
  end

  def side(resource, lang)
    SIDE_FIELDS.to_h { |field| [field, resource.public_send("#{field}_#{lang}")] }
  end

  # es: {title: …} / en: {…} become title_es / title_en. A field given both
  # ways must say the same thing: which one wins would be a guess.
  def flattened(fields)
    conflicts = []
    flat = fields.except(:es, :en)
    %i[es en].each do |lang|
      (fields[lang] || {}).each do |field, value|
        key = :"#{field}_#{lang}"
        conflicts << key if flat.key?(key) && flat[key] != value
        flat[key] = value
      end
    end
    [flat, conflicts]
  end

  def recommendation(content)
    { target_type: content.target_type, target_id: content.target_id,
      target: content.target&.try(:title) || content.target&.try(:name),
      relevance_order: content.relevance_order }
  end

  def write(resource, confirm:, **fields)
    action = resource ? :update : :create
    return unauthorized(action, Resource) unless ability.can?(action, Resource)

    fields, conflicts = flattened(fields)
    if conflicts.any?
      return { status: 'error',
               errors: ["Given both flat and nested with different values: #{conflicts.join(', ')}"] }.to_json
    end

    ResourceWriteService.new(ability: ability, record: resource, **fields.except(:query, :concepts))
                        .call(confirm: confirm).to_json
  end

  def write_concepts(resource, confirm:, concepts:)
    ResourceConceptsWriteService.new(ability: ability, resource: resource, concepts: concepts)
                                .call(confirm: confirm).to_json
  end
end
