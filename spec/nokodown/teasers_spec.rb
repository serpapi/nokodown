# frozen_string_literal: true

RSpec.describe Nokodown::Teasers do
  def markdown(html, url, type: nil)
    head = type ? "<head><meta property='og:type' content='#{type}'></head>" : ""
    Nokodown.to_markdown("<html>#{head}<body>#{html}</body></html>", url: url)
  end

  # Keys of the blocks found, before any content is located.
  def blocks(html, url)
    body = Nokolexbor::HTML("<html><body>#{html}</body></html>").at_css("body")
    Nokodown::Dom.assign_keys(body)
    described_class.new(body, url, Nokodown::UrlResolver.new(url)).call
  end

  # The page's text once the blocks found are dropped from it, after an article.
  def stripped(html)
    page = "<html><body>#{headline("Harbor wall survey")}#{story(1)}#{html}</body></html>"
    body = Nokolexbor::HTML(page).at_css("body")
    Nokodown::Dom.assign_keys(body)
    found = described_class.new(body, article_url, Nokodown::UrlResolver.new(article_url)).call
    described_class.strip([body], found).first.text
  end

  # Not wall time, which a loaded machine stretches.
  def cpu_time
    Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID)
  end

  # The page's heading, in a header apart from the text and blocks after it.
  def headline(text)
    "<header><h1>#{text}</h1></header>"
  end

  def story(count)
    sentence = "The harbor bridge reopened on Tuesday after crews replaced the cracked bearings. "
    paragraphs = Array.new(count) { |index| "<p>#{sentence * 10}Part #{index + 1}.</p>" }.join
    "<div class='text'><h2>The repairs</h2>#{paragraphs}</div>"
  end

  # A product page whose details and description share the text, so it is
  # kept as a page rather than narrowed to an article.
  def product(extra)
    rows = { "Weight" => "280 g", "Drop" => "6 mm", "Upper" => "Recycled mesh that drains fast" }
    table = rows.map { |name, value| "<tr><td>#{name}</td><td>#{value}</td></tr>" }.join
    "<div class='product'><div class='info'><h1>Cirrus trail shoe</h1><table>#{table}</table></div>" \
      "<div class='description'><p>A light trail shoe with a rock plate and a wide toe box, made for long days on " \
      "rough ground. It keeps its grip on wet rock and roots, and the foam stays soft on long descents.</p>" \
      "#{story(1)}</div></div>#{extra}"
  end

  def cards(titles, path, excerpt = "")
    titles.map do |title|
      slug = title.downcase.delete("^a-z ").tr(" ", "-")
      "<div class='card'><img src='/img/#{slug}.jpg' alt=''><h3><a href='#{path}#{slug}'>#{title}</a></h3>" \
        "<span>12.04.2026</span>#{excerpt}</div>"
    end.join
  end

  # A listing under its column's title, after a sidebar, with its pager.
  def listing(pages)
    products = Array.new(6) do |index|
      "<li><span><a href='/products/show2846#{660 + index}.html'><img src='/img/#{index}.png' alt=''></a></span>" \
        "<a href='/products/show2846#{660 + index}.html'>Methyl ester number #{index}</a></li>"
    end.join
    links = pages.map { |text, href| "<a href='#{href}'>#{text}</a>" }.join
    "<div class='side'><span>Contact us</span><ul><li>Contact: Li Fang</li><li>Phone: 139 8604 1085</li>" \
      "<li>Address: group one, Ximiao village, Huangtan</li></ul></div><div class='main'><div class='head'>" \
      "<span>Product showroom</span></div><ul class='list'>#{products}</ul><div class='pages'>#{links}</div></div>"
  end

  let(:stories) do
    ["School board approves the budget for next year", "Fishing season opens two weeks early this spring",
     "Library extends its opening hours on weekends"]
  end

  let(:article) do
    "#{headline("Bridge reopens")}#{story(3)}" \
      "<section><h2>Related stories</h2><div class='grid'>#{cards(stories, '/blog/')}</div></section>"
  end
  let(:article_url) { "https://news.example.com/blog/bridge-reopens" }

  it "finds a block of teasers beside the content of an article under a title that says so" do
    blocks(article, article_url).should_not be_empty
  end

  it "drops the heading left over the blocks it removes" do
    columns = %w[Ferries Port].map { |name| "<div class='col'><h4>#{name}</h4>#{cards(stories, '/blog/')}</div>" }
    html = "<div class='story'>#{story(1)}<section><h2>Previous matches</h2>#{columns.join}</section></div>"
    root = Nokolexbor::HTML("<html><body>#{html}</body></html>").at_css(".story")
    Nokodown::Dom.assign_keys(root)

    described_class.strip([root], root.css(".col").to_h { |column| [Nokodown::Dom.key(column), nil] })
    root.content.should include("cracked bearings")
    root.content.should_not include("Previous matches")
  end

  it "keeps a title whose block is not in the content" do
    html = "<div class='story'>#{story(1)}<h2>Know your size</h2>#{story(1)}<h2>Previous matches</h2>" \
      "<div class='col'>#{cards(stories, '/blog/')}</div></div><div class='grid'>#{cards(stories, '/blog/')}</div>"
    body = Nokolexbor::HTML("<html><body>#{html}</body></html>").at_css("body")
    Nokodown::Dom.assign_keys(body)
    root = body.at_css(".story")
    headings = root.css("h2").reject { |heading| heading.text == "The repairs" }
    size, matches = headings.map { |heading| Nokodown::Dom.key(heading) }
    blocks = { Nokodown::Dom.key(body.at_css(".grid")) => size, Nokodown::Dom.key(root.at_css(".col")) => matches }

    described_class.strip([root], blocks)
    root.content.should include("Know your size")
    root.content.should_not include("Previous matches")
  end

  it "never drops the page's main element" do
    grid = "<div class='grid'>#{cards(stories, '/blog/')}</div>"
    html = "<div class='story'>#{story(3)}</div><main><h2>Leia também</h2>#{grid}</main>"
    body = Nokolexbor::HTML("<html><body>#{html}</body></html>").at_css("body")
    Nokodown::Dom.assign_keys(body)
    url = article_url

    keys = described_class.new(body, url, Nokodown::UrlResolver.new(url)).call
    keys.should_not include(Nokodown::Dom.key(body.at_css("main")))
  end

  it "keeps the rows of a data table" do
    rows = stories.map do |title|
      slug = title.downcase.delete("^a-z ").tr(" ", "-")
      "<tr><td><a href='/blog/#{slug}'>#{title}</a></td><td>12.04.2026</td><td>51 KB</td></tr>"
    end
    header = "<thead><tr><td>Name</td><td>Uploaded</td><td>Size</td></tr></thead>"
    html = "#{headline("Bridge reopens")}#{story(3)}<h2>Earlier versions</h2>" \
           "<table>#{header}<tbody>#{rows.join}</tbody></table>"

    blocks(html, article_url).should be_empty
  end

  it "does not take the label of a sort control for the title of a list" do
    sort = "<div class='sort'><span>Sort by:</span>" \
           "<form><select name='sort'><option>Price</option></select></form></div>"
    grid = "<div class='grid'>#{cards(stories, '/blog/')}</div>"
    html = "#{headline("Bridge reopens")}#{story(3)}<div>#{sort}#{grid}</div>"

    blocks(html, article_url).should be_empty
  end

  it "does not take a count over a list of cards for its title" do
    grid = "<div class='grid'>#{cards(stories, '/blog/')}</div>"
    html = "#{headline("Bridge reopens")}#{story(3)}<p>Showing 1-3 of 40</p>#{grid}"

    blocks(html, article_url).should be_empty
  end

  it "keeps a forum's list of threads, which the same script shows under other query keys" do
    threads = stories.each_with_index.map do |title, index|
      "<div class='row'><img src='/icons/topic.gif' alt=''><a href='index.php?topic=#{70 + index}.0'>#{title}</a>" \
        "<span>by wren, 12.04.2026</span></div>"
    end.join
    html = "<div class='board'>#{story(1)}#{threads}</div>"

    blocks(html, "https://forum.example.com/index.php?board=2.0").should be_empty
  end

  it "keeps the sub-forums listed over a forum's threads" do
    forums = %w[8-classical 10-relativity 9-quantum].map do |slug|
      "<li class='row'><h3><a href='/forum/#{slug}/'>#{slug.sub(/\A\d+-/, '').capitalize}</a></h3>" \
        "<p>Questions on #{slug.sub(/\A\d+-/, '')} physics and its problems.</p><span>3.6k posts</span></li>"
    end.join
    threads = stories.each_with_index.map do |title, index|
      "<li class='row'><h4><a href='/topic/1406#{index}-thread/'>#{title}</a></h4>" \
        "<p>A magnet moving next to a conductor makes eddy currents in it. What if it is an electrolyte?</p>" \
        "<p>Started by wren, <time datetime='2026-08-2#{index}'>August 2#{index}</time>, 2 replies</p></li>"
    end.join
    html = "<main><header><h1>Physics</h1>" \
           "<p>The world of forces, particles and high-powered experiments.</p></header>" \
           "<div class='box'><h2>Subforums</h2><ol class='rows'>#{forums}</ol></div>" \
           "<div class='box'><h2>Topics in this forum</h2><ol class='rows'>#{threads}</ol></div></main>"

    markdown(html, "https://forum.example.com/forum/6-physics/").should include("Relativity")
  end

  it "keeps teasers for pages below this one" do
    grid = "<section><h2>Our services</h2><div class='grid'>#{cards(stories, '/services/security/')}</div></section>"

    blocks("#{headline("Security")}#{story(4)}#{grid}", "https://example.com/services/security").should be_empty
  end

  it "finds teasers for pages like this one below the details of a product" do
    products = Array.new(8) do |index|
      "<li class='item'><a href='/shoes/trail-#{index}'><img src='/img/#{index}.jpg' alt=''>" \
        "<h3>Trail shoe model #{index}</h3><span>$129.00 in stock</span></a></li>"
    end.join
    html = product("<div class='also'><h2>Similar products</h2><ul class='items'>#{products}</ul></div>")

    blocks(html, "https://shop.example.com/shoes/cirrus").should_not be_empty
  end

  it "looks for teasers on forum threads only" do
    Nokodown::Teasers.should_not_receive(:new)
    html = "#{headline("Harbor wall survey")}#{story(1)}<div class='sect1'><h2>More like this</h2>" \
           "<div class='body'>#{cards(stories, '/blog/')}</div></div>"

    markdown(html, article_url, type: "article").should include("harbor bridge")
  end

  it "takes dated permalinks and coded product pages for pages like this one" do
    rows = lambda do |href|
      stories.each_with_index.map do |title, index|
        "<div class='row'><img src='/img/#{index}.jpg' alt=''><b>12.08.2026</b> " \
          "<h4><a href='#{href.call(index)}'>#{title}</a></h4> <span>A short summary.</span></div>"
      end.join
    end
    dated = rows.call(->(index) { "/2026/4/#{index + 2}/port/#{575_500 + index}.html" })
    coded = rows.call(->(index) { "/fq0#{index}4100.html" })

    news = "https://news.example.com/2026/4/30/port/575431.html"
    box = ->(items) { "#{story(2)}<div class='news'><h3>Related news</h3>#{items}</div>" }
    blocks(box.call(dated), news).should_not be_empty
    blocks(box.call(coded), "https://shop.example.com/fq146100.html").should_not be_empty
  end

  it "keeps a listing whose address looks like its items' when its list comes first" do
    products = Array.new(6) do |index|
      "<li class='item'><a href='/san-pham/tra-sam-#{index}'><img src='/img/#{index}.jpg' alt=''>" \
        "<h3>Trà sâm số #{index}</h3><span>1.400.000 đ, còn hàng</span></a></li>"
    end.join
    html = "<div class='cat'><h2>Trà sâm</h2><ul class='items'>#{products}</ul></div>" \
           "<p>Giao hàng toàn quốc trong ba ngày, đổi trả miễn phí trong bảy ngày.</p>"

    blocks(html, "https://shop.example.com/san-pham/tra-sam-27").should be_empty
  end

  it "keeps a listing whose column title and pager sit around its list, after a sidebar" do
    pages = [["&lt; Prev", 2], ["1", 1], ["2", 2], ["3", 3], ["4", 4], ["Next &gt;", 4]].map do |text, page|
      [text, "/products/list-catid-139257_--p#{page}.html"]
    end

    blocks(listing(pages), "https://chem.example.com/products/list-catid-139257_--p3.html").should be_empty
  end

  it "keeps a listing whose pager adds the page's number to its address" do
    pages = [["1", ""], ["2", "?page=2"], ["3", "?page=3"], ["4", "?page=4"], ["Next &gt;", "?page=2"]]
    pages = pages.map { |text, query| [text, "/products/list-catid-139257.html#{query}"] }

    blocks(listing(pages), "https://chem.example.com/products/list-catid-139257.html").should be_empty
  end

  it "does not take the view counts of coded pages for a pager" do
    videos = Array.new(6) do |index|
      "<div class='item'><a href='/9331#{index}.html'><img src='/img/#{index}.jpg' alt=''></a>" \
        "<a href='/9331#{index}.html'>#{450 + index}</a> <span>09-21</span>" \
        "<h3><a href='/9331#{index}.html'>Harbor video number #{index}</a></h3></div>"
    end.join
    html = "#{headline("Harbor video")}#{story(1)}<div class='box'><div class='title'>You may also like</div>" \
           "<div class='grid'>#{videos}</div></div>"

    blocks(html, "https://video.example.com/85967.html").should_not be_empty
  end

  it "does not take links that change two of this page's numbers for its pager" do
    volumes = [[1, 1], [3, 27], [4, 40], [5, 52]].map do |volume, chapter|
      href = "/read/harbor-vol-#{volume}-ch-#{chapter}.html"
      "<div class='volume'><a href='#{href}'><img src='/img/#{volume}.jpg' alt=''></a>" \
        "<a href='#{href}'>#{volume}</a></div>"
    end.join
    html = "#{headline("Harbor, chapter 14")}#{story(2)}<div class='box'><h3>You may also like</h3>#{volumes}</div>"

    blocks(html, "https://manga.example.com/read/harbor-vol-2-ch-14.html").should_not be_empty
  end

  it "keeps pages like this one listed under a paragraph of its text" do
    items = stories.each_with_index.map do |title, index|
      "<div class='row'><img src='/img/#{index}.jpg' alt=''><b>12.08.2026</b> " \
        "<a href='/?n=#{index + 21}&amp;p=1'>#{title}</a> <span>A short summary.</span></div>"
    end.join
    rows = {
      "Date" => "28 August", "Place" => "North pier", "Contact" => "Harbor office, north building, second floor",
      "Hours" => "Every day from six in the morning to ten at night", "Tickets" => "Sold at the pier and on board"
    }
    table = rows.map { |name, value| "<tr><td>#{name}</td><td>#{value}</td></tr>" }.join
    html = "<div class='info'><h1>Port reopens</h1><table>#{table}</table></div>" \
           "<div class='news'><p>The north pier reopened to ferries on Thursday after the repairs to its mooring " \
           "posts. Crews worked through the night to finish two days early, and the first ferry left on time at " \
           "six. The harbor office expects the south pier to follow next month, once its new fenders arrive.</p>" \
           "#{items}</div>"

    text = markdown(html, "https://news.example.com/?n=20&p=1")
    text.should include("north pier reopened")
    text.should include("School board")
  end

  it "keeps the titled sections of a hub, however long its intro" do
    sections = %w[Audio Cameras Laptops].map do |name|
      grid = cards(stories.map { |title| "#{name} #{title}" }, "/reviews/")
      "<section class='shelf'><h2>#{name}</h2><div class='grid'>#{grid}</div></section>"
    end.join

    url = "https://reviews.example.com/reviews/electronics"
    blocks("#{headline("Electronics")}#{story(4)}#{sections}", url).should be_empty
  end

  it "keeps titled teasers on a page with no text of its own" do
    html = "<h1>Volume 5, issue 2</h1><h2>Articles</h2><div class='grid'>#{cards(stories, '/issue/view/')}</div>"

    markdown(html, "https://journal.example.com/issue/view/238", type: "article").should include("School board")
  end

  it "keeps a list of posts that holds more words than the rest of the page" do
    posts = stories.map do |title|
      slug = title.downcase.tr(" ", "-")
      "<li class='wp-block-post'><h2 class='wp-block-post-title'><a href='/news/#{slug}/'>#{title}</a></h2>" \
        "<div class='wp-block-post-date'><time datetime='2026-03-01'>March 1, 2026</time></div>" \
        "<p class='wp-block-post-excerpt__excerpt'>" \
        "Read the full report on this local project from our city desk.</p></li>"
    end.join
    html = "<main><h1>News archive</h1><p>Read our reports on transportation, city services, neighborhood planning, " \
           "public meetings and community projects from the last several years in the archive below.</p>" \
           "<h2>Latest reports</h2><div class='wp-block-query'>" \
           "<ul class='wp-block-post-template'>#{posts}</ul></div></main>"

    markdown(html, "https://example.com/news/archive/").should include("Fishing season opens")
  end

  it "keeps a list of posts placed under a paragraph of the page" do
    posts = stories.each_with_index.map do |title, index|
      "<li><a class='wp-block-latest-posts__post-title' href='/news/item-#{index}/'>#{title}</a>" \
        "<time datetime='2026-05-04'>May 4, 2026</time></li>"
    end.join
    html = "<main><h1>Newsroom</h1><p>Here are the latest reports from our local team. New posts go up as we get " \
           "them. We cover all parts of the town and keep you up to date on work, school, the arts, and all of " \
           "the issues in the news.</p><h2>Latest reports</h2>" \
           "<ul class='wp-block-latest-posts__list'>#{posts}</ul></main>"

    markdown(html, "https://example.com/news/reports/").should include("Fishing season opens")
  end

  it "keeps posts an article embeds after its own paragraph" do
    embeds = stories.each_with_index.map do |title, index|
      "<div class='ltag__link'><div class='story'><h3><a href='/wren/part-#{index}'>#{title}</a></h3>" \
        "<time datetime='2026-05-04'>May 4</time></div></div>"
    end.join
    html = "<article><h1>Building a job runner</h1><div class='body'><p>This guide is split into three posts. " \
           "Use them in order to set up the project, from the queue to the schedule.</p><h2>The tutorials</h2>" \
           "#{embeds}</div></article>"

    markdown(html, "https://dev.example.com/wren/job-runner", type: "article").should include("Fishing season opens")
  end

  it "keeps a list of posts beside the page's heading, whatever wraps the paragraph before it" do
    posts = stories.each_with_index.map do |title, index|
      "<li><a href='/news/item-#{index}/'>#{title}</a><time datetime='2026-05-04'>May 4, 2026</time></li>"
    end.join
    html = "<main><h1>Newsroom</h1><div class='wp-block-group'><p>Here are the latest reports from our local team. " \
           "New posts go up as we get them. We cover all parts of the town and keep you up to date on work, " \
           "school, the arts, and all of the issues in the news.</p></div><h2>Latest reports</h2>" \
           "<ul>#{posts}</ul></main>"

    markdown(html, "https://example.com/news/reports/").should include("Fishing season opens")
  end

  it "keeps pictured posts after a box of the page's own text" do
    posts = stories.each_with_index.map do |title, index|
      "<li><div class='image'><a href='/news/item-#{index}/'><img src='/img/#{index}.jpg' alt=''></a></div>" \
        "<a href='/news/item-#{index}/'>#{title}</a><time datetime='2026-05-04'>May 4, 2026</time></li>"
    end.join
    html = "<main><header class='wp-block-group'><h1>Newsroom</h1></header><div class='wp-block-group'><p>Here are " \
           "the latest reports from our local team. New posts go up as we get them. We cover all parts of the town " \
           "and keep you up to date on work, school, the arts, and all of the issues in the news.</p></div>" \
           "<h2>Latest reports</h2><ul>#{posts}</ul></main>"

    markdown(html, "https://example.com/news/reports/").should include("Fishing season opens")
  end

  it "takes paragraphs for items without pictures" do
    posts = stories.each_with_index.map do |title, index|
      "<p><a href='/news/item-#{index}/'>#{title}</a> 2026-05-04</p>"
    end.join
    html = "#{headline("Newsroom")}#{story(1)}<div class='list'><h2>Latest reports</h2>#{posts}</div>"

    blocks(html, "https://example.com/news/reports/").should be_empty
  end

  it "keeps pictured cards under a title that goes on after its teaser words" do
    helmets = %w[trail city junior].map do |name|
      "<div class='imageblock'><a href='/products/#{name}-helmet.html'><img src='#{name}.jpg' alt='#{name}'></a>" \
        "<div class='title'>The #{name} helmet, lots 2210 to 2290 made in March</div></div>"
    end.join
    html = "#{headline("Helmet recall")}#{story(1)}<div class='sect1'><h2>Related products covered by this recall</h2>" \
           "<div class='sectionbody'>#{helmets}</div></div>"

    blocks(html, "https://harbor.example/products/helmet-recall.html").should be_empty
  end

  it "keeps items under headings of their own after a teaser title" do
    items = [["More like this", "winter"], ["Map of the sampling stations", "stations"], ["Station labels", "erratum"]]
    column = items.map do |heading, slug|
      "<h2>#{heading}</h2><p><img src='#{slug}.jpg' alt=''> The reach as surveyed. " \
        "<a href='#{slug}.html'>Open it</a>.</p>"
    end.join
    html = "#{headline("Mill Creek survey")}<div>#{story(1)}</div><div>#{column}</div>"

    blocks(html, "https://watershed.example/surveys/creek.html").should be_empty
  end

  it "keeps figures whose links are only their pictures under a teaser title" do
    routers = %w[v1 v2 mini].map do |name|
      "<div class='imageblock'><a href='router-#{name}.html'><img src='#{name}.jpg' alt='Router #{name}'></a>" \
        "<div class='title'>Router #{name}: use plate NP-1 and leave 22 mm below the power connector.</div></div>"
    end.join
    html = "#{headline("Mounting the router")}#{story(1)}<div class='sect1'><h2>Related products</h2>" \
           "<div class='sectionbody'>#{routers}</div></div>"

    blocks(html, "https://northport.example/guides/mounting.html").should be_empty
  end

  it "drops only the cards and their title from a wrapper they share with the page's own text" do
    beside = ["<p>June survey photo by <a href='/credits'>Maya Patel</a>.</p>",
              "<p><a href='/readings.csv'>Download the corrected readings</a></p>", "<p><a href='/si.pdf'>SI</a></p>"]
    beside.each do |line|
      section = "<h2>More like this</h2><div class='body'>#{cards(stories, '/blog/')}#{line}</div>"
      text = stripped("<div class='sect1'>#{section}</div>")

      text.should include(Nokolexbor::HTML(line).text)
      text.should_not include("Fishing season")
      text.should_not include("More like this")
    end
  end

  it "keeps the cards when one of them leads to a file of the page's own" do
    links = { "winter" => "/blog/winter-report", "spring" => "/blog/spring-report", "data" => "/blog/data.csv" }
    items = links.map do |name, href|
      "<p><img src='#{name}.jpg' alt=''> The #{name} survey. <a href='#{href}'>Read the #{name} survey</a>.</p>"
    end.join
    text = stripped("<div><h2>More like this</h2>#{items}</div>")

    text.should include("Read the data survey")
  end

  it "takes a picture with a link in its caption's sentence for a figure, not a card" do
    figures = %w[v1 v2 mini].map do |name|
      "<div><img src='#{name}.jpg' alt=''><div>Use plate NP-1 with the router #{name}, as the " \
        "<a href='/blog/plate-#{name}'>mounting drawing</a> shows.</div></div>"
    end.join
    text = stripped("<div><h2>Related products</h2>#{figures}</div>")

    text.should include("mounting drawing")
  end

  it "keeps a heading of the page's own over teasers that end its section" do
    text = stripped("<section><h2><a href='/data.csv'>Raw measurements (CSV)</a></h2>" \
                    "<section><h3>More like this</h3>#{cards(stories, '/blog/')}</section><hr></section>")

    text.should include("Raw measurements (CSV)")
    text.should_not include("Fishing season")
  end

  it "keeps figures with notes under a teaser title" do
    notes = Array.new(3) do |index|
      "<div><a href='/routers/v#{index}'><img src='v#{index}.jpg' alt='Router #{index}'></a>" \
        "<div>Use plate NP-1#{index} and leave 22 mm below the connector." \
        "<sup>[<a href='#note-#{index}'>#{index + 1}</a>]</sup></div></div>"
    end.join
    html = "#{headline("Mounting the router")}#{story(1)}<h2>Related products</h2><div>#{notes}</div>"

    blocks(html, "https://northport.example/routers/mounting").should be_empty
  end

  it "keeps pictured cards under a title that only holds a teaser word" do
    figures = %w[falls lifting machinery].map do |name|
      "<div class='imageblock'><a href='#{name}.html'><img src='#{name}.png' alt='#{name}'></a>" \
        "<div class='title'>Injuries from #{name}, by quarter of the year</div></div>"
    end.join
    html = "#{headline("Workplace injuries")}#{story(1)}<div class='sect1'><h2>Work-related injuries by cause</h2>" \
           "<div class='sectionbody'>#{figures}</div></div>"

    blocks(html, "https://north.example/reports/workplace-injuries.html").should be_empty
  end

  it "keeps pictured cards under a title that does not say they lead elsewhere" do
    figures = %w[high middle low].map do |name|
      "<div class='imageblock'><a href='#{name}.html'><img src='#{name}.jpg' alt='#{name}'></a>" \
        "<div class='title'>#{name.capitalize} clouds, seen from the ground on a clear day</div></div>"
    end.join
    html = "#{headline("Cloud guide")}#{story(1)}<div class='sect1'><h2>Identification key</h2>" \
           "<div class='sectionbody'>#{figures}</div></div>"

    blocks(html, "https://weather.example/guide/clouds.html").should be_empty
  end

  it "keeps the cards in a post's body" do
    embeds = stories.each_with_index.map do |title, index|
      "<div class='ltag__link'><div class='story'><h3><a href='/wren/part-#{index}'>#{title}</a></h3>" \
        "<time datetime='2026-05-04'>May 4</time></div></div>"
    end.join
    html = "#{headline("Building a job runner")}<div class='crayons-article__body'><div class='callout'>" \
           "#{story(1)}</div><h2>The tutorials</h2>#{embeds}</div>"

    blocks(html, "https://dev.example.com/wren/job-runner").should be_empty
  end

  it "keeps a list of linked records without pictures" do
    records = %w[budget transport schools].map do |name|
      "<li><p><a href='#{name}.html'>#{name.capitalize} committee</a> — 2025-03-12</p></li>"
    end.join
    html = "#{headline("Council minutes")}<div id='content'><div class='box'>#{story(1)}</div><div class='sect1'>" \
           "<h2>Approved minutes</h2><div class='sectionbody'><ul>#{records}</ul></div></div></div>"

    blocks(html, "https://council.example/meetings/minutes.html").should be_empty
  end

  it "finds no teaser blocks on a folder's index page" do
    html = "#{headline("Examples")}#{story(2)}<div class='box'><h2>Snippets</h2>" \
           "<div class='grid'>#{cards(stories, '/docs/examples/')}</div></div>"

    blocks(html, "https://example.com/docs/examples/index.html").should be_empty
  end

  it "counts a section too long for teasers among the sections of a hub" do
    section = lambda do |name, folder, count|
      items = Array.new(count) do |index|
        "<li><img src='/img/#{index}.jpg' alt=''><h3><a href='/#{folder}/#{name}-#{index}'>#{name} #{index}</a></h3>" \
          "<p>What this page covers.</p></li>"
      end.join
      "<section><h2>#{name.capitalize}</h2><ul>#{items}</ul></section>"
    end
    html = "#{headline("Docs overview")}#{story(2)}#{section.call('tutorials', 'docs', 4)}" \
           "#{section.call('concepts', 'docs', 3)}#{section.call('integrations', 'integrations', 30)}"

    blocks(html, "https://example.com/docs/overview").should be_empty
  end

  it "takes no run of more items than teasers come in for pages like this one" do
    releases = Array.new(30) do |index|
      "<div class='release'><a href='/project/harbor/1.#{index}.0/'><p>1.#{index}.0</p>" \
        "<p><time datetime='2026-01-01'>Jan 1, 2026</time></p></a></div>"
    end.join
    html = "#{headline("harbor 1.30.0")}#{story(2)}<div class='history'><h2>Release history</h2>#{releases}</div>"

    blocks(html, "https://pypi.example.com/project/harbor/1.30.0/").should be_empty
  end

  it "takes the wrappers of runs too long for teasers for layout" do
    groups = %w[engine storage network].map do |name|
      releases = Array.new(30) do |index|
        "<li><a href='/releases/#{name}-1-#{index}'>1.#{index}</a> <time datetime='2026-05-04'>May 4</time></li>"
      end.join
      "<div class='family'><h3><a href='/releases/#{name}'>#{name.capitalize} releases</a></h3>" \
        "<ul>#{releases}</ul></div>"
    end.join
    html = "#{headline("Harbor releases")}#{story(2)}<div class='builds'><h2>Build history</h2>#{groups}</div>"

    blocks(html, "https://example.org/releases/index").should be_empty
  end

  it "keeps the teasers when the page would be left with a heading and a line" do
    products = Array.new(4) do |index|
      "<div class='tile'><a href='/en-us/mower-#{index}'><img src='/img/#{index}.jpg' alt=''>" \
        "<h3>Robotic mower #{index}</h3></a><p>Cuts up to #{index + 1} acres a day</p></div>"
    end.join
    html = "<h1>Robotic lawn mowers</h1><p>Quiet mowers for any lawn, without a boundary wire.</p>" \
           "<section><h2>Models</h2><div class='tiles'>#{products}</div></section>"

    markdown(html, "https://www.example.com/en-us/robotic-lawn-mowers").should include("Robotic mower 2")
  end

  it "drops the threads listed below a thread and keeps every post, with its attribution" do
    replies = {
      "wren" => "My starter smells like nail polish remover after two days in the fridge. Is it ruined, or hungry?",
      "basil" => "Just hungry. The acetone smell means the yeast ran out of food, so feed it twice in the warmth.",
      "sage" => "Agreed with basil. Keep it on the counter and it will smell sweet and yeasty again within a day."
    }
    posts = replies.map do |name, text|
      "<div class='post'><div class='meta'><span class='username'>#{name}</span> " \
        "<time datetime='2024-05-03T08:45:00Z'>May 3, 2024</time> <span>via the mobile app</span> " \
        "<span>edited twice today</span> <span>one more label here</span></div>" \
        "<div class='content'><p>#{text}</p></div></div>"
    end
    threads = ["Starter not rising after a week", "Best flour for a rye starter", "How often to feed a starter"]
    html = "<html><head><meta name='generator' content='XenForo'></head><body><main>" \
           "<h1>Starter smells like acetone</h1><div class='posts'>#{posts.join}</div>" \
           "<section><h2>Similar threads</h2><div class='grid'>#{cards(threads, '/threads/')}</div></section>" \
           "</main></body></html>"

    text = Nokodown.to_markdown(html, url: "https://forum.example.com/threads/starter")
    text.should include("**sage** · May 3, 2024")
    text.should include("smell sweet and yeasty")
    text.should_not include("Best flour for a rye starter")
  end

  it "drops XenForo's similar threads below a thread and keeps its posts" do
    url = "https://forums.studentdoctor.net/threads/official-2024-2025-infectious-disease-application-thread.1498484/"
    text = Nokodown.to_markdown(fixture("forum_similar_threads.html"), url: url)

    text.should include("Cincinnati has already sent out interview invitations")
    text.should_not include("Nephrology Fellowship Application Thread")
  end

  it "looks for no teasers where cleaning already dropped them, whatever the posts link to" do
    Nokodown::Teasers.any_instance.should_not_receive(:runs)
    text = "The starter rose again after two warm feeds. " * 6 +
           "See <a href='/threads/feeding-schedule.31/'>feeding</a> and <a href='/threads/rye-flour.42/'>rye</a>."
    posts = %w[wren basil sage].map do |name|
      "<article class='message'><span class='username'>#{name}</span> <time datetime='2024-10-08'>Oct 8, 2024</time>" \
        "<div class='message-body'><div class='bbWrapper'>#{text}</div></div></article>"
    end.join
    rows = ["Starter not rising", "Best flour for a rye starter", "How often to feed a starter"].map do |title|
      link = "<a href='/threads/#{title.downcase.tr(" ", "-")}.#{title.size}/'>#{title}</a>"
      "<div class='structItem'><div class='title'>#{link}</div><time datetime='2013-08-01'>Aug 1, 2013</time></div>"
    end.join
    html = "<html><head><meta name='generator' content='XenForo'></head><body><h1>Starter smells like acetone</h1>" \
           "<main><div class='block'>#{posts}</div><div class='block'><h2>Similar threads</h2>#{rows}</div></main>" \
           "</body></html>"

    Nokodown.to_markdown(html, url: "https://forum.example.com/threads/starter.900/").should include("two warm feeds")
  end

  it "looks for no teasers below a thread too short to lose them" do
    Nokodown::Teasers.any_instance.should_not_receive(:runs)
    replies = %r{<article class="message message--post js-post js-inlineModContainer  " itemscope.*</article>}m
    html = fixture("forum_similar_threads.html").sub(replies, "")
    url = "https://forums.studentdoctor.net/threads/official-2024-2025-infectious-disease-application-thread.1498484/"

    Nokodown.to_markdown(html, url: url).should include("Nephrology Fellowship Application Thread")
  end

  it "takes the letter XenForo shows for a member without an avatar for a picture" do
    avatar = "<span class='avatar avatar--default' role='img' aria-label='Jingleley'>J</span>"
    html = fixture("forum_similar_threads.html").gsub(/<img src="[^"]+" alt="(?:Deecee2DO|WildWing)"[^>]*>/, avatar)
    url = "https://forums.studentdoctor.net/threads/official-2024-2025-infectious-disease-application-thread.1498484/"

    Nokodown.to_markdown(html, url: url).should_not include("Nephrology Fellowship Application Thread")
  end

  it "keeps a member's own list of threads in a post" do
    unfurls = Array.new(4) do |index|
      "<div class='bbCodeBlock bbCodeBlock--unfurl'><div class='contentRow'><div class='contentRow-figure'>" \
        "<img src='/data/unfurl/#{index}.jpg' alt=''></div><div class='contentRow-main'><h3 class='contentRow-header'>" \
        "<a href='/threads/build-log-part-#{index}.90#{index}/'>Build log part #{index}</a></h3>" \
        "<div class='contentRow-snippet'>Pictures and temperatures inside.</div></div></div></div>"
    end.join
    post = "<article class='message-body'><div class='bbWrapper'>#{story(1)}<b>Related threads:</b><br>#{unfurls}" \
           "</div></article>"
    html = "#{headline("Water loop")}<div class='posts'><div class='post'>#{post}</div></div>"

    blocks(html, "https://forum.example.com/threads/water-loop.900/").should be_empty
  end

  it "keeps the attachments of a post" do
    files = %w[wiring-front wiring-back drive-label].each_with_index.map do |name, index|
      "<li class='file'><a href='/attachments/#{name}.#{180 + index}/'><img src='/data/#{name}.jpg' alt=''></a>" \
        "<span>#{name}.jpeg</span><span>3.1 MB, viewed 32 times</span></li>"
    end.join
    post = "<div class='post'><div class='meta'><span class='username'>stover</span> " \
           "<time datetime='2024-05-03T08:45:00Z'>May 3, 2024</time></div><div class='content'>#{story(1)}" \
           "<section><h4>Attachments</h4><ul>#{files}</ul></section></div></div>"
    html = "<html><body><h1>Wiring the drive</h1><div class='posts'>#{post * 2}</div></body></html>"
    body = Nokolexbor::HTML(html).at_css("body")
    Nokodown::Dom.assign_keys(body)
    Nokodown::PostAttribution.new(body).call.write([body])
    url = "https://forum.example.com/threads/wiring.1724/"

    described_class.new(body, url, Nokodown::UrlResolver.new(url)).call.should be_empty
  end

  it "keeps the posts of a thread whose titles link to the posts themselves" do
    posts = Array.new(5) do |index|
      id = 657_618 + index
      "<div class='post' id='p#{id}'><h3><a href='./viewtopic.php?p=#{id}#p#{id}'>Re: Door scripts</a></h3>" \
        "<p>Reply #{index}: the script runs once the map loads, so the door opens after the first switch.</p></div>"
    end.join
    html = "<div class='topic'>#{story(1)}#{posts}</div>"

    blocks(html, "https://forum.example.com/viewtopic.php?p=657618").should be_empty
  end

  it "finds pages like this one that link to an anchor every such page has" do
    items = Array.new(4) do |index|
      "<div class='col'><a href='producto.php?id=#{480 + index}#a'><img src='/img/#{index}.jpg' alt=''>" \
        "Drain service #{index}</a></div>"
    end.join
    html = "<a name='a'></a>#{headline("Drain cleaning")}#{story(1)}<h3>Related posts</h3>" \
           "<div class='row'>#{items}</div>"

    blocks(html, "https://plumber.example.com/producto.php?id=566").should_not be_empty
  end

  it "keeps the records a catalogue lists on a category page" do
    records = Array.new(4) do |index|
      "<div class='record'><img src='/covers/#{index}.jpg' alt=''>" \
        "<a href='index.php?lvl=notice_display&amp;id=#{4100 + index}'>Soil survey, volume #{index + 1}</a>" \
        "<span>Report, 2019</span></div>"
    end.join
    html = "<div class='category'>#{story(1)}#{records}</div>"

    blocks(html, "https://library.example.org/index.php?lvl=categ_see&id=83018").should be_empty
  end

  it "finds no block in the cards spread between the paragraphs of an article" do
    figures = stories.map { |title| "#{cards([title], '/blog/')}#{story(1)}" }
    html = "<h1>Bridge reopens</h1><div class='entry'>#{story(1)}<p>See our earlier report.</p>#{figures.join}</div>"

    blocks(html, article_url).should be_empty
  end

  it "keeps cards each under a heading of its own, whatever the heading says" do
    widgets = stories.map { |title| "<h2>Related posts</h2>#{cards([title], '/blog/')}" }
    html = "#{headline("Bridge reopens")}#{story(3)}<div class='column'>#{widgets.join}</div>"

    blocks(html, article_url).should be_empty
  end

  it "finds no block in the screenshots under the step headings of an article" do
    steps = Array.new(3) do |index|
      "<h2>Step #{index + 1}</h2><figure><a href='/blog/bridge-reopens-0#{index + 1}/'>" \
        "<img src='/img/step-#{index}.png' alt=''></a></figure>"
    end
    html = "<h1>Bridge reopens</h1><div class='entry'>#{story(2)}#{steps.join}</div>"

    blocks(html, article_url).should be_empty
  end

  it "does not take a sentence before a list of cards for its title" do
    grid = "<div class='grid'>#{cards(stories, '/blog/')}</div>"
    html = "#{headline("Bridge reopens")}#{story(3)}<p>See our earlier report.</p>#{grid}"

    markdown(html, article_url, type: "article").should include("See our earlier report.")
  end

  it "keeps a list of links in the prose" do
    items = stories.map { |title| "<li><a href='/blog/#{title.length}'>#{title}</a> explains the next step.</li>" }

    html = "#{headline("Getting started")}#{story(4)}<h2>What's next</h2><ul>#{items.join}</ul>"
    blocks(html, article_url).should be_empty
  end

  it "keeps a wiki's gallery, whose images open their files and whose captions link to articles" do
    names = %w[Cluny_Abbey Saint-Denis Chartres_Cathedral Notre-Dame]
    items = names.map do |name|
      "<li class='gallerybox'><div class='thumb'><a href='/wiki/File:#{name}.jpg' class='mw-file-description'>" \
        "<img src='/img/#{name}.jpg' alt=''></a></div><div class='gallerytext'>Vaults of " \
        "<a href='/wiki/#{name}'>#{name.tr('_', ' ')}</a>, begun 1140</div></li>"
    end.join
    html = "#{headline("Gothic architecture")}#{story(3)}<h3>Early Gothic</h3><ul class='gallery'>#{items}</ul>"

    blocks(html, "https://en.wikipedia.org/wiki/Gothic_architecture").should be_empty
  end

  it "keeps a wiki's lists when most of the article's own links go to other articles" do
    places = %w[Venice Graz Helsingborg Monterey Ravenna Sanya]
    prose = Array.new(12) { |index| "<a href='/wiki/Topic_#{index}'>topic #{index}</a>" }.join(", ")
    twins = places.map do |place|
      "<li><span class='flagicon'><img src='/img/flag-#{place}.png' alt='' width='23' height='15'></span> " \
        "<a href='/wiki/#{place}'>#{place}</a>, Italy</li>"
    end.join
    html = "#{headline("Dubrovnik")}#{story(3)}<p>See #{prose}.</p><section><h2>Twin towns and sister cities</h2>" \
           "<p>Dubrovnik is twinned with:</p><ul>#{twins}</ul></section>"

    blocks(html, "https://en.wikipedia.org/wiki/Dubrovnik").should be_empty
  end

  it "does not take an ISBN for a date" do
    sources = [["Bain", "1-74104-535-5"], ["King", "978-0-14-301867-4"], ["Garden", "978-1-57607-868-6"]]
    books = sources.map do |author, isbn|
      "<li><a href='/wiki/#{author}'>#{author}</a> (2006). <i>New Zealand</i>. " \
        "<a href='/wiki/Special:BookSources/#{isbn}'>ISBN #{isbn}</a>.</li>"
    end.join
    html = "#{headline("New Zealand")}#{story(3)}<h3>Sources</h3><ul>#{books}</ul>"

    blocks(html, "https://en.wikipedia.org/wiki/New_Zealand").should be_empty
  end

  it "finds no teaser blocks on a site's home page" do
    blocks(article, article_url).should_not be_empty
    blocks(article, "https://news.example.com/en/").should be_empty
  end

  it "looks for the titles of runs side by side in time linear in their wrapper" do
    photos = Array.new(1000) do |run|
      shape = run.to_s(26).tr("0-9a-p", "a-z")
      Array.new(3) do |index|
        "<div class='#{shape}'><a href='/photos/#{run}-#{index}'><img src='/img/#{run}-#{index}.jpg' alt=''></a></div>"
      end.join
    end
    html = "<h1>Harbor photos</h1><div class='wall'>#{photos.join}</div>"
    started = cpu_time
    found = blocks(html, "https://news.example.com/photos/harbor")

    (cpu_time - started).should < 2
    found.should be_empty
  end

  it "asks whether the wrappers of runs hold the page's heading in time linear in the page" do
    groups = Array.new(2000) do |group|
      photos = Array.new(3) do |index|
        "<div class='photo'><a href='/photos/#{group}-#{index}'><img src='/img/#{group}-#{index}.jpg' alt=''></a></div>"
      end
      "<div class='group'>#{photos.join}</div>"
    end
    html = "<h1>Harbor photos</h1><div class='wall'><h2>Photos</h2>#{groups.join}</div>"
    started = cpu_time
    found = blocks(html, "https://news.example.com/photos/harbor")

    (cpu_time - started).should < 2
    found.should be_empty
  end

  it "asks about the copies of a misnested formatting element in time linear in their number" do
    groups = Array.new(5000) do |group|
      photos = Array.new(3) do |index|
        "<a href='/photos/#{group}-#{index}'><img src='/img/#{group}-#{index}.jpg' alt=''></a>"
      end
      "<p>#{photos.join}<span itemprop='articleBody'>Harbor</span></p>"
    end
    html = "<h1>Harbor photos</h1><p><font face='Arial'>Photos of the harbor</p>#{groups.join}"
    started = cpu_time
    found = blocks(html, "https://news.example.com/photos/harbor")

    (cpu_time - started).should < 3
    found.should be_empty
  end

  it "drops blocks from the copies of a misnested formatting element in time linear in their number" do
    boxes = Array.new(6000) do |index|
      "<p><a class='box' href='/news/#{index}'>Story number #{index}</a> Caption of the harbor story.</p>"
    end
    html = "<div class='main'><p><font face='Arial'>Photos of the harbor</p>#{boxes.join}</div>"
    body = Nokolexbor::HTML(html).at_css("body")
    Nokodown::Dom.assign_keys(body)
    keys = body.css(".box").to_h { |box| [Nokodown::Dom.key(box), nil] }
    started = cpu_time
    main = described_class.strip([body.at_css(".main")], keys).first

    (cpu_time - started).should < 1
    main.at_css(".box").should be_nil
    main.css("font").size.should == 6001
  end

  it "drops many blocks from one column in time linear in the column" do
    photos = "<figure><img src='/img/harbor.jpg' alt=''></figure>" * 1000
    boxes = Array.new(1000) { |index| "<div class='box'><a href='/news/#{index}'>Story number #{index}</a></div>" }
    html = "<html><body><div class='main'><div class='column'>#{photos}#{boxes.join}#{story(80)}</div></div>" \
           "</body></html>"
    body = Nokolexbor::HTML(html).at_css("body")
    Nokodown::Dom.assign_keys(body)
    keys = body.css(".box").to_h { |box| [Nokodown::Dom.key(box), nil] }
    started = cpu_time
    column = described_class.strip([body.at_css(".main")], keys).first.at_css(".column")

    (cpu_time - started).should < 1
    column.at_css(".box").should be_nil
    column.css("figure").size.should == 1000
  end
end
