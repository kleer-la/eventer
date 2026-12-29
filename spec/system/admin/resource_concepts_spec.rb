# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Admin concepts of a resource', type: :system do
  include Devise::Test::IntegrationHelpers

  let!(:resource) { create(:resource, format: :concepts, title_es: 'Conceptos de IA') }

  before do
    driven_by(:rack_test)
    sign_in create(:admin_user)
    create(:resource_concept, resource:, slug: 'datos', name: 'Datos de entrenamiento', stage: 'Cómo se fabrica')
  end

  it 'adds a card from the resource page, picking a stage already used' do
    visit admin_resource_path(resource)
    expect(page).to have_content('Datos de entrenamiento')
    click_link 'Edit concepts'
    expect(page).to have_content('Cómo se fabrica')

    click_link 'New Resource Concept'
    fill_in 'Name', with: 'Token'
    fill_in 'Slug', with: 'token'
    fill_in 'Question', with: '¿Qué es un token?'
    fill_in 'Stage', with: 'Qué pasa cuando le escribís'
    fill_in 'Definition', with: 'La unidad en que el modelo lee y escribe.'
    fill_in 'Related slugs', with: 'datos'
    expect(page).to have_css('datalist#concept-stages option[value="Cómo se fabrica"]', visible: :all)
    find('input[type=submit]').click

    expect(page).to have_content('¿Qué es un token?')
    expect(resource.concepts.find_by(slug: 'token')).to have_attributes(stage: 'Qué pasa cuando le escribís',
                                                                        related: ['datos'])
  end

  it 'edits a card and filters the list by language' do
    create(:resource_concept, resource:, slug: 'token', name: 'Token', lang: 'en')

    visit admin_resource_resource_concepts_path(resource, q: { lang_eq: 'en' })
    expect(page).not_to have_content('Datos de entrenamiento')

    visit admin_resource_resource_concepts_path(resource)
    within('tr', text: 'Datos de entrenamiento') { find('a.edit_link').click }
    fill_in 'Practice', with: 'Pasale la fuente.'
    fill_in 'SEO title', with: 'Datos de entrenamiento: de dónde aprende la IA'
    fill_in 'SEO description', with: 'Lo que el modelo leyó antes de que le escribas.'
    find('input[type=submit]').click

    expect(page).to have_content('Datos de entrenamiento: de dónde aprende la IA')
    expect(resource.concepts.find_by(slug: 'datos')).to have_attributes(
      practice: 'Pasale la fuente.', seo_title: 'Datos de entrenamiento: de dónde aprende la IA',
      seo_description: 'Lo que el modelo leyó antes de que le escribas.'
    )
  end

  it 'pairs a card with its translation in the other language' do
    create(:resource_concept, resource:, slug: 'training-data', name: 'Training data', lang: 'en')

    visit admin_resource_resource_concepts_path(resource)
    within('tr', text: 'Datos de entrenamiento') { find('a.edit_link').click }
    fill_in 'Translation', with: 'training-data'
    find('input[type=submit]').click

    expect(page).to have_content('training-data')
    expect(resource.concepts.find_by(lang: 'en').translation_slug).to eq('datos')
  end

  # The concepts screen is out of the menu, and the panel that links to it sits
  # at the bottom of the page: the title bar reaches it from view and edit.
  it 'reaches the concepts from the title bar of the resource view and edit' do
    [admin_resource_path(resource), edit_admin_resource_path(resource)].each do |path|
      visit path
      within('#titlebar_right') { click_link 'Concepts' }

      expect(page).to have_current_path(admin_resource_resource_concepts_path(resource))
    end
  end

  it 'offers no Concepts button on a resource of another format' do
    card = create(:resource, format: :card)

    visit admin_resource_path(card)

    within('#titlebar_right') { expect(page).not_to have_link('Concepts') }
  end

  it 'explains the link mark on the text fields and rejects a link that goes nowhere' do
    visit edit_admin_resource_resource_concept_path(resource, resource.concepts.first)
    expect(page).to have_content('[[slug|texto]]')

    fill_in 'Practice', with: 'Ver [[nada]].'
    find('input[type=submit]').click

    expect(page).to have_content('nada')
    expect(resource.concepts.first.practice).to be_blank
  end

  # Media was for administrators only; now content loads it too, so the admin
  # view, where a script would run with the admin's session, cleans it (#245).
  it 'lets a content user load the media of a card and shows it cleaned in the admin' do
    sign_in create(:content_user)
    card = resource.concepts.first

    visit edit_admin_resource_resource_concept_path(resource, card)
    fill_in 'Media', with: '<div class="toks"><span>to</span></div><img src="/a.png" onerror="alert(1)">'
    find('input[type=submit]').click
    expect(page).to have_content('onerror')
    expect(card.reload.media).to be_blank

    fill_in 'Media', with: '<div class="toks"><span>to</span></div>'
    find('input[type=submit]').click
    expect(card.reload.media).to eq('<div class="toks"><span>to</span></div>')

    card.update_column(:media, '<div class="toks"><span>to</span></div><script>alert(1)</script>') # saved before #245
    visit admin_resource_resource_concept_path(resource, card)
    expect(page).to have_css('.toks span', text: 'to')
    expect(page).to have_no_css('script', visible: :all, text: 'alert(1)')
  end
end
