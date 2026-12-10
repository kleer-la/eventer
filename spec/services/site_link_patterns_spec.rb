# frozen_string_literal: true

require 'rails_helper'

RSpec.describe SiteLinkPatterns do
  def matches?(target, text) = described_class.for(target).any? { |_literal, regexp| regexp.match?(text) }

  it 'tells an area link from a link to one of its services' do
    area = create(:service_area, name: 'Cambio Organizacional', lang: :es, is_training_program: false)
    area_path = area.site_path.delete_prefix('/es')

    expect(matches?(area, "<a href=\"#{area_path}\">")).to be true
    expect(matches?(area, "<a href=\"#{area_path}/un-servicio\">")).to be false
  end

  it 'finds a course by the id the site routes by, not a longer id' do
    event_type = create(:event_type)

    expect(matches?(event_type, "/es/cursos/#{event_type.id}-taller-x")).to be true
    expect(matches?(event_type, "/es/cursos/#{event_type.id}7-otro")).to be false
  end

  it 'has nothing to look for in an overlay page' do
    expect(described_class.for(create(:page, template: 'overlay'))).to eq([])
  end
end
