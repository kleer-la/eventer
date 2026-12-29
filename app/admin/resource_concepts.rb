# frozen_string_literal: true

# The cards of a "concepts" resource, nested under it: too many cards and
# fields to fit in the resource form.
ActiveAdmin.register ResourceConcept do
  belongs_to :resource, instance_name: :parent_resource, finder: :find_by_slug_or_id
  menu false

  controller do
    # Resource#concepts, not Resource#resource_concepts
    def method_for_association_chain = :concepts

    # Inside Arbre views `parent` is the enclosing HTML element.
    helper_method :concepts_resource
    def concepts_resource = parent
  end
  config.sort_order = 'position_asc'

  permit_params :lang, :position, :slug, :name, :question, :stage, :definition, :analogy, :misconception,
                :correction, :practice, :related_slugs, :media, :seo_title, :seo_description,
                :translation_slug

  breadcrumb do
    [link_to('Resources', admin_resources_path),
     link_to(concepts_resource.title_es, admin_resource_path(concepts_resource))]
  end

  filter :lang, as: :select, collection: ResourceConcept::LANGS
  filter :stage
  filter :name

  index title: proc { "Concepts · #{concepts_resource.title_es}" } do
    column :position
    column :stage
    column :name do |concept|
      link_to concept.name, admin_resource_resource_concept_path(concepts_resource, concept)
    end
    column :question
    column :lang
    column :slug
    actions
  end

  show title: :name do
    attributes_table do
      row :resource
      row :lang
      row :position
      row :slug
      row :stage
      row :name
      row :question
      row :definition
      row :analogy
      row :misconception
      row :correction
      row :practice
      # Shown inside the admin, where a script would run with the admin's
      # session: cleaned even though saving already refuses it (#245).
      row(:media) do |concept|
        concept.media.present? ? MediaHtmlPolicy.clean(markdown(concept.media)).html_safe : nil
      end
      row :related_slugs
      row('Translation', &:translation_slug)
      row('SEO title', &:seo_title)
      row('SEO description', &:seo_description)
      row :updated_at
    end
  end

  form do |f|
    f.semantic_errors(*f.object.errors.attribute_names)
    stages = concepts_resource.concepts.distinct.pluck(:stage)
    f.inputs do
      f.input :lang, as: :select, collection: ResourceConcept::LANGS, include_blank: false
      f.input :position, hint: 'Reading order. Stages are ordered by the first position of their concepts'
      f.input :name
      f.input :slug, hint: 'Empty -> automatic from the name. It is the URL of the card on the site'
      f.input :question
      f.input :stage, input_html: { list: 'concept-stages' }, hint: 'Pick one already used or write a new one'
      f.input :definition, hint: ResourceConcept::LINK_HINT, input_html: { rows: 3 }
      f.input :analogy, hint: "Una imagen para recordarlo. #{ResourceConcept::LINK_HINT}", input_html: { rows: 2 }
      f.input :misconception, hint: "El malentendido (se muestra tachado). #{ResourceConcept::LINK_HINT}", input_html: { rows: 2 }
      f.input :correction, hint: "Lo que es cierto en su lugar. #{ResourceConcept::LINK_HINT}", input_html: { rows: 2 }
      f.input :practice, hint: "Qué cambia en la práctica. #{ResourceConcept::LINK_HINT}", input_html: { rows: 2 }
      f.input :media, input_html: { rows: 6 }, hint: ResourceConcept::MEDIA_HINT
      f.input :related_slugs, hint: 'Slugs of concepts of this resource and language, separated by commas'
      f.input :translation_slug, label: 'Translation', hint: ResourceConcept::TRANSLATION_HINT
      f.input :seo_title, label: 'SEO title', hint: 'Optional. Empty -> the site builds it from the name'
      f.input :seo_description, label: 'SEO description', as: :text, input_html: { rows: 2, maxlength: 160 },
                                hint: 'Optional, up to 160 characters. Empty -> the definition, cut to fit'
    end
    options = helpers.safe_join(stages.map { |stage| helpers.tag.option(value: stage) })
    text_node helpers.content_tag(:datalist, options, id: 'concept-stages')
    f.actions
  end
end
