# frozen_string_literal: true

require 'rails_helper'

# The media of a concepts card is HTML the site renders as is (#245): almost
# anything goes, except what runs code or sends the reader to it.
RSpec.describe MediaHtmlPolicy do
  def violations(html) = described_class.violations(html)

  it 'lets through HTML, SVG, inline styles and style blocks' do
    html = <<~HTML
      <style>.toks span { background: #eef; border-radius: 4px; background-image: url(https://x.example/a.png) }</style>
      <div class="toks" style="display:flex; gap: 4px; color: rgb(0 0 0 / 50%)"><span>to</span><span>ken</span></div>
      <figure><img src="https://kleer-images.s3.sa-east-1.amazonaws.com/a.webp" alt="a"
                   srcset="/a-1x.webp 1x, /a-2x.webp 2x"><figcaption>Un <a href="/es/recursos/x">enlace</a></figcaption></figure>
      <svg viewBox="0 0 10 10" xmlns="http://www.w3.org/2000/svg"><defs><linearGradient id="g"/></defs>
        <circle cx="5" cy="5" r="4" fill="url(#g)"><animate attributeName="r" from="1" to="4" dur="1s"/></circle>
        <a href="https://kleer.la"><text x="1" y="9">K</text></a></svg>
      <table><tr><td>1</td></tr></table>
      <img src="data:image/png;base64,iVBORw0KGgo=">
    HTML

    expect(violations(html)).to eq([])
  end

  it 'refuses scripts, frames, forms and the like' do
    expect(violations('<script>alert(1)</script>')).to eq(['<script> is not allowed'])
    expect(violations('<svg><script>alert(1)</script></svg>')).to eq(['<script> is not allowed'])
    expect(violations('<iframe src="https://x.example"></iframe>')).to eq(['<iframe> is not allowed'])
    expect(violations('<form action="https://x.example"><input name="email"></form>'))
      .to contain_exactly('<form> is not allowed', '<input> is not allowed')
    expect(violations('<meta http-equiv="refresh" content="0;url=https://x.example">')).to eq(['<meta> is not allowed'])
  end

  it 'refuses event handlers, in HTML and in SVG' do
    expect(violations('<img src="/a.png" onerror="alert(1)">').join).to include('onerror')
    expect(violations('<svg onload="alert(1)"></svg>').join).to include('onload')
  end

  it 'refuses links to code, however they are written' do
    expect(violations('<a href="javascript:alert(1)">x</a>').join).to include('href=')
    expect(violations('<a href="java&#x09;script:alert(1)">x</a>').join).to include('href=')
    expect(violations('<a href=" JaVaScRiPt:alert(1)">x</a>').join).to include('href=')
    expect(violations('<a href="data:text/html,<script>alert(1)</script>">x</a>').join).to include('href=')
    expect(violations('<svg><a xlink:href="javascript:alert(1)"><text>x</text></a></svg>').join).to include('href=')
    expect(violations('<img srcset="/a.png 1x, javascript:alert(1) 2x">').join).to include('srcset=')
  end

  it 'refuses an SVG animation that rewrites a link' do
    html = '<svg><a href="/x"><set attributeName="href" to="javascript:alert(1)"/><text>x</text></a></svg>'

    expect(violations(html)).to include('<set> changing a link')
  end

  it 'refuses CSS that imports or evaluates, even escaped' do
    expect(violations('<style>@import url(https://x.example/a.css);</style>')).to eq(['<style> has @import'])
    expect(violations('<div style="background:url(javascript:alert(1))"></div>').join).to include('javascript:')
    expect(violations('<div style="background:url(data:text/html,x)"></div>').join).to include('url(data:text/html')
    expect(violations('<div style="background:url(\'\\6a avascript:alert(1)\')"></div>').join).to include('javascript:')
    expect(violations('<div style="width: expression(alert(1))"></div>').join).to include('expression()')
  end

  it 'turns Markdown links to code into violations too, as rendered HTML' do
    expect(violations('<p><a href="javascript:alert(1)">x</a></p>')).not_to be_empty
  end

  it 'cleans what it refuses and keeps the rest' do
    clean = described_class.clean('<div style="color:red" onclick="x()"><script>x()</script><b>ok</b></div>')

    expect(clean).to eq('<div style="color:red"><b>ok</b></div>')
  end
end
