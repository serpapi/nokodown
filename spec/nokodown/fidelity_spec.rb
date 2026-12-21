# frozen_string_literal: true

RSpec.describe "Fidelity of the conversion" do
  let(:opening) { "<p>The kettle boils a litre of water in under three minutes, and the base swivels for left and right handed use.</p>" }
  let(:closing) { "<p>After two months of daily use the steel shows no marks, and the filter still lifts out without a tool.</p>" }

  def page(body)
    html = "<html><head><title>Offer</title></head><body><main><h1>Offer</h1>#{opening}#{body}#{closing}</main></body></html>"
    Nokodown.to_markdown(html, url: "https://example.com/offer")
  end

  describe "tables" do
    it "fills the cells that a header spans and escapes pipes" do
      table = '<table><caption>Plans</caption><thead><tr><th rowspan="2">Plan</th><th colspan="2">Price</th></tr>' \
              "<tr><th>Monthly</th><th>Yearly</th></tr></thead><tbody><tr><td>Basic</td><td>$5</td><td>$50</td></tr>" \
              '<tr><td>Pro | Team</td><td colspan="2">Ask <b>sales</b></td></tr></tbody></table>'

      convert(table).should == "Plans\n\n| Plan | Price |  |\n| --- | --- | --- |\n| Plan | Monthly | Yearly |\n" \
                               "| Basic | $5 | $50 |\n| Pro \\| Team | Ask **sales** |  |"
    end

    it "reads rows and cells that were never closed" do
      convert("<table><tr><th>Name<th>Size<tr><td>Kettle<td>1.7 l<tr><td>Jug<td>2 l</table>")
        .should == "| Name | Size |\n| --- | --- |\n| Kettle | 1.7 l |\n| Jug | 2 l |"
    end
  end

  describe "lists and quotes" do
    it "keeps ordered and unordered lists inside one another" do
      list = "<ul><li>Fruit<ol><li>Apple<ul><li>Green</li></ul></li><li>Pear</li></ol></li>" \
             '<li><p>Veg</p><p>Second paragraph</p></li><li><input type="checkbox" checked> Done</li></ul>'

      convert(list).should == "- Fruit\n  1. Apple\n     - Green\n  2. Pear\n\n- Veg\n\n  Second paragraph\n\n- [x] Done"
    end

    it "keeps a list and a quote inside a quote" do
      convert("<blockquote><p>First line</p><ul><li>One</li><li>Two</li></ul><blockquote><p>Inner</p></blockquote></blockquote>")
        .should == "> First line\n>\n> - One\n> - Two\n>\n> > Inner"
    end

    it "writes a definition list and an open disclosure as text" do
      convert("<details><summary>Shipping</summary><p>Ships in two days.</p></details><dl><dt>SKU</dt><dd>BK-17</dd><dt>Weight</dt><dd>1.2 kg</dd></dl>")
        .should == "**Shipping**\n\nShips in two days.\n\n- **SKU**: BK-17\n- **Weight**: 1.2 kg"
    end
  end

  describe "text that looks like markup" do
    it "escapes what would start a heading, a quote, emphasis, code, a link or a tag" do
      convert("<p># not a heading</p><p>&gt; not a quote</p><p>*plain* and _plain_</p><p>&lt;div&gt; and `ticks` and [text](url)</p>")
        .should == "\\# not a heading\n\n\\> not a quote\n\n\\*plain\\* and \\_plain\\_\n\n\\<div> and \\`ticks\\` and [text\\](url)"
    end

    it "decodes entities once" do
      convert("<p>&amp;amp; &amp;lt;b&amp;gt; &#x1F600; &copy; 2026</p>").should == "&amp; &lt;b&gt; 😀 © 2026"
    end
  end

  describe "links, images and code" do
    it "resolves addresses, drops tracking parameters and escapes brackets in alt text" do
      convert('<p><a href="../up?utm_source=x&amp;id=7#frag">Up</a> <img src="img/a b.png" alt="Side ] view"> <img srcset="s.jpg 1x, l.jpg 2x" alt="Set"></p>')
        .should == "[Up](https://example.com/up?id=7#frag) ![Side \\] view](https://example.com/dir/img/a%20b.png) ![Set](https://example.com/dir/l.jpg)"
    end

    it "names the language of a block and fences code that holds a fence" do
      convert(%(<pre><code class="language-ruby">puts "hi"\n```nested```</code></pre><div class="highlight highlight-source-python"><pre>print(1)</pre></div>))
        .should == "````ruby\nputs \"hi\"\n```nested```\n````\n\n```python\nprint(1)\n```"
    end
  end

  describe "content shown twice" do
    it "keeps one copy of a paragraph and of a picture" do
      twice = "<p>The same paragraph is rendered twice on this page, once for wide screens and once for narrow ones, so both see it.</p>"
      markdown = page(%(<div class="desktop-only">#{twice}</div><div class="mobile-only">#{twice}</div>) +
                      '<p><img src="/a.png" alt="Diagram of the kettle"></p><p>Text between the two copies of the picture explains the diagram.</p>' \
                      '<p><img src="/a.png" alt="Diagram of the kettle"></p>')

      markdown.scan("The same paragraph is rendered twice").size.should == 1
      markdown.scan("![Diagram of the kettle]").size.should == 1
    end
  end

  describe "short content" do
    it "keeps the short lines of a product page" do
      html = '<html><head><title>Blue kettle | Shop</title><meta property="og:type" content="product"></head><body>' \
             '<header><nav><a href="/">Home</a><a href="/kettles">Kettles</a><a href="/cart">Cart</a></nav></header>' \
             '<main><h1>Blue kettle</h1><p class="price">$39.00</p><p>SKU: BK-17</p><p>In stock</p><button>Add to cart</button>' \
             "<ul><li>1.7 l</li><li>3000 W</li><li>Cordless</li></ul><details><summary>Returns</summary><p>Free within 30 days.</p></details></main>" \
             "<footer><p>© 2026 Shop. All rights reserved.</p></footer></body></html>"

      Nokodown.to_markdown(html, url: "https://shop.example.com/products/blue-kettle")
              .should == "# Blue kettle\n\n$39.00\n\nSKU: BK-17\n\nIn stock\n\n- 1.7 l\n- 3000 W\n- Cordless\n\n**Returns**\n\nFree within 30 days."
    end
  end

  describe "pages that are cut short or broken" do
    it "converts what came before a tag that never ends" do
      html = "<html><head><title>Cut</title></head><body><main><h1>Cut page</h1><p>The page ends in the middle of a tag, " \
             'as a download cut short does.</p><p>Second paragraph <a href="/x'

      Nokodown.to_markdown(html, url: "https://example.com/a")
              .should == "# Cut page\n\nThe page ends in the middle of a tag, as a download cut short does.\n\nSecond paragraph"
    end

    it "reads tags that were never closed and ignores end tags without a start" do
      convert("<div><p>First <b>bold</p><p>Second</b> para<ul><li>One<li>Two</ul>").should == "First **bold**\n\n**Second** para\n\n- One\n- Two"
      convert("</div></p><p>Text</span> after</p></table>").should == "Text after"
    end

    it "keeps the text around bytes that are not valid in the page's encoding" do
      markdown = Nokodown.to_markdown("<body><p>Caf\xC3\xA9 au lait and na\xC3\xAFve \xC3 text</p><p>Next \xE2\x82 line</p></body>".b, main_content: false)

      markdown.should include("Café au lait and naïve")
      markdown.should include("Next")
      markdown.should be_valid_encoding
    end

    it "gives nothing for input without a page" do
      [nil, "", " \n ", "<html></html>"].each { |input| Nokodown.extract(input).markdown.should == "" }
    end
  end
end
