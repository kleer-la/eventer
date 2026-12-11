# frozen_string_literal: true

require 'rails_helper'

# Image tools over MCP: finding what is stored, where it is used, and pulling a
# new one in from a public URL.
RSpec.describe 'MCP image tools', type: :request do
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

  def call_tool(name, arguments = {})
    post '/mcp', params: { jsonrpc: '2.0', method: 'tools/call', id: 1,
                           params: { name: name, arguments: arguments } }.to_json, headers: headers
    raw = response.parsed_body.dig('result', 'content', 0, 'text')
    raw.present? ? JSON.parse(raw) : response.parsed_body
  end

  describe 'list_images' do
    before do
      FileStoreService.create_null(files: [
                                     { key: 'demo-animado.gif', size: 2_048_000,
                                       last_modified: Time.zone.parse('2026-08-20') },
                                     { key: 'portada.webp', size: 40_960,
                                       last_modified: Time.zone.parse('2026-08-25') },
                                     { key: 'viejo-logo.png', size: 5_120,
                                       last_modified: Time.zone.parse('2026-01-05') }
                                   ])
    end

    it 'lists everything newest first, with public URLs and sizes' do
      result = call_tool('images')

      expect(result['returned']).to eq(3)
      expect(result['images'].pluck('name')).to eq(%w[portada.webp demo-animado.gif viejo-logo.png])
      expect(result['images'].first['url']).to eq('https://kleer-images.s3.sa-east-1.amazonaws.com/portada.webp')
      expect(result['images'].first['size_kb']).to eq(40.0)
    end

    it 'filters by extension, name and minimum size' do
      expect(call_tool('images',
                       { operation: 'list', extension: 'gif' })['images'].pluck('name')).to eq(['demo-animado.gif'])
      expect(call_tool('images',
                       { operation: 'list', query: 'logo' })['images'].pluck('name')).to eq(['viejo-logo.png'])
      expect(call_tool('images',
                       { operation: 'list', min_size_kb: 100 })['images'].pluck('name')).to eq(['demo-animado.gif'])
    end
  end

  describe 'find_image_usage' do
    let(:url) { 'https://kleer-images.s3.sa-east-1.amazonaws.com/demo-animado.gif' }

    it 'finds an article that mentions the image in its body, by name or by URL' do
      create(:article, title: 'Con gif', body: "Mirá esto: ![demo](#{url}) y seguimos.")
      create(:article, title: 'Sin gif', body: 'Nada de imágenes acá.')

      result = call_tool('images', { operation: 'find_usage', image: url })

      expect(result['used']).to be(true)
      expect(result['usage'].to_s).to include('Con gif').or include('article')
      expect(call_tool('images', { operation: 'find_usage', image: 'demo-animado.gif' })['image']).to eq(url)
    end

    it 'says so when nobody uses it' do
      expect(call_tool('images', { operation: 'find_usage', image: 'huerfana.png' })['used']).to be(false)
    end

    # Content written over the years points at the same stored file in several
    # ways: the CDN host, the old path-style S3 host, a folder, and '+', '%20'
    # or a plain space for a space. Missing one made an image in use look unused.
    it 'finds an image however its URL was written' do
      cdn = create(:article, title: 'CDN', cover: 'https://d3vnsn21cv5bcd.cloudfront.net/que+mejorar.webp')
      spaced = create(:article, title: 'Espacio', body: '![x](https://kleer-images.s3.sa-east-1.amazonaws.com/que%20mejorar.webp)')
      old = create(:article, title: 'Viejo', cover: 'https://s3-sa-east-1.amazonaws.com/kleer-images/Kleer-casos-sura1.png')
      news = create(:news, img: 'https://kleer-images.s3.sa-east-1.amazonaws.com/news/leo-agudelo.png')

      found = ->(image) { call_tool('images', { operation: 'find_usage', image: image })['usage'].to_s }

      expect(found.call('que mejorar.webp')).to include(cdn.id.to_s, spaced.id.to_s)
      expect(found.call('https://kleer-images.s3.sa-east-1.amazonaws.com/que+mejorar.webp')).to include(cdn.id.to_s)
      expect(found.call('Kleer-casos-sura1.png')).to include(old.id.to_s)
      expect(found.call('https://kleer-images.s3.sa-east-1.amazonaws.com/news%2Fleo-agudelo.png'))
        .to include(news.id.to_s)
      expect(call_tool('images', { operation: 'find_usage', image: 'news/leo-agudelo.png' })['image'])
        .to eq('https://kleer-images.s3.sa-east-1.amazonaws.com/news/leo-agudelo.png')
    end

    it 'does not take another file that only shares the end of the name' do
      create(:article, title: 'Otra', cover: 'https://kleer-images.s3.sa-east-1.amazonaws.com/mi-dol.png')

      expect(call_tool('images', { operation: 'find_usage', image: 'dol.png' })['used']).to be(false)
    end
  end

  describe 'upload_image_from_url' do
    let(:source) { 'https://images.example.com/animado.gif' }

    before do
      # The null store answers exists? => true for anything not named here
      FileStoreService.create_null(exists: { 'animado.gif' => false, 'animado.png' => false,
                                             'blog/demo del producto.gif' => false, 'ya-esta.gif' => true })
      allow(Resolv).to receive(:getaddresses).and_call_original
      allow(Resolv).to receive(:getaddresses).with('images.example.com').and_return(['93.184.216.34'])
      stub_request(:get, source).to_return(body: "GIF89a\x01\x00\x01\x00 bytes",
                                           headers: { 'Content-Type' => 'application/octet-stream' })
    end

    it 'checks the image without storing it, then stores it on confirm' do
      result = call_tool('images', { operation: 'upload', url: source })
      expect(result['status']).to eq('preview')
      expect(result).to include('file_name' => 'animado.gif', 'content_type' => 'image/gif')
      expect(result['warnings'].join).to include('no WebP conversion')

      result = call_tool('images', { operation: 'upload', url: source, confirm: true })
      expect(result['status']).to eq('saved')
      expect(result['url']).to eq('https://kleer-images.s3.sa-east-1.amazonaws.com/animado.gif')
    end

    context 'with a PNG' do
      let(:source) { 'https://images.example.com/foto.png' }
      let(:png_bytes) do
        Base64.decode64('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5' \
                        'ErkJggg==')
      end

      before do
        FileStoreService.create_null(exists: { 'foto.png' => false, 'foto.webp' => false })
        stub_request(:get, source).to_return(body: png_bytes, headers: { 'Content-Type' => 'image/png' })
        allow(FileStoreService.current).to receive(:upload).and_call_original
      end

      it 'stores the original and a WebP twin, and says so beforehand' do
        preview = call_tool('images', { operation: 'upload', url: source })
        expect(preview['also_stores']).to eq 'foto.webp'

        result = call_tool('images', { operation: 'upload', url: source, confirm: true })

        expect(result['status']).to eq('saved')
        expect(result['webp_url']).to eq('https://kleer-images.s3.sa-east-1.amazonaws.com/foto.webp')
        expect(FileStoreService.current).to have_received(:upload).with(anything, 'foto.png', 'image')
        expect(FileStoreService.current).to have_received(:upload).with(anything, 'foto.webp', 'image')
      end

      it 'stores only the original when told not to convert' do
        result = call_tool('images',
                           { operation: 'upload', url: source, convert_to_webp: false, confirm: true })

        expect(result).not_to have_key('webp_url')
        expect(FileStoreService.current).not_to have_received(:upload).with(anything, 'foto.webp', 'image')
      end

      it 'keeps the original and says so when the conversion fails' do
        allow(ImageConversionService).to receive(:convert_to_webp).and_raise('WebP conversion failed: no magick')

        result = call_tool('images', { operation: 'upload', url: source, confirm: true })

        expect(result['status']).to eq('saved')
        expect(result['warnings'].join).to include('no magick')
        expect(FileStoreService.current).to have_received(:upload).with(anything, 'foto.png', 'image')
      end
    end

    it 'takes the stored name from path when given, folder included' do
      result = call_tool('images', { operation: 'upload', url: source, path: 'blog/demo del producto' })
      expect(result['file_name']).to eq('blog/demo del producto.gif')
      expect(result['url']).to eq('https://kleer-images.s3.sa-east-1.amazonaws.com/blog/demo+del+producto.gif')
    end

    # Some stored images live in folders (training/COMCOL/cover.webp, news/...):
    # dropping the folder stored a new file at the root instead of replacing it.
    it 'replaces an image inside a folder' do
      FileStoreService.create_null(exists: { 'training/COMCOL/cover.gif' => true })

      result = call_tool('images', { operation: 'upload', url: source, path: 'training/COMCOL/cover.gif',
                                     overwrite: true })

      expect(result).to include('status' => 'preview', 'file_name' => 'training/COMCOL/cover.gif')
      expect(result['warnings'].join).to include('training/COMCOL/cover.gif already exists')
    end

    it 'refuses a path that climbs out of the bucket or into the staging area' do
      ['../fuera.gif', 'blog/../../fuera.gif', '/raiz.gif', 'incoming/abc/x.gif'].each do |path|
        result = call_tool('images', { operation: 'upload', url: source, path: path })
        expect(result['status']).to eq('error'), path
        expect(result['errors'].join).to include('path'), path
      end
    end

    # The bytes say JPEG either way: renaming .jpeg to .jpg stored a new file
    # next to the one meant to be replaced.
    it 'keeps a .jpeg name as it is' do
      jpeg = "\xFF\xD8\xFF\xE0".b + ('x' * 40)
      stub_request(:get, source).to_return(body: jpeg)
      FileStoreService.create_null(exists: { 'portada vieja.jpeg' => true })

      result = call_tool('images', { operation: 'upload', url: source, path: 'portada vieja.jpeg',
                                     overwrite: true, convert_to_webp: false })

      expect(result).to include('status' => 'preview', 'file_name' => 'portada vieja.jpeg')
      expect(result['warnings'].join).to include('would be replaced')
    end

    it 'refuses to replace an existing name unless told to' do
      result = call_tool('images', { operation: 'upload', url: source, path: 'ya-esta.gif' })
      expect(result['status']).to eq('error')
      expect(result['errors'].join).to include('already exists')

      result = call_tool('images', { operation: 'upload', url: source, path: 'ya-esta.gif', overwrite: true })
      expect(result['status']).to eq('preview')
      expect(result['warnings'].join).to include('would be replaced', 'CDN', '24 h', 'new name')
    end

    # The CDN keeps an image for up to 24 h: a replacement only shows at once
    # if the CDN is told to drop its copy (#246).
    context 'with the CDN configured' do
      let(:cdn) { Aws::CloudFront::Client.new(stub_responses: true) }

      before do
        stub_const('ENV', ENV.to_h.merge(CdnInvalidation::DISTRIBUTION_ENV => 'E123'))
        CdnInvalidation.client = cdn
      end

      after { CdnInvalidation.client = nil }

      def invalidated
        cdn.api_requests.flat_map { |r| r[:params][:invalidation_batch][:paths][:items] }
      end

      it 'tells the CDN to drop the replaced image, and says so beforehand' do
        FileStoreService.create_null(exists: { 'news/vieja portada.png' => true })
        png = "\x89PNG\r\n\x1A\n".b + ('x' * 40)
        stub_request(:get, source).to_return(body: png)
        args = { operation: 'upload', url: source, path: 'news/vieja portada.png', overwrite: true,
                 convert_to_webp: false }

        preview = call_tool('images', args)
        expect(preview['warnings'].join).to include('would be replaced', 'CDN', 'minutes')
        expect(cdn.api_requests).to be_empty

        result = call_tool('images', args.merge(confirm: true))
        expect(result).to include('status' => 'saved', 'replaced' => true)
        expect(result['cdn']).to include('minutes')
        expect(invalidated).to contain_exactly('/news/vieja+portada.png', '/news/vieja%20portada.png')
        expect(cdn.api_requests.first[:params][:distribution_id]).to eq('E123')
      end

      it 'leaves the CDN alone for a new name' do
        result = call_tool('images', { operation: 'upload', url: source, confirm: true })

        expect(result['status']).to eq('saved')
        expect(result).not_to have_key('cdn')
        expect(cdn.api_requests).to be_empty
      end

      it 'says the old copy may linger when the CDN refuses' do
        cdn.stub_responses(:create_invalidation, 'AccessDenied')
        FileStoreService.create_null(exists: { 'ya-esta.gif' => true })

        result = call_tool('images', { operation: 'upload', url: source, path: 'ya-esta.gif', overwrite: true,
                                       confirm: true })

        expect(result['status']).to eq('saved')
        expect(result['cdn']).to include('24 h')
      end
    end

    it 'trusts the bytes, not the header: a page claiming to be a GIF is refused' do
      stub_request(:get, source).to_return(body: '<html>Not a GIF at all</html>',
                                           headers: { 'Content-Type' => 'image/gif' })
      expect(call_tool('images', { operation: 'upload', url: source })['errors'].join)
        .to include('does not look like an image')
    end

    it 'accepts a real image served as application/octet-stream, as a bucket does' do
      png = "\x89PNG\r\n\x1A\n".b + ('x' * 40)
      stub_request(:get, source).to_return(body: png, headers: { 'Content-Type' => 'application/octet-stream' })

      result = call_tool('images', { operation: 'upload', url: source, path: 'animado' })
      expect(result['content_type']).to eq('image/png')
      expect(result['file_name']).to eq('animado.png')
    end

    # Pages load slowly with images that are heavier or wider than they are
    # shown (website17#465: a 2.7 MB PNG on the home page).
    context 'with a large photo' do
      let(:source) { 'https://images.example.com/grande.png' }
      let(:photo) do
        file = Tempfile.new(['grande', '.png'])
        MiniMagick.convert do |convert|
          convert.size('2400x1200')
          convert << 'plasma:fractal'
          convert << file.path
        end
        File.binread(file.path)
      end

      before do
        FileStoreService.create_null(exists: { 'grande.png' => false, 'grande.webp' => false })
        stub_request(:get, source).to_return(body: photo)
      end

      it 'says how heavy and wide it is, and how to shrink it' do
        result = call_tool('images', { operation: 'upload', url: source })

        expect(result).to include('width' => 2400, 'height' => 1200)
        expect(result['warnings'].join).to include('2400 px wide', 'max_width', 'KB')
      end

      it 'shrinks it to max_width before storing it' do
        widths = {}
        allow(FileStoreService.current).to receive(:upload) do |file, name|
          widths[name] = MiniMagick::Image.open(file.path).width
          FileStoreService.image_url(name, 'image')
        end

        preview = call_tool('images', { operation: 'upload', url: source, max_width: 1600 })
        expect(preview).to include('width' => 1600, 'height' => 800)
        expect(preview['bytes']).to be < photo.bytesize

        call_tool('images', { operation: 'upload', url: source, max_width: 1600, confirm: true })
        expect(widths).to eq('grande.png' => 1600, 'grande.webp' => 1600)
      end

      it 'leaves a narrower image as it is' do
        result = call_tool('images', { operation: 'upload', url: source, max_width: 3000 })

        expect(result).to include('width' => 2400, 'bytes' => photo.bytesize)
      end
    end

    it 'refuses a host only the server can reach' do
      result = call_tool('images', { operation: 'upload', url: 'http://localhost:3000/secreto.gif' })
      expect(result['errors'].join).to include('not a public host')
    end
  end

  # A file that only exists on the caller's machine (#216): the tool hands out
  # a presigned S3 URL to PUT it to, and `upload` takes it from there with the
  # same checks as any other URL, then drops the staging copy.
  describe 'upload_slot' do
    let(:png) do
      Base64.decode64('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5' \
                      'ErkJggg==')
    end

    before do
      FileStoreService.create_null(exists: { 'portada.png' => false, 'portada.webp' => false })
      allow(Resolv).to receive(:getaddresses).and_call_original
      allow(Resolv).to receive(:getaddresses).with('kleer-images.s3.sa-east-1.amazonaws.com')
                                             .and_return(['52.95.164.10'])
    end

    it 'hands out where to PUT the file and how to go on' do
      slot = call_tool('images', { operation: 'upload_slot', path: 'portada.png' })

      expect(slot['status']).to eq('ready')
      expect(slot['put_url']).to match(%r{\Ahttps://kleer-images\.s3\.sa-east-1\.amazonaws\.com/incoming/[\w-]+/portada\.png\?})
      expect(slot['upload_with']).to include('curl', '-T', slot['put_url'])
      expect(slot['then']).to include('operation' => 'upload', 'path' => 'portada.png')
      expect(slot['then']['url']).to include('/incoming/')
    end

    it 'keeps the folder for the upload that takes it from there' do
      slot = call_tool('images', { operation: 'upload_slot', path: 'training/COMCOL/cover.png' })

      expect(slot['then']['path']).to eq('training/COMCOL/cover.png')
      expect(slot['put_url']).to match(%r{/incoming/[\w-]+/cover\.png\?})
    end

    it 'needs a file name' do
      expect(call_tool('images', { operation: 'upload_slot' })['errors'].join).to include('path')
    end

    it 'stores the file put there and drops the staging copy, only on confirm' do
      slot = call_tool('images', { operation: 'upload_slot', path: 'portada.png' })
      stub_request(:get, slot['then']['url']).to_return(body: png, headers: { 'Content-Type' => 'binary/octet-stream' })
      staging = slot['put_url'][%r{/(incoming/[^?]+)}, 1]
      allow(FileStoreService.current).to receive(:delete).and_call_original

      preview = call_tool('images', slot['then'])
      expect(preview).to include('status' => 'preview', 'file_name' => 'portada.png')
      expect(FileStoreService.current).not_to have_received(:delete)

      saved = call_tool('images', slot['then'].merge('confirm' => true))
      expect(saved['url']).to eq('https://kleer-images.s3.sa-east-1.amazonaws.com/portada.png')
      expect(FileStoreService.current).to have_received(:delete).with(staging)
    end

    it 'leaves staging copies out of the image list' do
      FileStoreService.create_null(files: ['portada.webp', 'incoming/abc/portada.png'])

      expect(call_tool('images')['images'].pluck('name')).to eq(['portada.webp'])
    end
  end

  # Removing an image nobody uses any more (an orphan left by a replacement, a
  # file uploaded under the wrong name). One in use is refused, wherever its
  # URL is written.
  describe 'delete' do
    let(:url) { 'https://kleer-images.s3.sa-east-1.amazonaws.com/news/vieja%20portada.jpg' }

    before do
      FileStoreService.create_null(exists: { 'news/vieja portada.jpg' => true, 'no-existe.png' => false })
      allow(FileStoreService.current).to receive(:delete).and_call_original
    end

    it 'says what it would delete, then deletes it on confirm' do
      preview = call_tool('images', { operation: 'delete', image: url })
      expect(preview).to include('status' => 'preview', 'file_name' => 'news/vieja portada.jpg')
      expect(FileStoreService.current).not_to have_received(:delete)

      result = call_tool('images', { operation: 'delete', image: 'news/vieja portada.jpg', confirm: true })
      expect(result).to include('status' => 'deleted', 'file_name' => 'news/vieja portada.jpg')
      expect(FileStoreService.current).to have_received(:delete).with('news/vieja portada.jpg')
    end

    it 'tells the CDN to drop a deleted image' do
      cdn = Aws::CloudFront::Client.new(stub_responses: true)
      stub_const('ENV', ENV.to_h.merge(CdnInvalidation::DISTRIBUTION_ENV => 'E123'))
      CdnInvalidation.client = cdn

      result = call_tool('images', { operation: 'delete', image: 'news/vieja portada.jpg', confirm: true })

      expect(result['status']).to eq('deleted')
      expect(result['cdn']).to include('stops being served', 'minutes')
      expect(result['cdn']).not_to include('new version')
      expect(cdn.api_requests.first[:params][:invalidation_batch][:paths][:items])
        .to include('/news/vieja+portada.jpg')
    ensure
      CdnInvalidation.client = nil
    end

    it 'refuses an image in use, saying where, however its URL was written' do
      article = create(:article, cover: 'https://d3vnsn21cv5bcd.cloudfront.net/news/vieja+portada.jpg')

      result = call_tool('images', { operation: 'delete', image: 'news/vieja portada.jpg', confirm: true })

      expect(result['status']).to eq('error')
      expect(result['errors'].join).to include('in use')
      expect(result['usage'].to_s).to include(article.id.to_s)
      expect(FileStoreService.current).not_to have_received(:delete)
    end

    it 'says so when there is no such image' do
      result = call_tool('images', { operation: 'delete', image: 'no-existe.png', confirm: true })

      expect(result['errors'].join).to include('no-existe.png', 'not')
      expect(FileStoreService.current).not_to have_received(:delete)
    end

    # QA shares the image bucket with production but not its content: an image
    # unused in QA may still be on a production page.
    it 'refuses on QA, where it cannot see what production uses' do
      stub_const('ENV', ENV.to_h.merge('PRODUCTION_API_URL' => 'https://eventos.kleer.la'))

      result = call_tool('images', { operation: 'delete', image: 'news/vieja portada.jpg', confirm: true })

      expect(result['errors'].join).to include('production')
      expect(FileStoreService.current).not_to have_received(:delete)
    end

    it 'needs to know which image, and only touches the image bucket' do
      expect(call_tool('images', { operation: 'delete' })['errors'].join).to include('image is required')
      expect(call_tool('images', { operation: 'delete', image: 'https://otro.example.com/x.png' })['errors'].join)
        .to include('not in the image bucket')
    end
  end

  describe 'permissions' do
    let(:user) { create(:comercial) }

    it 'lets a read-only role list images but not upload one' do
      FileStoreService.create_null
      expect(call_tool('images')['returned']).to eq(1)
      expect(call_tool('images', { operation: 'upload', url: 'https://images.example.com/x.gif' }).to_s)
        .to include('Unauthorized')
      expect(call_tool('images', { operation: 'upload_slot', path: 'x.png' }).to_s).to include('Unauthorized')
      expect(call_tool('images', { operation: 'delete', image: 'x.png' }).to_s).to include('Unauthorized')
    end
  end
end
