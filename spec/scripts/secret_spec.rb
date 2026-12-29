# frozen_string_literal: true

require 'rails_helper'
require 'open3'

# bin/secret NAME: what .kamal/secrets reads, from the env: section of the
# Rails credentials.
RSpec.describe 'bin/secret' do
  let(:root) { Pathname.new(Dir.mktmpdir) }

  before do
    %w[bin config].each { |dir| root.join(dir).mkpath }
    FileUtils.cp Rails.root.join('bin/secret'), root.join('bin/secret')
    root.join('config/master.key').write(ActiveSupport::EncryptedFile.generate_key)
    write_credentials('env' => { 'A' => 'cred-a', 'DOLLAR' => 'p$word$1' })
  end

  after { FileUtils.remove_entry(root) }

  def write_credentials(content)
    ActiveSupport::EncryptedFile.new(
      content_path: root.join('config/credentials.yml.enc'), key_path: root.join('config/master.key'),
      env_key: 'UNUSED_KEY', raise_if_missing_key: true
    ).write(content.to_yaml)
  end

  def run_secret(name)
    Open3.capture3({ 'RAILS_MASTER_KEY' => nil }, root.join('bin/secret').to_s, name)
  end

  it 'reads from credentials, ignoring eventer.env' do
    root.join('eventer.env').write('A=from-the-file')

    expect(run_secret('A').first).to eq("cred-a\n")
  end

  it 'escapes dollar signs so that Kamal does not expand them' do
    expect(run_secret('DOLLAR').first).to eq("p\\$word\\$1\n")
  end

  it 'answers a missing name blank, without an error: /up checks what is required' do
    out, err, status = run_secret('OTHER')

    expect([out, err, status.success?]).to eq(["\n", '', true])
  end

  it 'answers blank when the credentials have no env section' do
    write_credentials('secret_key_base' => 'x')

    expect(run_secret('A').first).to eq("\n")
  end
end
