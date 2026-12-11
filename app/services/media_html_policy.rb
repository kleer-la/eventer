# frozen_string_literal: true

require 'nokogiri'

# What the `media` of a concepts card may hold (#245). The site renders it as
# is, so almost anything goes: any HTML, SVG, inline styles and <style> blocks.
# What is refused is what runs code, sends the reader to code, or replaces the
# page: scripts and frames, forms, event handlers, javascript: and non-image
# data: URLs, CSS that imports or evaluates, SVG animations that rewrite a link.
#
# Keventer rejects on save (`violations`); website17 cleans on render
# (`clean`), with a copy of this module in lib/helpers/media_html_policy.rb. Change both.
module MediaHtmlPolicy
  FORBIDDEN_ELEMENTS = %w[script iframe frame frameset object embed applet portal form input button textarea
                          select option base meta link template noscript noembed noframes xmp plaintext
                          listing].freeze
  URL_ATTRIBUTES = %w[href src srcset action formaction poster background data codebase cite longdesc ping
                      lowsrc dynsrc].freeze
  ANIMATIONS = %w[animate set animatetransform animatemotion].freeze
  SAFE_SCHEMES = %w[http https mailto tel].freeze
  SAFE_DATA = %r{\Adata:image/(png|jpe?g|gif|webp|avif)[;,]}i
  CSS_FORBIDDEN = {
    /@import/i => '@import', /expression\s*\(/i => 'expression()', /javascript:/i => 'javascript:',
    /behavior\s*:/i => 'behavior', /-moz-binding/i => '-moz-binding'
  }.freeze

  module_function

  # What is not allowed, in words for whoever wrote it. [] when it is safe.
  def violations(html)
    found = []
    each_violation(fragment(html)) { |message, _node, _attribute| found << message }
    found.uniq
  end

  # The same HTML without what is not allowed.
  def clean(html)
    doc = fragment(html)
    each_violation(doc) { |_message, node, attribute| attribute ? attribute.remove : node.remove }
    doc.to_html
  end

  def fragment(html) = Nokogiri::HTML5.fragment(html.to_s)

  def short(text) = text.length > 40 ? "#{text[0, 40]}…" : text

  def each_violation(doc, &)
    doc.traverse do |node|
      next unless node.element?

      name = node.name.downcase
      next yield("<#{name}> is not allowed", node, nil) if FORBIDDEN_ELEMENTS.include?(name)
      next yield("<style> has #{css_problem(node.content)}", node, nil) if name == 'style' && css_problem(node.content)

      node.attribute_nodes.each { |attribute| attribute_violation(name, attribute, &) }
    end
  end

  def attribute_violation(element, attribute)
    message = attribute_problem(element, attribute.name.downcase, attribute.value.to_s)
    yield(message, nil, attribute) if message
  end

  def attribute_problem(element, name, value)
    return "the #{name} attribute (event handlers are not allowed)" if name.start_with?('on')
    return 'the srcdoc attribute' if name == 'srcdoc'
    return unsafe_url(name, value) if URL_ATTRIBUTES.include?(name)
    return (problem = css_problem(value)) && "a style with #{problem}" if name == 'style'

    "<#{element}> changing a link" if link_animation?(element, name, value)
  end

  def unsafe_url(name, value)
    return if urls_in(name, value).all? { |url| safe_url?(url) }

    "#{name}=\"#{short(value)}\" (only http, https, mailto, tel, relative links and data: images)"
  end

  def link_animation?(element, name, value)
    ANIMATIONS.include?(element) && name == 'attributename' && value.strip.downcase.end_with?('href')
  end

  def urls_in(name, value)
    name == 'srcset' ? value.split(',').map { |candidate| candidate.strip.split(/\s+/).first.to_s } : [value]
  end

  def safe_url?(url)
    compact = url.gsub(/[\u0000- \u007f-\u009f]/, '')
    scheme = compact[/\A([a-z][a-z0-9+.-]*):/i, 1]
    scheme.nil? || SAFE_SCHEMES.include?(scheme.downcase) || compact.match?(SAFE_DATA)
  end

  # The first thing wrong with a piece of CSS, or nil.
  def css_problem(css)
    plain = css.to_s.gsub(%r{/\*.*?\*/}m, '')
               .gsub(/\\([0-9a-f]{1,6})\s?/i) { [Regexp.last_match(1).hex].pack('U') rescue '' } # rubocop:disable Style/RescueModifier
               .gsub(/\\(.)/m, '\1')
    CSS_FORBIDDEN.each { |pattern, label| return label if plain.match?(pattern) }
    bad = plain.scan(/url\(\s*(['"]?)(.*?)\1\s*\)/i).map(&:last).reject { |url| safe_url?(url) }
    "url(#{short(bad.first)})" if bad.any?
  end
end
