# frozen_string_literal: true

require 'rails_helper'

# The cards of a concepts resource, loaded from Claude: upsert by slug + lang,
# _destroy to remove one, preview first and save on confirm.
RSpec.describe 'MCP resources: concepts operation', type: :request do
  let(:user) { create(:administrator) }
  let(:oauth_application) do
    Doorkeeper::Application.create!(name: 'Claude', redirect_uri: 'https://claude.ai/api/mcp/auth_callback',
                                    scopes: 'mcp', confidential: false)
  end
  let(:headers) do
    token = Doorkeeper::AccessToken.create!(application: oauth_application, resource_owner_id: user.id,
                                            scopes: 'mcp', expires_in: 2.hours, use_refresh_token: true)
    { 'CONTENT_TYPE' => 'application/json', 'HTTP_ACCEPT' => 'application/json, text/event-stream',
      'HTTP_AUTHORIZATION' => "Bearer #{token.plaintext_token}" }
  end
  let!(:resource) { create(:resource, format: :concepts, title_es: 'Conceptos de IA') }

  def call_tool(arguments)
    post '/mcp', params: { jsonrpc: '2.0', method: 'tools/call', id: 1,
                           params: { name: 'resources', arguments: arguments } }.to_json, headers: headers
    raw = response.parsed_body.dig('result', 'content', 0, 'text')
    raw.present? ? JSON.parse(raw) : response.parsed_body
  end

  it 'says how the site shows each card field, and where a draft is read' do
    expect(ResourcesTool.description).to include('plain text', 'no HTML', 'Markdown', '/recursos/preview/')
  end

  def concepts(list, confirm: false)
    call_tool({ operation: 'concepts', id: resource.slug, concepts: list, confirm: })
  end

  let(:token) do
    { slug: 'token', name: 'Token', question: '¿Qué es un token?', stage: 'Qué pasa cuando le escribís',
      definition: 'La unidad en que el modelo lee y escribe.', related_slugs: ['contexto'] }
  end
  let(:contexto) do
    { slug: 'contexto', name: 'Ventana de contexto', stage: 'Qué pasa cuando le escribís',
      definition: 'Todo lo que el modelo tiene delante.', related_slugs: ['token'] }
  end

  it 'previews without saving, then creates cards that relate to each other in the same call' do
    preview = concepts([token, contexto])

    expect(preview['status']).to eq('preview')
    expect(preview['concepts'].map { |c| c.values_at('slug', 'action') }).to eq([%w[token create], %w[contexto create]])
    expect(ResourceConcept.count).to eq(0)

    saved = concepts([token, contexto], confirm: true)

    expect(saved['status']).to eq('saved')
    expect(resource.concepts.map { |c| [c.slug, c.lang, c.position, c.related] })
      .to eq([['token', 'es', 1, ['contexto']], ['contexto', 'es', 2, ['token']]])
  end

  it 'sets and clears the SEO title and description of a card' do
    concepts([token.merge(related_slugs: [])], confirm: true)

    saved = concepts([{ slug: 'token', seo_title: 'Qué es un token en IA',
                        seo_description: 'La unidad en que el modelo lee y escribe.' }], confirm: true)

    expect(saved).to include('status' => 'saved')
    expect(resource.concepts.find_by(slug: 'token')).to have_attributes(
      seo_title: 'Qué es un token en IA', seo_description: 'La unidad en que el modelo lee y escribe.'
    )

    concepts([{ slug: 'token', seo_title: '', seo_description: '' }], confirm: true)

    expect(resource.concepts.find_by(slug: 'token')).to have_attributes(seo_title: nil, seo_description: nil)
  end

  describe 'the translation of a card' do
    let(:token_en) do
      { slug: 'token', lang: 'en', name: 'Token', stage: 'What happens when you write',
        definition: 'The unit the model reads and writes in.' }
    end
    let(:training) do
      { slug: 'datos-de-entrenamiento', name: 'Datos de entrenamiento', stage: 'Cómo se fabrica',
        definition: 'De dónde aprende.' }
    end
    let(:training_en) do
      { slug: 'training-data', lang: 'en', name: 'Training data', stage: 'How it is made',
        definition: 'Where it learns from.' }
    end

    def pairs
      resource.concepts.order(:lang, :position).map { |c| [c.lang, c.slug, c.translation_slug] }
    end

    it 'pairs a card with its translation from one side, in the same call that creates both' do
      saved = concepts([training_en, training.merge(translation_slug: 'training-data')], confirm: true)

      expect(saved['status']).to eq('saved')
      expect(pairs).to contain_exactly(%w[en training-data datos-de-entrenamiento],
                                       %w[es datos-de-entrenamiento training-data])
    end

    it 'refuses a translation that is not a card of the other language' do
      result = concepts([training.merge(translation_slug: 'training-data')], confirm: true)

      expect(result['status']).to eq('invalid')
      expect(result['errors'].join).to include('datos-de-entrenamiento', 'training-data', "'en'")
    end

    it 'keeps the pair when either side is renamed, and unpairs the other side when one is deleted' do
      concepts([training_en, training.merge(translation_slug: 'training-data')], confirm: true)

      concepts([{ slug: 'training-data', lang: 'en', new_slug: 'training-set' }], confirm: true)
      expect(pairs).to contain_exactly(%w[en training-set datos-de-entrenamiento],
                                       %w[es datos-de-entrenamiento training-set])

      concepts([{ slug: 'training-set', lang: 'en', _destroy: true }], confirm: true)
      expect(pairs).to eq([['es', 'datos-de-entrenamiento', nil]])
    end

    it 'moves a pair: the card left behind on each side loses its translation' do
      concepts([training_en, token_en, training.merge(translation_slug: 'training-data')], confirm: true)

      concepts([{ slug: 'datos-de-entrenamiento', translation_slug: 'token' }], confirm: true)

      expect(pairs).to contain_exactly(['en', 'training-data', nil], %w[en token datos-de-entrenamiento],
                                       %w[es datos-de-entrenamiento token])

      concepts([{ slug: 'datos-de-entrenamiento', translation_slug: '' }], confirm: true)

      expect(pairs.map(&:last)).to all(be_nil)
    end
  end

  it 'refuses an SEO description longer than what search results show' do
    result = concepts([token.merge(seo_description: 'x' * 161)], confirm: true)

    expect(result['status']).to eq('invalid')
    expect(result['errors'].join).to include('token', 'Seo description')
  end

  it 'takes the list as JSON text, as a client with an older schema sends it' do
    result = call_tool({ operation: 'concepts', id: resource.slug, concepts: [token, contexto].to_json })

    expect(result['concepts'].pluck('slug')).to eq(%w[token contexto])
  end

  it 'updates only the fields given, keyed by slug and language' do
    create(:resource_concept, resource:, slug: 'token', name: 'Token', practice: 'Viejo', position: 3)
    create(:resource_concept, resource:, slug: 'token', lang: 'en', name: 'Token', practice: 'Old')

    result = concepts([{ slug: 'token', practice: 'Todo se mide en tokens.' }], confirm: true)

    expect(result['concepts'].first).to include('action' => 'update')
    expect(result['concepts'].first['changes'].keys).to eq(['practice'])
    expect(ResourceConcept.find_by(slug: 'token', lang: 'es')).to have_attributes(
      practice: 'Todo se mide en tokens.', position: 3, name: 'Token'
    )
    expect(ResourceConcept.find_by(slug: 'token', lang: 'en').practice).to eq('Old')
  end

  it 'deletes a card with _destroy and warns about cards still pointing to it' do
    create(:resource_concept, resource:, slug: 'contexto')
    create(:resource_concept, resource:, slug: 'token', related_slugs: 'contexto')

    result = concepts([{ slug: 'contexto', _destroy: true }], confirm: true)

    expect(result['concepts'].first).to include('slug' => 'contexto', 'action' => 'destroy')
    expect(resource.concepts.pluck(:slug)).to eq(['token'])
    expect(result['warnings'].join).to include('token', 'contexto')
  end

  it 'saves nothing when one card relates to a concept that does not exist' do
    result = concepts([token.merge(related_slugs: %w[nada])], confirm: true)

    expect(result['status']).to eq('invalid')
    expect(result['errors'].join).to include('token', 'nada')
    expect(ResourceConcept.count).to eq(0)
  end

  # Links marked in the text follow the related_slugs rule: cards created in
  # the same call count, and one bad slug saves nothing (#226).
  describe 'links marked in the text' do
    it 'links cards created in the same call to each other' do
      result = concepts([token.merge(definition: 'Lo que entra en el [[contexto|contexto]].'),
                         contexto.merge(practice: 'Se mide en [[token|tokens]].')], confirm: true)

      expect(result['status']).to eq('saved')
      expect(resource.concepts.find_by(slug: 'contexto').practice).to eq('Se mide en [[token|tokens]].')
    end

    it 'saves nothing and says which card, field and slug when a link goes nowhere' do
      result = concepts([token.merge(analogy: 'Como una [[ficha-inexistente|ficha]].'), contexto], confirm: true)

      expect(result['status']).to eq('invalid')
      expect(result['errors'].join).to include('token', 'Analogy', 'ficha-inexistente')
      expect(ResourceConcept.count).to eq(0)
    end

    it 'warns about a card still linking in its text to one deleted in the call' do
      create(:resource_concept, resource:, slug: 'contexto')
      create(:resource_concept, resource:, slug: 'token', definition: 'Ver [[contexto]].')

      result = concepts([{ slug: 'contexto', _destroy: true }], confirm: true)

      expect(result['warnings'].join).to include('token', 'contexto')
    end

    it 'documents the mark in the tool' do
      expect(ResourcesTool.description).to include('[[slug|')
    end
  end

  it 'reports a new card missing what it needs' do
    result = concepts([{ slug: 'vacio', name: 'Vacío' }])

    expect(result['status']).to eq('invalid')
    expect(result['errors'].join).to include('vacio', 'Stage', 'Definition')
  end

  it 'warns when the resource is not of the concepts format' do
    resource.update!(format: :guide)

    expect(concepts([token.except(:related_slugs)])['warnings'].join).to include('concepts')
  end

  it 'shows the cards in get' do
    create(:resource_concept, resource:, slug: 'token', related_slugs: '')

    result = call_tool({ operation: 'get', id: resource.slug })

    expect(result['concepts'].first).to include('slug' => 'token', 'lang' => 'es', 'related_slugs' => [])
  end

  context 'with a content user' do
    let(:user) { create(:content_user) }

    it 'edits the text of a card but does not delete it from a published resource' do
      create(:resource_concept, resource:, slug: 'token')

      expect(concepts([{ slug: 'token', practice: 'Nuevo' }], confirm: true)['status']).to eq('saved')
      expect(concepts([{ slug: 'token', _destroy: true }])['errors'].join).to include('delete', 'published')
    end

    # Media was for administrators only, because the site renders its HTML as
    # is (eventer#245). Now anyone who edits cards loads it, and what could
    # run code is refused for everyone.
    it 'sets the media of a card: HTML, SVG and CSS, but nothing that runs code' do
      card = create(:resource_concept, resource:, slug: 'token')
      media = '<style>.t span{background:#eef}</style><div class="t" style="display:flex"><span>to</span></div>' \
              '<svg viewBox="0 0 4 4"><circle cx="2" cy="2" r="1"/></svg>'

      expect(concepts([{ slug: 'token', media: }], confirm: true)['status']).to eq('saved')
      expect(card.reload.media).to eq(media)

      result = concepts([{ slug: 'token', media: '<img src="/a.png" onerror="alert(1)"><script>x()</script>' }],
                        confirm: true)
      expect(result['status']).to eq('invalid')
      expect(result['errors'].join).to include('token', 'onerror', '<script>')
      expect(card.reload.media).to eq(media)
    end

    it 'checks a Markdown link the way the site renders it' do
      create(:resource_concept, resource:, slug: 'token')

      result = concepts([{ slug: 'token', media: '[clic](javascript:alert(1))' }])

      expect(result['errors'].join).to include('href=')
    end

    # Fixing a draft took an administrator: a renamed card left its old copy
    # behind (eventer#245). Once the resource is out, deleting stays theirs.
    it 'deletes a card while the resource is unpublished' do
      resource.update!(published: false)
      create(:resource_concept, resource:, slug: 'token')

      result = concepts([{ slug: 'token', _destroy: true }], confirm: true)

      expect(result['status']).to eq('saved')
      expect(resource.concepts.reload).to be_empty
    end
  end

  # Renaming a card was create + delete, and every card pointing to the old
  # slug kept pointing there (eventer#245).
  describe 'new_slug' do
    before do
      create(:resource_concept, resource:, slug: 'token', position: 1)
      create(:resource_concept, resource:, slug: 'tokenizador', position: 3)
      create(:resource_concept, resource:, slug: 'contexto', position: 2, related_slugs: 'token',
                                definition: 'Se mide en [[token]] y en [[token|tokens]], no en [[tokenizador]].')
      create(:resource_concept, resource:, slug: 'token', lang: 'en', position: 1)
      create(:resource_concept, resource:, slug: 'context', lang: 'en', position: 2, related_slugs: 'token',
                                definition: 'Counted in [[token|tokens]].')
    end

    it 'renames a card and what points to it in its language, keeping the card' do
      id = resource.concepts.find_by(slug: 'token', lang: 'es').id

      preview = concepts([{ slug: 'token', new_slug: 'unidad-de-texto' }])
      expect(preview['concepts'].first).to include('slug' => 'unidad-de-texto', 'action' => 'rename')
      expect(preview['concepts'].first['renamed_in']).to eq(['contexto'])
      expect(resource.concepts.find_by(id:).slug).to eq('token')

      concepts([{ slug: 'token', new_slug: 'unidad-de-texto' }], confirm: true)

      expect(resource.concepts.find_by(id:).slug).to eq('unidad-de-texto')
      contexto = resource.concepts.find_by(slug: 'contexto')
      expect(contexto.related).to eq(['unidad-de-texto'])
      expect(contexto.definition)
        .to eq('Se mide en [[unidad-de-texto]] y en [[unidad-de-texto|tokens]], no en [[tokenizador]].')
      english = resource.concepts.find_by(slug: 'context', lang: 'en')
      expect([english.related, english.definition]).to eq([['token'], 'Counted in [[token|tokens]].'])
    end

    it 'saves nothing when the new slug is taken or the card does not exist' do
      expect(concepts([{ slug: 'token', new_slug: 'contexto' }], confirm: true)['errors'].join).to include('contexto')
      expect(concepts([{ slug: 'nada', new_slug: 'algo' }], confirm: true)['errors'].join).to include('nada')
      expect(resource.concepts.where(lang: 'es').pluck(:slug)).to contain_exactly('token', 'tokenizador', 'contexto')
    end

    it 'warns that a published card changes URL' do
      warnings = concepts([{ slug: 'token', new_slug: 'unidad-de-texto' }])['warnings'].join
      expect(warnings).to include('/recursos/', 'token', 'unidad-de-texto')

      resource.update!(published: false)
      expect(concepts([{ slug: 'token', new_slug: 'unidad-de-texto' }])['warnings'].join).not_to include('URL')
    end
  end
end
