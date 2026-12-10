# frozen_string_literal: true

# How website17 writes a link to a content's page, for ContentReferencesService.
# Each pattern is the literal a LIKE can look for, plus a regexp that refuses a
# longer slug sharing the start (canvas vs canvas-dos).
module SiteLinkPatterns
  SLUG_END = '(?![\w-])'

  module_function

  # [] for a type the site does not link by path (or a page with no URL).
  def for(target)
    method = :"#{target.class.name.underscore}_links"
    respond_to?(method) ? public_send(method, target) : []
  end

  def resource_links(resource)
    [resource.slug, resource.slug_en].compact_blank.uniq
                                     .flat_map { |slug| %W[/recursos/#{slug} /resources/#{slug}] }
                                     .map { |path| slug_pattern(path) }
  end

  def article_links(article) = [slug_pattern("/blog/#{article.slug}")]

  # /cursos/<id>-<name>: the id is what the site routes by.
  def event_type_links(event_type)
    %w[cursos courses].map { |base| ["/#{base}/#{event_type.id}", %r{/#{base}/#{event_type.id}(?!\d)}i] }
  end

  def service_links(service) = [service.site_path].compact.map { |path| slug_pattern(strip_lang(path)) }

  # A service lives under its area's path: a link to it is not one to the area.
  def service_area_links(area) = [slug_pattern(strip_lang(area.site_path), also_refuse: '(?!/[\w-])')]

  # Only a flagship has a URL of its own (/:lang/:slug); an overlay has none.
  def page_links(page) = page.flagship? ? [slug_pattern("/#{page.lang}/#{page.slug}")] : []

  def slug_pattern(path, also_refuse: '')
    [path, /#{Regexp.escape(path)}#{SLUG_END}#{also_refuse}/i]
  end

  def strip_lang(path) = path.sub(%r{\A/(es|en)(?=/)}, '')
end
