# frozen_string_literal: true

RSpec.describe "Sections of related content" do
  let(:sentences) do
    [
      "The kettle boils a litre of water in under three minutes, and the base swivels for left and right handed use.",
      "A concealed element keeps limescale away from the water, so descaling takes a rinse rather than an afternoon.",
      "The lid opens with one hand, the spout pours without dripping, and the handle stays cool at a full boil.",
      "Three temperature presets cover green tea, coffee and a rolling boil, each held for up to thirty minutes.",
      "We measured the noise at one metre and found it quieter than every other kettle we tested this year.",
      "The cord wraps under the base, which leaves the worktop clear and makes the kettle easy to put away.",
      "After two months of daily use the steel shows no marks, and the filter still lifts out without a tool.",
      "It costs more than the plastic models, but the warranty runs for five years and covers the element."
    ]
  end

  def paragraphs(range)
    sentences[range].each_slice(2).map { |pair| "<p>#{pair.join(' ')}</p>" }.join
  end

  def cards(names, path: "/products", excerpt: nil)
    names.map do |name|
      %(<li class="card"><a href="#{path}/#{name.downcase}"><img src="/img/#{name.downcase}.jpg" alt=""><h3>Steel #{name} with a brushed finish</h3></a>) +
        (excerpt ? "<p>#{excerpt} #{name}.</p>" : %(<span class="price">$49.00</span>)) + "</li>"
    end.join
  end

  def product(body, **options)
    html = "<html><head><title>Blue kettle</title><meta property=\"og:type\" content=\"product\"></head>" \
           "<body><main><h1>Blue kettle</h1>#{body}</main></body></html>"
    Nokodown.extract(html, url: "https://shop.example.com/products/blue-kettle", **options)
  end

  def article(body, **options)
    html = "<html><head><title>Kettles compared</title><meta property=\"og:type\" content=\"article\"></head>" \
           "<body><article><h1>Kettles compared</h1>#{body}</article></body></html>"
    Nokodown.extract(html, url: "https://example.com/blog/kettles-compared", **options)
  end

  let(:specs) { '<div class="specs"><h2>Specifications</h2><ul><li>Capacity: 1.7 l</li><li>Power: 3000 W</li></ul></div>' }

  describe "cross-selling on product pages" do
    it "recognizes products marked up with microdata even without an Open Graph type" do
      html = %(<main itemscope itemtype="https://schema.org/Product"><h1>Blue kettle</h1>#{paragraphs(0..7)}) +
             %(<section><h2>Similar items</h2><ul>#{cards(%w[Toaster Grinder])}</ul></section>#{specs}</main>)
      markdown = Nokodown.to_markdown(html, url: "https://shop.example.com/kettle")

      markdown.should_not include("Similar items")
      markdown.should_not include("Steel Toaster")
      markdown.should include("## Specifications")
    end

    it "keeps linked diagrams and installation instructions in articles and untyped guides" do
      plates = %w[22 30 14].map do |size|
        %(<div class="plate"><a href="/plate/#{size}"><img src="/#{size}.jpg" alt="">Plate #{size}</a>) +
          %(<p>Leave #{size} mm below the cable connector. Fit the bracket inside the enclosure.</p></div>)
      end.join
      body = paragraphs(0..7) + "<section><h2>Related products</h2>#{plates}</section>"
      guide = Nokodown.to_markdown("<main><h1>Fitting the enclosure</h1>#{body}</main>", url: "https://example.com/install")

      [guide, article(body).markdown].each do |markdown|
        markdown.should include("## Related products")
        %w[22 30 14].each { |size| markdown.should include("Leave #{size} mm") }
      end
    end

    it "keeps the page's linked heading and details beside a carousel" do
      html = %(<html><head><title>Blue kettle</title><meta property="og:type" content="product"></head><body><main>) +
             %(<div class="top"><h2>Similar items</h2><div class="row"><ul>#{cards(%w[Toaster Grinder])}</ul></div>) +
             %(<div class="row"><h1><a href="/item">Blue kettle</a></h1><p>Ended Sat, Nov 02, 04:33 AM</p><p>Condition: used</p></div></div>) +
             %(<div class="details">#{paragraphs(0..3)}</div>#{specs}</main></body></html>)
      markdown = Nokodown.to_markdown(html, url: "https://shop.example.com/kettle")

      markdown.should include("[Blue kettle](https://shop.example.com/item)")
      markdown.should include("Condition: used")
    end

    it "stops at the next heading even when both rows share a container" do
      markdown = product(
        %(<section><h2>Similar items</h2><div class="row"><ul>#{cards(%w[Toaster Grinder])}</ul></div>) +
        %(<div class="row"><h2>Installation</h2><p>Allow 12 cm between the kettle and the wall. ) +
        %(<a href="/manual.pdf">View diagram</a></p></div></section>#{paragraphs(0..7)})
      ).markdown

      markdown.should include("## Installation")
      markdown.should include("Allow 12 cm")
      markdown.should include("[View diagram](https://shop.example.com/manual.pdf)")
    end

    it "keeps a note or diagram inside the heading's wrapper" do
      ['<p>Current item is not food safe.</p>', '<a href="/manual.pdf"><img src="/care.jpg" alt="Current item care"></a>'].each do |extra|
        markdown = product(
          %(<section><div><h2>Similar items</h2>#{extra}</div><ul>#{cards(%w[Toaster Grinder])}</ul></section>) +
          %(<div class="details">#{paragraphs(0..3)}</div>#{specs})
        ).markdown

        markdown.should include("Current item")
      end
    end

    it "drops the cards under a heading that offers other products, and keeps what follows" do
      markdown = product(
        %(<div class="details">#{paragraphs(0..3)}</div>) +
        %(<section class="more"><div class="head"><h2>You may also like</h2></div><ul>#{cards(%w[Toaster Grinder Scale])}</ul></section>) +
        specs + %(<div class="care">#{paragraphs(4..7)}</div>)
      ).markdown

      markdown.should_not include("You may also like")
      markdown.should_not include("Steel Toaster")
      markdown.should_not include("$49.00")
      markdown.should include("## Specifications")
      markdown.should include("- Capacity: 1.7 l")
      markdown.should include("A concealed element")
      markdown.should include("the warranty runs for five years")
    end

    it "drops cards that follow the heading as siblings, up to the next section" do
      markdown = product(
        %(<div class="details">#{paragraphs(0..3)}</div><h2>Customers also bought</h2>) +
        %w[Toaster Grinder Scale].map { |name| %(<div class="card"><a href="/products/#{name.downcase}">Steel #{name} with a brushed finish</a><span>$49.00</span></div>) }.join +
        specs + paragraphs(4..7)
      ).markdown

      markdown.should_not include("Customers also bought")
      markdown.should_not include("Steel Grinder")
      markdown.should include("## Specifications")
      markdown.should include("- Power: 3000 W")
    end

    it "reads the heading in capitals and with ligatures" do
      ["YOU MAY ALSO LIKE", "Cu\uFB06omers Also Bought:"].each do |heading|
        markdown = product(
          %(<div class="details">#{paragraphs(0..3)}</div>) +
          %(<section class="more"><div class="head"><h2>#{heading}</h2></div><ul>#{cards(%w[Toaster Grinder Scale])}</ul></section>) +
          specs + %(<div class="care">#{paragraphs(4..7)}</div>)
        ).markdown

        markdown.should_not include("Steel Toaster")
        markdown.should include("## Specifications")
      end
    end

    it "finds the cards beside a wrapper that holds the heading and a label" do
      markdown = product(
        %(<div class="details">#{paragraphs(0..3)}</div>) +
        %(<div class="module"><div class="bar"><div class="title"><h2>People who viewed this item also viewed</h2></div>) +
        %(<div class="note">Sponsored</div></div><ul>#{cards(%w[Toaster Grinder Scale])}</ul></div>) +
        specs + paragraphs(4..7)
      ).markdown

      markdown.should_not include("also viewed")
      markdown.should_not include("Sponsored")
      markdown.should_not include("Steel Scale")
      markdown.should include("## Specifications")
    end

    it "recognizes a sponsored label spelled out in spans beside a recommendations link" do
      token = "afaea44a-990f-404e-bf88-5c63ec8c8ed5"
      label = "Sponsored".chars.map do |letter|
        %(<span class="label #{token}">#{letter}</span><span>#{token}</span><span class="filler">X</span>)
      end.join
      render = lambda do |extra, link|
        product(
          %(<div class="details">#{paragraphs(0..3)}</div><section><div class="bar">) +
          %(<div><div><h2>Similar items</h2></div><div><div>#{label}#{extra}</div></div></div>) +
          %(<div>#{link}</div></div><ul>#{cards(%w[Toaster Grinder Scale])}</ul></section>#{specs}) +
          paragraphs(4..7)
        ).markdown
      end

      more = '<a class="recommendations-see-all" href="/recommendations">See all</a>'
      markdown = render.call("", more)
      markdown.should_not include("Similar items")
      markdown.should_not include("Steel Toaster")
      markdown.should_not include(token)
      markdown.should include("## Specifications")
      render.call("<span>Current item is not food safe.</span>", more).should include("Current item")
      render.call("", '<a href="/manual.pdf">See all</a>').should include("manual.pdf")
    end

    it "takes only the cards when they open the page, not the item below them" do
      markdown = product(
        %(<div class="module"><h2>Similar items</h2><ul>#{cards(%w[Toaster Grinder Scale])}</ul></div>) +
        %(<div class="summary"><p>Ended</p><p>Sat, Nov 02, 04:33 AM</p><p>Condition: used</p></div>) +
        %(<div class="details">#{paragraphs(0..7)}</div>)
      ).markdown

      markdown.should_not include("Similar items")
      markdown.should_not include("Steel Toaster")
      markdown.should include("Sat, Nov 02, 04:33 AM")
      markdown.should include("Condition: used")
    end

    it "leaves other sections of a container that the heading opens" do
      markdown = product(
        %(<div class="details">#{paragraphs(0..3)}</div>) +
        %(<div class="lower"><h2>Frequently bought together</h2><ul>#{cards(%w[Toaster Grinder Scale])}</ul>) +
        %(<h3>In the box</h3><ul class="box"><li>Kettle</li><li>Base</li><li>Filter</li></ul></div>) + paragraphs(4..7)
      ).markdown

      markdown.should_not include("Frequently bought together")
      markdown.should_not include("Steel Toaster")
      markdown.should include("### In the box")
      markdown.should include("- Filter")
    end

    it "gives the same content without links" do
      body = %(<div class="details">#{paragraphs(0..3)}</div>) +
             %(<section><h2>You might also like</h2><ul>#{cards(%w[Toaster Grinder Scale])}</ul></section>) + specs + paragraphs(4..7)
      plain = product(body, links: false).markdown

      plain.should_not include("You might also like")
      plain.should_not include("Steel Toaster")
      plain.should include("## Specifications")
    end

    it "keeps a comparison table under such a heading" do
      table = "<table><thead><tr><th>Model</th><th>Capacity</th><th>Power</th></tr></thead><tbody>" \
              "<tr><td>Blue kettle</td><td>1.7 l</td><td>3000 W</td></tr><tr><td>Steel kettle</td><td>1.5 l</td><td>2400 W</td></tr></tbody></table>"
      markdown = product(%(<div class="details">#{paragraphs(0..3)}</div><section><h2>Similar products</h2>#{table}</section>) + paragraphs(4..7)).markdown

      markdown.should include("## Similar products")
      markdown.should include("| Steel kettle | 1.5 l | 2400 W |")
    end

    it "keeps prose under such a heading" do
      markdown = product(
        %(<div class="details">#{paragraphs(0..3)}</div><section><h2>Related products</h2>#{paragraphs(4..7)}</section>)
      ).markdown

      markdown.should include("## Related products")
      markdown.should include("We measured the noise at one metre")
    end

    it "keeps a heading that only resembles one" do
      markdown = product(
        %(<div class="details">#{paragraphs(0..3)}</div><section><h2>Why you might like it</h2>) +
        %(<ul><li>Quiet boil</li><li>Five year warranty</li><li>Cool handle</li></ul></section>) + paragraphs(4..7)
      ).markdown

      markdown.should include("## Why you might like it")
      markdown.should include("- Five year warranty")
    end

    it "keeps a list without links or pictures under such a heading" do
      ["Related products", "Customers also bought"].each do |heading|
        markdown = product(
          %(<div class="details">#{paragraphs(0..3)}</div><h2>#{heading}</h2>) +
          "<ul><li>Kettle Pro: adds a thermometer</li><li>Kettle Mini: a travel model of 0.8 l</li></ul>" + paragraphs(4..7)
        ).markdown

        markdown.should include("## #{heading}")
        markdown.should include("- Kettle Pro: adds a thermometer")
      end
    end

    it "keeps cards under a heading that goes on to say something else" do
      ["Users also liked the new dark mode", "Similar products are hard to find", "Pairs well with"].each do |heading|
        markdown = product(
          %(<div class="details">#{paragraphs(0..3)}</div>) +
          %(<section class="more"><div class="head"><h2>#{heading}</h2></div><ul>#{cards(%w[Toaster Grinder Scale])}</ul></section>) +
          specs + %(<div class="care">#{paragraphs(4..7)}</div>)
        ).markdown

        markdown.should include("## #{heading}")
        markdown.should include("Steel Grinder with a brushed finish")
      end
    end

    it "keeps the paragraphs that follow cards written as paragraphs" do
      markdown = product(
        %(<div class="details">#{paragraphs(0..3)}</div><h3>You may also like</h3>) +
        %(<p><a href="/products/glass">Glass kettle, 1.5 litres</a></p><p><a href="/products/steel">Steel kettle, 1.7 litres</a></p>) +
        "<p>Nobody was hurt.</p><p>Retailers have pulled the stock.</p><p>Claims can be made online.</p>" + paragraphs(4..7)
      ).markdown

      markdown.should_not include("You may also like")
      markdown.should_not include("Glass kettle, 1.5 litres")
      markdown.should include("Nobody was hurt.")
      markdown.should include("Retailers have pulled the stock.")
      markdown.should include("Claims can be made online.")
    end

    it "keeps rows of the same class that are not cards" do
      rows = %w[toaster grinder].map { |name| %(<div class="row"><a href="/products/#{name}">Steel #{name} with a brushed finish</a> $49</div>) }.join
      markdown = product(
        %(<div class="details">#{paragraphs(0..3)}</div><h3>Similar items</h3>#{rows}) +
        %(<div class="row"><b>Shipping</b> Free over $50, in two days</div><div class="row"><b>Returns</b> Thirty days, no questions</div>) +
        paragraphs(4..7)
      ).markdown

      markdown.should_not include("Similar items")
      markdown.should_not include("Steel grinder")
      markdown.should include("Free over $50, in two days")
      markdown.should include("Thirty days, no questions")
    end

    it "keeps rows of the same class that end in a link of their own" do
      rows = %w[toaster grinder].map { |name| %(<div class="row"><a href="/products/#{name}">Steel #{name} with a brushed finish</a> $49</div>) }.join
      markdown = product(
        %(<div class="details">#{paragraphs(0..3)}</div><h3>Similar items</h3>#{rows}) +
        %(<div class="row"><b>Shipping</b> Free over $50, in two days, <a href="/shipping">details</a></div>) +
        %(<div class="row"><b>Returns</b> Thirty days, no questions, <a href="/returns">policy</a></div>) + paragraphs(4..7)
      ).markdown

      markdown.should_not include("Steel grinder")
      markdown.should include("Free over $50, in two days")
      markdown.should include("Thirty days, no questions")
    end

    it "keeps a list with a class but without links or pictures" do
      markdown = product(
        %(<div class="details">#{paragraphs(0..3)}</div><h2>Related products</h2>) +
        %(<ul class="models"><li>Kettle Pro: adds a thermometer</li><li>Kettle Mini: a travel model of 0.8 l</li></ul>) + paragraphs(4..7)
      ).markdown

      markdown.should include("## Related products")
      markdown.should include("- Kettle Mini: a travel model of 0.8 l")
    end

    it "keeps code and quotes under such a heading" do
      ["<pre>kettle --boil --litres 1</pre>", "<blockquote><p>It boils faster than any kettle we have had.</p></blockquote>"].each do |block|
        markdown = product(
          %(<div class="details">#{paragraphs(0..3)}</div>) +
          %(<section class="more"><div class="head"><h2>You may also like</h2></div><ul>#{cards(%w[Toaster Grinder Scale])}<li class="card">#{block}</li></ul></section>) +
          specs + %(<div class="care">#{paragraphs(4..7)}</div>)
        ).markdown

        markdown.should include("## You may also like")
        markdown.should include("Steel Grinder with a brushed finish")
      end
    end

    it "keeps a card whose own title reads like such a heading" do
      titles = ["How we test kettles", "You May Also Like These Five Books", "Descaling in ten minutes", "A year with the copper kettle", "Why steel dents"]
      posts = titles.each_with_index.map do |title, index|
        %(<article class="post"><h2><a href="/blog/#{index}">#{title}</a></h2><p>Post #{index} opens with a sentence that says what it is about and why it was written.</p></article>)
      end.join
      html = "<html><head><title>Blog</title></head><body><main><h1>Blog</h1><p>#{sentences.join(' ')}</p>#{posts}</main></body></html>"
      markdown = Nokodown.to_markdown(html, url: "https://example.com/blog")

      titles.each { |title| markdown.should include(title) }
    end

    it "keeps a picture without a caption that stands before the heading" do
      markdown = product(
        %(<div class="details">#{paragraphs(0..3)}</div>) +
        %(<section class="more"><img src="/img/chart.png" alt="Chart of boil times for the six kettles"><h2>You may also like</h2>) +
        %(<ul>#{cards(%w[Toaster Grinder Scale])}</ul></section>) + specs + %(<div class="care">#{paragraphs(4..7)}</div>)
      ).markdown

      markdown.should include("![Chart of boil times for the six kettles](https://shop.example.com/img/chart.png)")
      markdown.should_not include("Steel Toaster")
    end

    it "keeps a picture in a wrapper of its own that stands before the heading" do
      markdown = product(
        %(<div class="details">#{paragraphs(0..3)}</div>) +
        %(<section class="more"><div class="shot"><img src="/img/chart.png" alt="Chart of boil times for the six kettles"></div>) +
        %(<h2>You may also like</h2><ul>#{cards(%w[Toaster Grinder Scale])}</ul></section>) + specs + %(<div class="care">#{paragraphs(4..7)}</div>)
      ).markdown

      markdown.should include("![Chart of boil times for the six kettles](https://shop.example.com/img/chart.png)")
      markdown.should_not include("You may also like")
      markdown.should_not include("Steel Toaster")
    end

    it "ends the run of cards at an element without text" do
      rows = %w[toaster grinder].map { |name| %(<div class="row"><a href="/products/#{name}">Steel #{name} with a brushed finish</a></div>) }.join
      parts = %w[filter lid].map { |name| %(<div class="row"><a href="/parts/#{name}">Spare #{name} for the blue kettle</a></div>) }.join
      markdown = product(
        %(<div class="details">#{paragraphs(0..3)}</div><h3>Similar items</h3>#{rows}<div class="rule"></div>#{parts}) + paragraphs(4..7)
      ).markdown

      markdown.should_not include("Similar items")
      markdown.should_not include("Steel grinder")
      markdown.should include("Spare filter for the blue kettle")
      markdown.should include("Spare lid for the blue kettle")
    end

    it "finds the cards inside inline wrappers that hold them all" do
      long = %w[Toaster Grinder Scale Blender].map do |name|
        %(<div class="card"><a href="/products/#{name.downcase}">Steel #{name} with a brushed finish and a five year warranty on every part</a><span>$49.00</span></div>)
      end.join
      markdown = product(
        %(<div class="details">#{paragraphs(0..3)}</div><section class="more"><h2>You may also like</h2>) +
        %(<span class="rail"><span class="track">#{long}</span></span></section>) + specs + %(<div class="care">#{paragraphs(4..7)}</div>)
      ).markdown

      markdown.should_not include("You may also like")
      markdown.should_not include("Steel Blender")
      markdown.should include("## Specifications")
    end

    it "takes the links and keeps a long paragraph with a link in it in the heading's element" do
      prose = "If the blue kettle is too large for your kitchen, the same maker sells a one litre model with the same concealed " \
              "element, the same lid and the same five year warranty, and for offices there is " \
              "<a href=\"/products/urn\">a ten litre urn</a> that keeps water at a set temperature all day and switches itself off " \
              "at night, which we found worth its price after a month of use."
      links = %w[toaster grinder].map { |name| %(<a href="/products/#{name}">Steel #{name}</a>) }.join(" ")
      markdown = product(
        %(<div class="details">#{paragraphs(0..7)}<div class="also"><h2>You may also like</h2>#{links}<p class="note">#{prose}</p></div></div>) + specs
      ).markdown

      markdown.should_not include("You may also like")
      markdown.should_not include("Steel grinder")
      markdown.should include("[a ten litre urn](https://shop.example.com/products/urn)")
    end

    it "keeps words without an element of their own beside the cards in the heading's element" do
      markdown = product(
        %(<div class="details">#{paragraphs(0..3)}<section class="more"><h2>You may also like</h2>Ships in two days.) +
        %(<ul>#{cards(%w[Toaster Grinder Scale])}</ul></section>#{paragraphs(4..7)}</div>) + specs
      ).markdown

      markdown.should include("Ships in two days.")
    end

    it "keeps a block that holds more excerpts than titles" do
      excerpt = lambda do |name|
        %(<p>The steel #{name} comes from <a href="/products/#{name}">the maker of the blue kettle</a>, with the same finish, ) +
          "the same five year warranty and a cord that wraps away under its base when it is not in use.</p>"
      end
      pairs = %w[toaster grinder].map { |name| %(<div class="pair">#{excerpt.call(name)}<span class="name">Steel #{name}</span></div>) }.join
      markdown = product(
        %(<div class="details">#{paragraphs(0..7)}<section class="more"><h2>You may also like</h2>#{pairs}) +
        %(<div class="pair">#{excerpt.call('scale')}</div></section></div>) + specs
      ).markdown

      markdown.should include("## You may also like")
      markdown.should include("The steel grinder comes from [the maker of the blue kettle](https://shop.example.com/products/grinder)")
    end

    it "does not take one title and one text for a block of cards" do
      text = "The matching toaster comes in <a href=\"/products/toaster\">the same blue</a> and takes four slices at a time, with a " \
             "tray for crumbs that slides out from the front."
      markdown = product(
        %(<div class="details">#{paragraphs(0..7)}<section class="more"><h2>You may also like</h2>) +
        %(<p class="t"><a href="/products/grinder">Steel grinder with a brushed finish and a glass jar</a></p><p class="t">#{text}</p></section></div>) + specs
      ).markdown

      markdown.should include("## You may also like")
      markdown.should include("takes four slices at a time")
    end

    it "does not take a single card for a block of cards" do
      card = %(<div class="card"><a href="/products/toaster"><img src="/img/toaster.jpg" alt=""><span>Steel toaster with a brushed finish and four slots</span></a></div>)
      markdown = product(
        %(<div class="details">#{paragraphs(0..3)}<section class="more"><h2>You may also like</h2>#{card}</section>#{paragraphs(4..7)}</div>) + specs
      ).markdown

      markdown.should include("## You may also like")
    end

    it "keeps the cards when under 200 characters would be left without them" do
      markdown = product(
        %(<div class="details"><p>#{sentences[0]}</p><p>#{sentences[2]}</p>) +
        %(<section class="more"><h2>You may also like</h2><ul>#{cards(%w[Toaster Grinder Scale])}</ul></section></div>)
      ).markdown

      markdown.should include("## You may also like")
      markdown.should include("Steel Grinder with a brushed finish")
    end

    it "takes the cards and leaves a block of another shape in the heading's element" do
      help = %(<div class="help"><a href="/help/returns">Returns within thirty days</a> <a href="/help/delivery">Delivery in two working days</a></div>)
      markdown = product(
        %(<div class="details">#{paragraphs(0..3)}<section class="more"><h2>You may also like</h2>) +
        %(<ul>#{cards(%w[Toaster Grinder Scale])}</ul>#{help}</section>#{paragraphs(4..7)}</div>) + specs
      ).markdown

      markdown.should_not include("You may also like")
      markdown.should_not include("Steel Grinder")
      markdown.should include("[Returns within thirty days](https://shop.example.com/help/returns)")
    end

    it "ends the run of cards at one that holds a table of data" do
      rows = %w[toaster grinder].map { |name| %(<div class="row"><a href="/products/#{name}">Steel #{name} with a brushed finish</a></div>) }.join
      models = { "blue" => "Blue kettle with a steel base", "small" => "Small kettle for one or two cups", "urn" => "Urn for offices and events" }
      table = %(<div class="row"><table><tr><th>Model</th><th>Litres</th></tr>) +
              models.map { |path, name| %(<tr><td><a href="/products/#{path}">#{name}</a></td><td>1.7</td></tr>) }.join + "</table></div>"
      markdown = product(
        %(<div class="details">#{paragraphs(0..3)}</div><h3>Similar items</h3>#{rows}#{table}) + paragraphs(4..7)
      ).markdown

      markdown.should_not include("Similar items")
      markdown.should_not include("Steel grinder")
      markdown.should include("| [Urn for offices and events](https://shop.example.com/products/urn) | 1.7 |")
    end

    it "keeps a list of posts when the first one's title reads like such a heading" do
      titles = ["You May Also Like These Five Books", "How we test kettles", "Descaling in ten minutes", "A year with the copper kettle"]
      posts = titles.each_with_index.map do |title, index|
        %(<article class="post"><h2><a href="/blog/#{index}">#{title}</a></h2><p>Post #{index} opens with a sentence that says what it is about and why.</p></article>)
      end.join
      markdown = product(%(<div class="details">#{paragraphs(0..7)}#{paragraphs(0..7).gsub('kettle', 'pot')}<div class="posts">#{posts}</div></div>)).markdown

      titles.each { |title| markdown.should include(title) }
    end

    it "keeps blocks of the heading's own shape when its block has a place for cards that is empty" do
      markdown = product(
        paragraphs(0..7) + %(<div class="block"><h2>You may also like</h2><div id="recs"></div></div>) +
        %(<div class="block"><h3>Shipping</h3><p>Free over fifty pounds, in two days, <a href="/shipping">details</a></p></div>) +
        %(<div class="block"><h3>Returns</h3><p>Thirty days, no questions asked, <a href="/returns">policy</a></p></div>)
      ).markdown

      markdown.should include("Free over fifty pounds")
      markdown.should include("Thirty days, no questions asked")
    end

    it "keeps a list under such a heading when one of its items holds no link or picture" do
      steps = %(<ol class="steps"><li class="step">In the admin, open <a href="/admin/themes">Online Store and then Themes</a>.</li>) +
              %(<li class="step">Click Customize, then open <a href="/admin/editor">Product recommendations</a> in the list.</li>) +
              %(<li class="step">Choose how many products to show, then save the theme.</li></ol>)
      wrapped = %(<div class="how"><div class="inner">#{steps}</div></div>)
      [steps, wrapped, "<div>#{wrapped}</div>", %(#{steps}<p><a href="/all">View all products</a></p>)].each do |list|
        markdown = product(%(<div class="details">#{paragraphs(0..3)}<section><h2>Related products</h2>#{list}</section>#{paragraphs(4..7)}</div>)).markdown

        markdown.should include("## Related products")
        markdown.should include("[Product recommendations](https://shop.example.com/admin/editor)")
        markdown.should include("Choose how many products to show")
      end
    end

    it "drops cards that are links themselves" do
      tiles = %w[Toaster Grinder Scale].map { |name| %(<a class="tile" href="/products/#{name.downcase}">Steel #{name} with a brushed finish and a five year warranty</a>) }.join
      markdown = product(
        %(<div class="details">#{paragraphs(0..3)}<div class="rail"><h2>You may also like</h2>#{tiles}</div>#{paragraphs(4..7)}</div>) + specs
      ).markdown

      markdown.should_not include("You may also like")
      markdown.should_not include("Steel Grinder")
      markdown.should include("the warranty runs for five years")
    end

    it "takes the cards and keeps a note or a row of facts without a link in the heading's element" do
      note = product(
        %(<div class="details">#{paragraphs(0..3)}<section class="more"><h2>You may also like</h2>) +
        %(<ul>#{cards(%w[Toaster Grinder Scale])}</ul><p class="note">Dishwasher safe. Not for induction hobs.</p></section>#{paragraphs(4..7)}</div>) + specs
      ).markdown
      facts = product(
        %(<div class="top"><h2>Similar items</h2><div class="row"><ul>#{cards(%w[Toaster Grinder Scale])}</ul></div>) +
        %(<div class="row"><p>Ended</p><p>Sat, Nov 02, 04:33 AM</p><p>Condition: used</p></div></div>) +
        %(<div class="details">#{paragraphs(0..7)}</div>)
      ).markdown

      note.should_not include("You may also like")
      note.should_not include("Steel Grinder")
      note.should include("Dishwasher safe. Not for induction hobs.")
      facts.should_not include("Similar items")
      facts.should_not include("Steel Grinder")
      facts.should include("Condition: used")
    end

    it "keeps a note without a link that shares the cards' wrapper under the heading" do
      markdown = product(
        %(<div class="details">#{paragraphs(0..3)}<section class="more"><h2>Similar items</h2><div class="grid"><ul>#{cards(%w[Blender Juicer])}</ul>) +
        %(<p class="note">All prices include tax and delivery to your door.</p></div></section>#{paragraphs(4..7)}</div>) + specs
      ).markdown

      markdown.should include("All prices include tax and delivery to your door.")
    end

    it "drops cards in columns beside a column that holds only the wrapped heading" do
      columns = %w[Toaster Grinder Scale].map do |name|
        %(<div class="col"><a href="/products/#{name.downcase}"><img src="/img/#{name.downcase}.jpg" alt="">Steel #{name} with a brushed finish and a wide base</a></div>)
      end.join
      markdown = product(
        %(<div class="details">#{paragraphs(0..3)}<div class="col"><div class="head"><h2>You may also like</h2></div></div>#{columns}#{paragraphs(4..7)}</div>) + specs
      ).markdown

      markdown.should_not include("You may also like")
      markdown.should_not include("Steel Grinder")
      markdown.should include("the warranty runs for five years")
    end

    it "lets conditional cleaning stand when the cards went and what it took was links" do
      prose = Array.new(6) { |index| "<p>Paragraph #{index} of the page says a few things about the kettle, its base and the way it pours, with commas, too, and then goes on.</p>" }.join
      offers = Array.new(10) do |index|
        %(<li class="card"><a href="/shop/#{index}"><h3>The steel kettle number #{index} in blue with a brushed finish and a wide spout</h3></a><span>$40</span></li>)
      end.join
      tiles = Array.new(8) { |index| %(<div class="tile"><a href="/archive/#{index}">Tile #{index}: another story from the archive about kettles</a> <span>3 min</span></div>) }.join
      markdown = product(%(#{prose}<section class="more"><h2>You may also like</h2><ul>#{offers}</ul></section><div class="grid">#{tiles}</div>)).markdown

      markdown.should_not include("The steel kettle number 3")
      markdown.should_not include("Tile 3:")
      markdown.should include("Paragraph 5 of the page")
    end

    it "keeps a picture that stands before the heading in the same block" do
      markdown = product(
        %(<div class="details">#{paragraphs(0..3)}</div>) +
        %(<section class="more"><figure><img src="/img/chart.png" alt="Chart of boil times for the six kettles">) +
        %(<figcaption>Boil times in seconds, lower is better</figcaption></figure><h2>You may also like</h2>) +
        %(<ul>#{cards(%w[Toaster Grinder Scale])}</ul></section>) + specs + %(<div class="care">#{paragraphs(4..7)}</div>)
      ).markdown

      markdown.should include("![Chart of boil times for the six kettles](https://shop.example.com/img/chart.png)")
      markdown.should include("Boil times in seconds, lower is better")
      markdown.should_not include("You may also like")
      markdown.should_not include("Steel Toaster")
      markdown.should include("## Specifications")
    end

    it "keeps what conditional cleaning would take once the cards and it are most of the article" do
      prose = Array.new(8) { |index| "<p>Paragraph #{index} of the short article says a few things about the kettle, its base and the way it pours, with commas, too.</p>" }.join
      features = Array.new(6) do |index|
        %(<div class="feature"><img src="/a#{index}.png" alt=""><img src="/b#{index}.png" alt=""><img src="/c#{index}.png" alt=""><h3>Feature #{index}</h3>) +
          %(<div>Feature number #{index} is explained here in one plain sentence without any punctuation inside it at all so it is long</div>) +
          %(<a href="/features/#{index}">Learn more</a></div>)
      end.join
      offers = Array.new(8) do |index|
        %(<li class="card"><a href="/shop/#{index}"><h3>The steel kettle number #{index} in blue with a brushed finish and a wide spout</h3></a>) +
          "<span>$40 with free delivery this week</span></li>"
      end.join
      markdown = product("#{prose}#{features}<section><h2>You may also like</h2><ul>#{offers}</ul></section>").markdown

      markdown.should_not include("You may also like")
      markdown.should_not include("The steel kettle number 3")
      markdown.should include("Paragraph 7 of the short article")
      markdown.scan("### Feature").size.should == 6
    end

    it "leaves the cards on a page where an unclosed link made the parser copy it" do
      markdown = product(
        %(<div class="details">#{paragraphs(0..3)}<a href="/guide">Guide<p>The guide says more about descaling the kettle.</a></p></div>) +
        %(<section class="more"><div class="head"><h2>You may also like</h2></div><ul>#{cards(%w[Toaster Grinder Scale])}</ul></section>) +
        specs + %(<div class="care">#{paragraphs(4..7)}</div>)
      ).markdown

      markdown.should include("## You may also like")
      markdown.should include("Steel Grinder with a brushed finish")
      markdown.should include("## Specifications")
    end

    it "keeps the cards when they are most of the page" do
      markdown = product(
        %(<p>Our range of kettles.</p><section><h2>You may also like</h2><ul>#{cards(%w[Toaster Grinder Scale Blender Juicer Mixer])}</ul></section>)
      ).markdown

      markdown.should include("You may also like")
      markdown.should include("Steel Blender")
    end

    it "takes only the cards when the heading opens the wrapper of the whole page" do
      html = "<html><head><title>Blue kettle</title><meta property=\"og:type\" content=\"product\"></head><body><main>" \
             "<div class=\"page\"><div class=\"head\"><h2>Recently viewed</h2></div><ul>#{cards(%w[Toaster Grinder Scale])}</ul>" \
             "<h1>Blue kettle</h1>#{specs}#{paragraphs(0..7)}</div></main></body></html>"
      markdown = Nokodown.to_markdown(html, url: "https://shop.example.com/products/blue-kettle")

      markdown.should_not include("Recently viewed")
      markdown.should_not include("Steel Toaster")
      markdown.should start_with("# Blue kettle")
      markdown.should include("- Capacity: 1.7 l")
      markdown.should include("the warranty runs for five years")
    end

    it "keeps rows of the same class that hold a link when the cards hold none" do
      rows = %w[toaster grinder].map do |name|
        %(<div class="row" data-href="/products/#{name}"><img src="/img/#{name}.jpg" alt=""> Steel #{name} with a brushed finish</div>)
      end.join
      markdown = product(
        %(<div class="details">#{paragraphs(0..3)}</div><h3>Similar items</h3>#{rows}) +
        %(<div class="row"><b>Shipping</b> Free over $50, in two days, <a href="/shipping">details</a></div>) +
        %(<div class="row"><b>Returns</b> Thirty days, no questions, <a href="/returns">policy</a></div>) + paragraphs(4..7)
      ).markdown

      markdown.should_not include("Similar items")
      markdown.should_not include("Steel grinder")
      markdown.should include("Free over $50, in two days")
      markdown.should include("[policy](https://shop.example.com/returns)")
    end

    it "keeps a link in a sentence that follows the cards without an element of its own" do
      markdown = product(
        %(<div class="details">#{paragraphs(0..3)}<h3>You may also like</h3>) +
        %(<a href="/products/glass">Glass kettle, 1.5 litres</a> <a href="/products/steel">Steel kettle, 1.7 litres</a> ) +
        %(Prices include delivery, and returns are free for thirty days under <a href="/returns">our returns policy</a>.) +
        %(#{paragraphs(4..7)}</div>) + specs
      ).markdown

      markdown.should_not include("You may also like")
      markdown.should_not include("Glass kettle, 1.5 litres")
      markdown.should include("returns are free for thirty days under [our returns policy](https://shop.example.com/returns).")
    end

    it "ends the run of cards at a row of the same class that opens with a heading" do
      rows = %w[toaster grinder].map { |name| %(<div class="row"><a href="/products/#{name}">Steel #{name} with a brushed finish</a></div>) }.join
      markdown = product(
        %(<div class="details">#{paragraphs(0..3)}</div><h3>Similar items</h3>#{rows}) +
        %(<div class="row"><h3>Downloads</h3><a href="/manuals/blue-kettle.pdf">Manual for the blue kettle</a> ) +
        %(<a href="/manuals/warranty.pdf">Warranty terms</a></div>) + paragraphs(4..7)
      ).markdown

      markdown.should_not include("Similar items")
      markdown.should_not include("Steel grinder")
      markdown.should include("### Downloads")
      markdown.should include("[Manual for the blue kettle](https://shop.example.com/manuals/blue-kettle.pdf)")
    end

    it "ends the run of cards at a row whose heading names a block of its own, though it is a link" do
      rows = %w[toaster grinder].map do |name|
        %(<div class="row"><a href="/products/#{name}">Steel #{name}</a> with four slots and a brushed finish, $49 in the sale</div>)
      end.join
      bundle = "The kettle, the matching toaster and a box of twenty descaling sachets come as a set for ten pounds less " \
               "than the three cost when bought apart."
      markdown = product(
        %(<div class="details">#{paragraphs(0..3)}</div><h3>Similar items</h3>#{rows}) +
        %(<div class="row"><h3><a href="/bundles/blue-kettle">Frequently bought together</a></h3><p>#{bundle}</p></div>) + paragraphs(4..7)
      ).markdown

      markdown.should_not include("Similar items")
      markdown.should_not include("Steel grinder")
      markdown.should include("### [Frequently bought together](https://shop.example.com/bundles/blue-kettle)")
      markdown.should include("come as a set for ten pounds less")
    end

    it "drops cards whose titles are linked headings of the heading's own level" do
      markdown = product(
        %(<div class="details">#{paragraphs(0..3)}</div><h3>You may also like</h3><ul>#{cards(%w[Toaster Grinder Scale])}</ul>) + specs + paragraphs(4..7)
      ).markdown

      markdown.should_not include("You may also like")
      markdown.should_not include("Steel Grinder")
      markdown.should include("## Specifications")
    end

    it "takes the links and keeps two paragraphs in a row in the heading's element, however small a part of the page it is" do
      delivery = "Delivery is free on orders over fifty pounds and takes two working days, and for <a href=\"/delivery\">a small fee</a> " \
                 "we can deliver on a Saturday morning or to a collection point near you."
      returns = "Every kettle can be returned within <a href=\"/returns\">thirty days</a> of delivery for a full refund, provided " \
                "it comes back in its box with the base, the filter and the printed manual."
      links = %w[toaster grinder].map { |name| %(<a href="/products/#{name}">Steel #{name}</a>) }.join(" ")
      markdown = product(
        %(<div class="details">#{paragraphs(0..7)}<div class="more"><h2>You may also like</h2>#{links}) +
        %(<p class="t">#{delivery}</p><p class="t">#{returns}</p></div></div>) + specs
      ).markdown

      markdown.should_not include("You may also like")
      markdown.should_not include("Steel grinder")
      markdown.should include("Delivery is free on orders over fifty pounds")
      markdown.should include("provided it comes back in its box")
    end

    it "takes only the cards from a wrapper that also holds the page's own heading" do
      html = "<html><head><title>Blue kettle</title><meta property=\"og:type\" content=\"product\"></head><body><main>" \
             "<div class=\"top\"><h2>Similar items</h2><div class=\"row\"><ul>#{cards(%w[Toaster Grinder Scale])}</ul></div>" \
             "<div class=\"row\"><h1>Blue kettle</h1><p>Ended</p><p>Sat, Nov 02, 04:33 AM</p><p>Condition: used</p></div></div>" \
             "<div class=\"details\">#{paragraphs(0..7)}</div></main></body></html>"
      markdown = Nokodown.to_markdown(html, url: "https://shop.example.com/products/blue-kettle")

      markdown.should_not include("Similar items")
      markdown.should_not include("Steel Toaster")
      markdown.should start_with("# Blue kettle")
      markdown.should include("Sat, Nov 02, 04:33 AM")
      markdown.should include("Condition: used")
    end

    it "keeps the cards when they are more than half of a page with paragraphs of its own" do
      names = %w[Toaster Grinder Scale Blender Juicer Mixer Oven Hob Fridge Freezer Fryer Steamer]
      markdown = product(
        %(<div class="details">#{paragraphs(0..2)}</div>) +
        %(<section class="more"><div class="head"><h2>You may also like</h2></div><ul>#{cards(names)}</ul></section>)
      ).markdown

      markdown.should include("## You may also like")
      markdown.should include("Steel Steamer with a brushed finish")
    end

    it "keeps cards that follow the heading as siblings when they are more than half of the page" do
      names = %w[Toaster Grinder Scale Blender Juicer Mixer Oven Hob Fridge Freezer Fryer Steamer]
      markdown = product(
        %(<div class="details">#{paragraphs(0..2)}</div><h2>Customers also bought</h2>) +
        names.map { |name| %(<div class="card"><a href="/products/#{name.downcase}">Steel #{name} with a brushed finish</a><span>$49.00</span></div>) }.join
      ).markdown

      markdown.should include("## Customers also bought")
      markdown.should include("Steel Steamer with a brushed finish")
    end

    it "keeps a run of more than 400 cards that follow the heading as siblings" do
      lots = Array.new(401) { |index| %(<div class="card"><a href="/lots/#{index}">Lot #{index}</a></div>) }.join
      markdown = product(
        %(<div class="details">#{paragraphs(0..7) * 3}<h2>More items from this seller</h2>#{lots}#{paragraphs(0..7) * 3}</div>)
      ).markdown

      markdown.should include("## More items from this seller")
      markdown.should include("[Lot 400](https://shop.example.com/lots/400)")
    end

    it "drops the page's own cards below a block of code that shows such a heading and cards" do
      markdown = product(
        %(<p>#{sentences[0]}</p><pre class="sample"><h3>You may also like</h3><ul>#{cards(%w[Toaster Grinder Scale Blender])}</ul></pre>) +
        %(<section class="more"><h2>Customers also bought</h2><ul>#{cards(%w[Juicer Mixer Oven])}</ul></section>)
      ).markdown

      markdown.should include("You may also like")
      markdown.should include("Steel Grinder with a brushed finish")
      markdown.should_not include("Customers also bought")
      markdown.should_not include("Steel Mixer")
    end

    it "keeps what conditional cleaning would take when the cards alone were nearly half of the article" do
      prose = Array.new(8) { |index| "<p>Paragraph #{index} of the short article says a few things about the kettle, its base and the way it pours, with commas, too.</p>" }.join
      features = Array.new(3) do |index|
        %(<div class="feature"><img src="/a#{index}.png" alt=""><img src="/b#{index}.png" alt=""><img src="/c#{index}.png" alt=""><h3>Feature #{index}</h3>) +
          %(<div>Feature number #{index} is explained here in one plain sentence without any punctuation inside it at all so it is long</div>) +
          %(<a href="/features/#{index}">Learn more</a></div>)
      end.join
      offers = Array.new(10) do |index|
        %(<li class="card"><a href="/shop/#{index}"><h3>The steel kettle number #{index} in blue with a brushed finish and a wide spout</h3></a>) +
          "<span>$40 with free delivery this week</span></li>"
      end.join
      markdown = product("#{prose}#{features}<section><h2>You may also like</h2><ul>#{offers}</ul></section>").markdown

      markdown.should_not include("You may also like")
      markdown.should_not include("The steel kettle number 3")
      markdown.should include("Paragraph 7 of the short article")
      markdown.scan("### Feature").size.should == 3
    end
  end

  describe "more to read beside an article" do
    it "drops linked teasers under a heading that points to other stories" do
      markdown = article(
        paragraphs(0..5) +
        %(<section class="more"><h2>Related articles</h2><ul>#{cards(%w[Toasters Grinders Scales], path: '/blog', excerpt: 'Our long term notes on')}</ul></section>) +
        paragraphs(6..7)
      ).markdown

      markdown.should_not include("Related articles")
      markdown.should_not include("Steel Toasters")
      markdown.should_not include("Our long term notes on")
      markdown.should include("the warranty runs for five years")
    end

    it "drops a list of links after a heading inside the body" do
      links = %w[toasters grinders scales].map { |name| %(<li><a href="/blog/#{name}">The best #{name} this year</a></li>) }.join
      ["More from Example", "Related coverage from How to Buy Everything: Kitchen:"].each do |heading|
        markdown = article(paragraphs(0..7) + "<h3>#{heading}</h3><ul>#{links}</ul>").markdown

        markdown.should_not include(heading)
        markdown.should_not include("The best grinders this year")
        markdown.should include("After two months of daily use")
      end
    end

    it "keeps a list of links under a heading that only shares a word with such headings" do
      links = %w[thread needles fabric].map { |name| %(<li><a href="/guides/#{name}">Everything you need to know about #{name}</a></li>) }.join
      ["More on the basics", "Further reading", "Resources"].each do |heading|
        markdown = article(paragraphs(0..5) + "<h3>#{heading}</h3><ol>#{links}</ol>" + paragraphs(6..7)).markdown

        markdown.should include("### #{heading}")
        markdown.should include("[Everything you need to know about needles](https://example.com/guides/needles)")
      end
    end

    it "keeps prose under a heading that says related" do
      markdown = article(paragraphs(0..3) + "<h2>Related work</h2>#{paragraphs(4..7)}").markdown

      markdown.should include("## Related work")
      markdown.should include("We measured the noise at one metre")
    end

    it "keeps a list without links under a heading such as Trending" do
      items = %w[Copper Glass Steel].map { |name| "<h3>#{name} kettles</h3><p>Now in more kitchens than last year.</p>" }.join
      markdown = article(paragraphs(0..3) + "<section><h2>Trending now</h2>#{items}</section>" + paragraphs(4..7)).markdown

      markdown.should include("## Trending now")
      markdown.should include("### Glass kettles")
    end

    it "drops two such sections that end the article" do
      excerpt = "We kept a diary for a whole year, and these are our long term notes on"
      first = cards(%w[Toasters Grinders Scales], path: "/blog", excerpt: excerpt)
      second = cards(%w[Ovens Hobs Mixers Juicers], path: "/news", excerpt: excerpt)
      markdown = article(
        paragraphs(0..7) + %(<section class="more"><h2>Keep reading</h2><ul>#{first}</ul></section>) +
        %(<section class="more"><h2>More from Example</h2><ul>#{second}</ul></section>)
      ).markdown

      markdown.should_not include("Keep reading")
      markdown.should_not include("Steel Grinders")
      markdown.should_not include("More from Example")
      markdown.should_not include("Steel Hobs")
      markdown.should include("the warranty runs for five years")
    end

    it "keeps teasers that hold more excerpts than links" do
      note = ->(name, part) { "<p>Our #{part} notes on the #{name} cover a year of daily use in a busy kitchen, with every fault we found and each repair we made along the way.</p>" }
      teasers = %w[toasters grinders scales].map do |name|
        %(<li class="card"><h3>The best #{name} this year</h3>#{note.call(name, 'first')}<a href="/blog/#{name}">Read the review</a>#{note.call(name, 'later')}</li>)
      end.join
      markdown = article(paragraphs(0..7) * 2 + %(<section class="more"><h2>Related articles</h2><ul>#{teasers}</ul></section>)).markdown

      markdown.should include("The best grinders this year")
      markdown.should include("Our later notes on the scales cover a year of daily use")
    end

    it "keeps two such sections that are more than half of the article together" do
      names = %w[Toasters Grinders Scales Blenders Juicers Mixers Ovens Hobs Fridges Kettles]
      first = cards(names, path: "/blog", excerpt: "Our long term notes on")
      second = cards(names, path: "/news", excerpt: "What we learned about")
      markdown = article(
        paragraphs(0..7) + %(<section class="more"><h2>Keep reading</h2><ul>#{first}</ul></section>) +
        %(<section class="more"><h2>More from Example</h2><ul>#{second}</ul></section>)
      ).markdown

      markdown.should include("## Keep reading")
      markdown.should include("## More from Example")
      markdown.should include("What we learned about Hobs.")
    end

    it "keeps such a section when under 500 characters of the article would be left" do
      markdown = article(
        paragraphs(0..3) + %(<section class="more"><h2>Keep reading</h2><ul>#{cards(%w[Toasters Grinders Scales], path: '/blog', excerpt: 'Our long term notes on')}</ul></section>)
      ).markdown

      markdown.should include("## Keep reading")
      markdown.should include("Steel Grinders with a brushed finish")
    end

    it "keeps a list without links under such a heading at the end" do
      items = %w[Copper Glass Steel].map { |name| "<li><h4>#{name} kettles</h4><p>Now in more kitchens than last year.</p></li>" }.join
      markdown = article(paragraphs(0..7) + %(<section class="more"><h2>Trending now</h2><ul>#{items}</ul></section>)).markdown

      markdown.should include("## Trending now")
      markdown.should include("Glass kettles")
    end

    it "does not assume the article ended when the sibling scan reaches its limit" do
      section = '<section><h2>Keep reading</h2><div class="row"><ul><li><a href="/first">Steel camping kettle with a lid for a stove</a></li>' \
                '<li><a href="/next">A large kettle with a copper base for gas ranges</a></li></ul></div></section>'
      markdown = article(paragraphs(0..7) + section + "<!-- -->" * 201 + sentences.join(" ")).markdown

      markdown.should include("## Keep reading")
      markdown.should include("Steel camping kettle")
    end

    it "keeps such a section when the article goes on after it in text without an element of its own" do
      section = %(<section class="more"><h2>Keep reading</h2><ul>#{cards(%w[Toasters Grinders Scales], path: '/blog', excerpt: 'Our long term notes on')}</ul></section>)
      markdown = article(paragraphs(0..3) + section + "#{sentences[4]}<br>#{sentences[5]}<br>#{sentences[6]}<br>#{sentences[7]}<br>The lid is the part we would change.").markdown

      markdown.should include("## Keep reading")
      markdown.should include("Steel Grinders with a brushed finish")
      markdown.should include("The lid is the part we would change.")
    end

    it "keeps such a section when the article goes on after it" do
      markdown = article(
        paragraphs(0..1) +
        %(<section class="more"><h2>Keep reading</h2><ul>#{cards(%w[Toasters Grinders Scales], path: '/blog', excerpt: 'Our long term notes on')}</ul></section>) +
        paragraphs(2..7)
      ).markdown

      markdown.should include("## Keep reading")
      markdown.should include("Steel Grinders with a brushed finish")
      markdown.should include("the warranty runs for five years")
    end

    it "keeps a section of the article's own under such a heading" do
      votes = %w[Steel Glass Copper].map { |name| %(<li><a href="/kettles/#{name.downcase}">#{name} kettle</a> came first for a third of the readers we asked</li>) }.join
      stories = %w[moon-landing woodstock concorde].map { |name| %(<li><a href="/1969/#{name}">The #{name} story as we told it</a></li>) }.join
      { "Most popular" => "<ol>#{votes}</ol>", "Top stories in 1969" => "<ul>#{stories}</ul>" }.each do |heading, list|
        markdown = article(paragraphs(0..5) + "<h2>#{heading}</h2>#{list}" + paragraphs(6..7)).markdown

        markdown.should include("## #{heading}")
        markdown.should include(heading == "Most popular" ? "came first for a third of the readers" : "The woodstock story as we told it")
      end
    end

    it "keeps them on a page that does not say it is an article" do
      html = "<html><head><title>Kettles compared</title></head><body><article><h1>Kettles compared</h1>#{paragraphs(0..7)}"              "<section class=\"more\"><h2>Popular posts</h2><ul>#{cards(%w[Toasters Grinders Scales], path: '/blog', excerpt: 'Our long term notes on')}</ul></section>"              "</article></body></html>"
      markdown = Nokodown.to_markdown(html, url: "https://example.com/blog/kettles-compared")

      markdown.should include("## Popular posts")
      markdown.should include("Steel Grinders with a brushed finish")
    end

    it "keeps such sections when they are most of the content" do
      teasers = %w[Toasters Grinders Scales Blenders Juicers Mixers Ovens Hobs].map do |name|
        %(<li class="card"><a href="/blog/#{name.downcase}"><h3>The best #{name.downcase} this year</h3></a><p>#{sentences[0]}</p></li>)
      end.join
      markdown = article("<p>#{sentences[1]} #{sentences[2]}</p><section><h2>Popular posts</h2><ul>#{teasers}</ul></section>").markdown

      markdown.should include("The best blenders this year")
    end

    it "keeps them on a page that is not narrowed to an article" do
      html = "<html><head><title>Example</title></head><body><main><h1>Example</h1>" \
             "<section><h2>Trending</h2><ul>#{cards(%w[Toasters Grinders Scales], path: '/blog')}</ul></section>" \
             "<section><h2>Guides</h2><ul>#{cards(%w[Kettles Ovens Hobs], path: '/guides')}</ul></section>" \
             "<section><h2>About</h2><p>#{sentences[3]}</p></section></main></body></html>"
      result = Nokodown.extract(html, url: "https://example.com/")

      result.mode.should == :page
      result.markdown.should include("## Trending")
      result.markdown.should include("Steel Toasters")
    end

    it "keeps such a section in a wrapper of its own when the article goes on after the wrapper" do
      teasers = cards(%w[Toasters Grinders Scales], path: "/blog", excerpt: "Our long term notes on")
      markdown = article(
        paragraphs(0..3) + %(<div class="box"><section class="more"><h2>Keep reading</h2><ul>#{teasers}</ul></section></div>) + paragraphs(4..7)
      ).markdown

      markdown.should include("## Keep reading")
      markdown.should include("Steel Grinders with a brushed finish")
      markdown.should include("the warranty runs for five years")
    end
  end

  describe "large pages" do
    def cpu_time
      Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID)
    end

    it "finds the cards of thousands of headings in time linear in their number" do
      sections = Array.new(4000) do |index|
        %(<section><h2>Similar items</h2><ul><li class="card"><a href="/products/a#{index}">Steel toaster number #{index} with a brushed finish</a></li>) +
          %(<li class="card"><a href="/products/b#{index}">Steel grinder number #{index} with a brushed finish</a></li></ul></section>) +
          "<p>Paragraph #{index} between the sections says enough about the kettle to count as text of the page itself.</p>"
      end
      started = cpu_time
      markdown = product(paragraphs(0..7) + sections.join).markdown

      (cpu_time - started).should < 5
      markdown.should_not include("Similar items")
      markdown.should include("Paragraph 3999 between the sections")
    end

    it "reads thousands of sections whose headings are links in time linear in their number" do
      sections = Array.new(4000) do |index|
        %(<section class="m"><h3><a href="/more/#{index}">You may also like</a></h3><ul><li><a href="/a/#{index}">Item #{index} one</a></li>) +
          %(<li><a href="/b/#{index}">Item #{index} two</a></li></ul></section>)
      end
      started = cpu_time
      product(paragraphs(0..7) * 30 + sections.join)

      (cpu_time - started).should < 5
    end

    it "leaves a block of thousands of cards that is most of the page without reading it twice" do
      started = cpu_time
      markdown = product(paragraphs(0..7) + %(<section><h2>You may also like</h2><ul>#{cards(Array.new(8000) { |index| "Item#{index}" })}</ul></section>)).markdown

      (cpu_time - started).should < 5
      markdown.should include("Steel Item7999 with a brushed finish")
    end

    it "looks for the end of the article after thousands of sections of more to read in time linear in their number" do
      sections = Array.new(6000) do |index|
        %(<h3>Keep reading</h3><p><a href="/a/#{index}">The best toasters this year, part #{index}</a></p>) +
          %(<p><a href="/b/#{index}">The best grinders this year, part #{index}</a></p>)
      end
      started = cpu_time
      article(paragraphs(0..7) * 30 + sections.join)

      (cpu_time - started).should < 5
    end
  end

  describe "max_length:" do
    it "still gives the start of the whole conversion" do
      body = %(<div class="details">#{paragraphs(0..3)}</div>) +
             %(<section><h2>You may also like</h2><ul>#{cards(%w[Toaster Grinder Scale])}</ul></section>) + specs + paragraphs(4..7)
      whole = product(body).markdown

      [120, 400, 700, 1100].each { |length| product(body, max_length: length).markdown.should == whole[0, length] }
    end
  end
end
