# spec/requests/api/contacts_webhook_spec.rb
require 'rails_helper'

RSpec.describe 'Api::Contacts Webhook Integration', type: :request do
  let(:webhook_url) { 'http://fake-webhook-target.com' }
  let(:resource) { create(:resource, slug: 'test-resource') }
  let(:contact_params) do
    {
      name: 'Test User',
      email: 'test@example.com',
      company: 'Test Inc',
      resource_slug: resource.slug,
      language: 'en',
      content_updates_opt_in: 'true',
      newsletter_opt_in: 'true',
      context: '/some/path',
      secret: ENV['CONTACT_US_SECRET']
    }
  end

  before do
    stub_request(:post, webhook_url).to_return(status: 200, body: '')
    create(:webhook, url: webhook_url, event: 'contact.download_form', active: true) # Create a Webhook record
  end

  it 'triggers a webhook when a contact is created for a resource download' do
    post '/api/contacts', params: contact_params

    expect(response).to have_http_status(:created)
    contact = Contact.last
    expect(JSON.parse(response.body)).to include(
      'id' => contact.id,
      'name' => 'Test User',
      'company' => 'Test Inc',
      'status' => contact.status
    )

    Delayed::Worker.new.work_off

    expect(a_request(:post, webhook_url)
      .with(
        body: {
          contact: {
            id: contact.id,
            name: 'Test User',
            email: 'test@example.com',
            company: 'Test Inc',
            message: '',
            resource_slug: 'test-resource',
            trigger_type: 'download_form',
            content_updates_opt_in: true,
            newsletter_opt_in: true,
            language: 'en'
          }
        }.to_json,
        headers: { 'Content-Type' => 'application/json' }
      ))
      .to have_been_made.once
  end

  it 'does not trigger webhook if validation fails' do
    allow(ContactValidator).to receive(:new).and_return(instance_double(ContactValidator, valid?: false,
                                                                                          error: 'Invalid email'))
    post '/api/contacts', params: contact_params

    expect(response).to have_http_status(422)
    expect(JSON.parse(response.body)).to eq({ 'error' => 'Invalid email' })

    Delayed::Worker.new.work_off
    expect(a_request(:post, webhook_url)).not_to have_been_made
  end

  it 'still creates contact if webhook fails, and lets Delayed::Job retry the webhook' do
    stub_request(:post, webhook_url).to_return(status: 500)

    Delayed::Worker.delay_jobs = true
    begin
      post '/api/contacts', params: contact_params
    ensure
      Delayed::Worker.delay_jobs = false
    end

    expect(response).to have_http_status(:created)
    expect(Contact.exists?(email: 'test@example.com')).to be true

    expect { Delayed::Worker.new.work_off }.not_to raise_error
    expect(a_request(:post, webhook_url)).to have_been_made
    expect(Delayed::Job.where('last_error IS NOT NULL').count).to eq(1)
  end

  it 'returns error if resource not found' do
    post '/api/contacts', params: contact_params.merge(resource_slug: 'invalid')
    expect(response).to have_http_status(422)
    expect(JSON.parse(response.body)).to eq({ 'error' => 'Resource not found' })
    Delayed::Worker.new.work_off
    expect(a_request(:post, webhook_url)).not_to have_been_made
  end

  describe 'contact_us action' do
    let(:contact_us_params) do
      {
        name: 'Test User',
        email: 'test@example.com',
        company: 'Test Inc',
        context: '/contact',
        subject: '',
        message: 'Hello, I have a question.',
        language: 'en',
        secret: ENV['CONTACT_US_SECRET']
      }
    end

    before do
      create(:webhook, url: webhook_url, event: 'contact.contact_form', active: true)
      allow(ApplicationMailer).to receive_message_chain(:delay, :contact_us).and_return(double(deliver: true))
    end

    it 'triggers a webhook when contact_us is submitted' do
      post '/api/contacts/contact_us', params: contact_us_params

      expect(response).to have_http_status(:ok)
      contact = Contact.last
      expect(contact.form_data['name']).to eq('Test User')
      expect(contact.form_data['language']).to eq('en')

      Delayed::Worker.new.work_off

      expect(a_request(:post, webhook_url)
        .with(
          body: {
            contact: {
              id: contact.id,
              name: 'Test User',
              email: 'test@example.com',
              company: 'Test Inc',
              message: 'Hello, I have a question.',
              resource_slug: nil,
              trigger_type: 'contact_form',
              content_updates_opt_in: false,
              newsletter_opt_in: false,
              language: 'en'
            }
          }.to_json,
          headers: { 'Content-Type' => 'application/json' }
        ))
        .to have_been_made.once
    end

    it 'does not trigger webhook if validation fails' do
      post '/api/contacts/contact_us', params: contact_us_params.merge(email: 'invalid')

      expect(response).to have_http_status(422)
      expect(JSON.parse(response.body)).to include('error' => 'invalid email')

      Delayed::Worker.new.work_off
      expect(a_request(:post, webhook_url)).not_to have_been_made
    end

    # The CRM answers 400 to a blank name or message, and Delayed::Job would
    # spend all its retries on it: reject those here instead.
    {
      'a missing message' => { message: nil },
      'an empty message' => { message: '' },
      'a whitespace-only message' => { message: "  \n " },
      'a whitespace-only name' => { name: '   ' }
    }.each do |description, overrides|
      it "rejects #{description} without saving the contact or calling the webhook" do
        expect do
          post '/api/contacts/contact_us', params: contact_us_params.merge(overrides).compact
        end.not_to change(Contact, :count)

        expect(response).to have_http_status(422)

        Delayed::Worker.new.work_off
        expect(a_request(:post, webhook_url)).not_to have_been_made
      end
    end
  end
end
