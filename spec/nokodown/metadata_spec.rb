# frozen_string_literal: true

RSpec.describe Nokodown::Metadata do
  def metadata(head, body = "")
    metadata_at(nil, head, body)
  end

  def metadata_at(url, head, body = "")
    Nokodown::Metadata.new(Nokolexbor::HTML("<html><head>#{head}</head><body>#{body}</body></html>"), url).to_h
  end

  it "prefers JSON-LD article data" do
    json = { "@context" => "https://schema.org", "@graph" => [
      { "@type" => "WebSite", "name" => "Site" },
      { "@type" => "BlogPosting", "headline" => "From JSON-LD", "datePublished" => "2026-01-02",
        "author" => [{ "name" => "Ada" }, { "name" => "Grace" }], "publisher" => { "name" => "Example Press" } }
    ] }
    result = metadata(%(<title>Other</title><script type="application/ld+json">#{JSON.generate(json)}</script>))

    result[:title].should == "From JSON-LD"
    result[:byline].should == "Ada, Grace"
    result[:published_time].should == "2026-01-02"
    result[:site_name].should == "Example Press"
    result[:page_type].should == :article
  end

  it "reads a forum thread's opening post like an article but types the page as a forum" do
    json = { "@type" => "DiscussionForumPosting", "headline" => "Starter smells like acetone", "author" => { "name" => "wren" } }
    result = metadata(%(<title>Other</title><script type="application/ld+json">#{JSON.generate(json)}</script>))

    result[:title].should == "Starter smells like acetone"
    result[:byline].should == "wren"
    result[:page_type].should == :forum
  end

  it "detects forums from nested JSON-LD, microdata or the forum software" do
    nested = { "@type" => "WebPage", "mainEntity" => { "@type" => "DiscussionForumPosting", "headline" => "Thread" } }

    metadata(%(<script type="application/ld+json">#{JSON.generate(nested)}</script>))[:page_type].should == :forum
    metadata("", '<div itemscope itemtype="https://schema.org/DiscussionForumPosting"></div>')[:page_type].should == :forum
    metadata('<meta name="generator" content="Discourse 3.4.0 - https://github.com/discourse/discourse">')[:page_type].should == :forum
  end

  it "keeps a news article whose reader comments are forum postings an article" do
    json = { "@type" => "NewsArticle", "headline" => "Council votes", "comment" => [{ "@type" => "DiscussionForumPosting", "text" => "Shame" }] }
    microdata = '<article itemscope itemtype="https://schema.org/NewsArticle"><div itemprop="comment" itemscope itemtype="https://schema.org/DiscussionForumPosting"></div></article>'

    metadata(%(<script type="application/ld+json">#{JSON.generate(json)}</script>))[:page_type].should == :article
    metadata('<meta property="og:type" content="article">', microdata)[:page_type].should == :article
  end

  it "detects Q&A pages" do
    json = { "@type" => "QAPage", "mainEntity" => { "@type" => "Question", "name" => "Why is RAID not a backup?" } }

    metadata(%(<script type="application/ld+json">#{JSON.generate(json)}</script>))[:page_type].should == :qa
    metadata("", '<div itemscope itemtype="https://schema.org/QAPage"></div>')[:page_type].should == :qa
  end

  it "ignores malformed JSON-LD" do
    metadata(%(<title>Plain title here</title><script type="application/ld+json">{oops</script>))[:title].should == "Plain title here"
  end

  it "reads Open Graph and other meta tags" do
    result = metadata(<<~HTML)
      <meta property="og:title" content="Open Graph Title">
      <meta property="og:site_name" content="Example">
      <meta name="author" content="Lin">
      <meta name="description" content="A description &amp;amp; more">
      <meta property="article:published_time" content="2026-03-04T05:06:07Z">
      <meta property="og:type" content="product">
    HTML

    result[:title].should == "Open Graph Title"
    result[:byline].should == "Lin"
    result[:excerpt].should == "A description & more"
    result[:published_time].should == "2026-03-04T05:06:07Z"
    result[:page_type].should == :product
  end

  it "decodes the named entities left in metadata values" do
    json = { "@type" => "Article", "headline" => "Lot B, Kitchener: MLS&reg; #1038 &ndash; Caf&eacute; &lt;3" }

    metadata(%(<script type="application/ld+json">#{JSON.generate(json)}</script>))[:title].should == "Lot B, Kitchener: MLS® #1038 – Café <3"
  end

  it "keeps an entity that the page's text shows as written" do
    json = { "@type" => "Article", "headline" => "How can I keep &nbsp; in Q&amp;A?" }

    metadata(%(<script type="application/ld+json">#{JSON.generate(json)}</script>), "<h1>How can I keep &amp;nbsp; in Q&amp;amp;A?</h1>")[:title]
      .should == "How can I keep &nbsp; in Q&A?"
  end

  it "decodes only entities that end with a semicolon" do
    json = { "@type" => "Article", "headline" => "Search?q=tea&copy=1 &ndash; Shop" }

    metadata(%(<script type="application/ld+json">#{JSON.generate(json)}</script>))[:title].should == "Search?q=tea&copy=1 – Shop"
  end

  it "removes the site name from the title" do
    metadata(%(<title>Release notes | Example</title><meta property="og:site_name" content="Example">))[:title].should == "Release notes"
  end

  it "keeps the whole title when cutting it would leave too little" do
    metadata("<title>Pricing | Example Corp</title>")[:title].should == "Pricing | Example Corp"
  end

  it "keeps the H1's part of the title, dropping sections, site names and keywords" do
    metadata("<title>Using the Widget API - Web APIs | Example Docs</title>", "<main><h1>Using the Widget API</h1></main>")[:title]
      .should == "Using the Widget API"
    metadata('<meta property="og:title" content="Do Smart Thermostats Save Money? | Heating, Cooling and Air Quality">', "<h1>Do smart thermostats save money?</h1>")[:title]
      .should == "Do Smart Thermostats Save Money?"
  end

  it "takes an H1 whose permalink links to the page itself for the page's name" do
    body = '<h1>Using the Widget API <a href="#using-the-widget-api">¶</a></h1>'

    metadata("<title>Using the Widget API - Web APIs | Example Docs</title>", body)[:title].should == "Using the Widget API"
  end

  it "keeps the title when the H1 only matches its first words" do
    metadata('<meta property="og:title" content="Trail Running Shoes for Women">', "<h1>Trail Running</h1>")[:title].should == "Trail Running Shoes for Women"
  end

  it "does not cut at an underscore inside a file name" do
    metadata("<title>install_guide_linux</title>", "<h1>install</h1>")[:title].should == "install_guide_linux"
  end

  it "does not cut at a slash, which also joins words within a name" do
    metadata("<title>Rock / Pop Music Store Online</title>", "<h1>Rock</h1>")[:title]
      .should == "Rock / Pop Music Store Online"
  end

  it "matches an H1 whose letters change length when downcased" do
    metadata("<title>İstanbul Gezi Rehberi | Örnek Site</title>", "<h1>İstanbul Gezi Rehberi</h1>")[:title]
      .should == "İstanbul Gezi Rehberi"
  end

  it "drops a logo H1's name from the title instead of taking it for the page's name" do
    head = '<meta property="og:title" content="Example Corp | Industrial Widgets">'

    metadata(head, '<header><h1><a href="/">Example Corp</a></h1></header>')[:title].should == "Industrial Widgets"
    metadata(head, '<h1><a href="https://example.com/index.html">Example Corp</a></h1>')[:title].should == "Industrial Widgets"
    metadata(head, '<h1><a href="/en-us/">Example Corp</a></h1>')[:title].should == "Industrial Widgets"
    metadata(head, '<h1><a href="/?ref=logo">Example Corp</a></h1>')[:title].should == "Industrial Widgets"
    metadata(head, '<header><h1 class="site-title">Example Corp</h1></header>')[:title].should == "Industrial Widgets"
  end

  it "does not take a wiki page's H1 that links to index.php for the site's name" do
    body = '<h1><a href="index.php?Ownership%20Rules">Ownership Rules</a></h1>'

    metadata("<title>Ownership Rules - Example Wiki</title>", body)[:title].should == "Ownership Rules"
  end

  it "drops a book's name that its H1 repeats at the end of the title when the rest is a heading" do
    body = '<div class="menu-bar"><h1 class="menu-title">The Example Book</h1></div><main><h2>Understanding Ownership Rules</h2></main>'

    metadata("<title>Understanding Ownership Rules - The Example Book</title>", body)[:title].should == "Understanding Ownership Rules"
  end

  it "takes a heading in the article's own header for the page's name" do
    body = "<header><h1>The Example Baking Blog</h1></header><article><header><h2>How to Bake Bread</h2></header></article>"

    metadata("<title>How to Bake Bread - The Example Baking Blog</title>", body)[:title].should == "How to Bake Bread"
  end

  it "keeps a 'Site | Page' title whose site name is not a heading" do
    metadata("<title>City of Springfield | Parks and Recreation</title>", "<div><h1>Parks and Recreation</h1></div>")[:title]
      .should == "City of Springfield | Parks and Recreation"
  end

  it "keeps a 'Site | Page' title whose site name is a heading of fewer than 3 words" do
    metadata("<title>Acme | Contact Us</title>", "<div><h1>Contact Us</h1></div><aside><h3>Acme</h3></aside>")[:title]
      .should == "Acme | Contact Us"
  end

  it "keeps a 'Site | Page' title whose site name is a plain H1 or a heading in the site's header or footer" do
    title = "City of Springfield | Parks and Recreation"
    page = "<main><h1>Parks and Recreation</h1></main>"
    site_headings = [
      '<div class="masthead"><h2 class="site-name">City of Springfield</h2></div>',
      "<footer><h3>City of Springfield</h3></footer>"
    ]

    site_headings.each { |site| metadata("<title>#{title}</title>", site + page)[:title].should == title }
    metadata("<title>City of Springfield » Parks and Recreation</title>", "<div><h1>City of Springfield</h1></div>#{page}")[:title]
      .should == "City of Springfield » Parks and Recreation"
  end

  it "drops the site's name as its domain spells it from either end of the title" do
    url = "https://www.gta-series.com/it/armi.html"

    metadata_at(url, "<title>Fucili d'assalto - GTA-Series.com</title>")[:title].should == "Fucili d'assalto"
    metadata_at(url, "<title>GTA-Series.com | Fucili d'assalto</title>")[:title].should == "Fucili d'assalto"
  end

  it "drops a last part that names a short domain" do
    metadata_at("https://www.jec.com.br/noticias/ingressos", "<title>Ingressos à venda | JEC</title>")[:title].should == "Ingressos à venda"
  end

  it "keeps a last part that only mentions the domain" do
    title = "Tournament Chess Pieces for Sale Online from chessbazaar"

    metadata_at("https://www.chessbazaar.com/chess-pieces/tournament.html", "<title>#{title}</title>", "<h1>Tournament Chess Pieces</h1>")[:title]
      .should == title
  end

  it "keeps a leading site that the page's heading starts with" do
    url = "https://github.com/webcompat/web-bugs/issues/231748"

    metadata_at(url, "<title>github.com - video doesn't play</title>", "<h1>github.com - video doesn't play</h1>")[:title]
      .should == "github.com - video doesn't play"
  end

  it "keeps a leading part that the page's heading is" do
    url = "https://oauth2-proxy.github.io/oauth2-proxy/configuration/providers/github/"

    metadata_at(url, "<title>GitHub | OAuth2 Proxy</title>", "<h1>GitHub</h1>")[:title].should == "GitHub"
    metadata_at(url, "<title>GitHub | OAuth2 Proxy</title>", "<h1 class='logo'>GitHub</h1>")[:title].should == "OAuth2 Proxy"
  end

  it "takes the end of a title after parts that only name the site" do
    metadata_at("https://www.soundstagexperience.com/index.php/features/686-best-headphones",
                "<title>SoundStage! Xperience | SoundStageXperience.com - The Five Best Headphones</title>")[:title]
      .should == "The Five Best Headphones"
    metadata_at("https://www.example.com/news/1", "<title>Example | Example.com</title>")[:title].should == "Example"
  end

  it "keeps an end that only starts the site's name" do
    head = '<meta property="og:site_name" content="Stack Overflow"><meta property="og:title" content="Recursion Java - Stack">'

    metadata_at("https://stackoverflow.com/questions/46016822/recursion-java-stack", head, "<h1>Recursion Java - Stack</h1>")[:title]
      .should == "Recursion Java - Stack"
  end

  it "keeps an end that only starts a word of the site's name" do
    head = '<meta property="og:site_name" content="GitHub"><title>Training on Source Control - Git</title>'

    metadata_at("https://github.com/someone/overview/issues/4", head, "<h1>Training on Source Control - Git</h1>")[:title]
      .should == "Training on Source Control - Git"
  end

  it "does not take an application-name that repeats the page's title for the site's name" do
    title = "Susijengin kasinoväitteet nousivat esiin murskatappion jälkeen – Lassi Tuovi vaikeni"
    head = %(<meta property="og:site_name" content="Ilta-Sanomat"><meta property="og:title" content="#{title}">) +
           %(<meta name="application-name" content="#{title}"><title>#{title}</title>)

    metadata_at("https://www.is.fi/koripallo/art-2000012448162.html", head, "<h1>#{title}</h1>")[:title].should == title
  end

  it "keeps a declared title that names the site when the page's heading goes on from it" do
    head = '<title>github.com · Issue #221135 · AdguardTeam/AdguardFilters · GitHub</title><meta property="og:site_name" content="GitHub">' \
           '<script type="application/ld+json">{"@type":"DiscussionForumPosting","headline":"github.com"}</script>'

    metadata_at("https://github.com/AdguardTeam/AdguardFilters/issues/221135", head, "<h1>github.com #221135</h1>")[:title].should == "github.com"
  end

  it "cuts the site's name from a title of thousands of parts in linear time" do
    parts = Array.new(3000) { |index| "cheap flights #{index}" }
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    title = metadata_at("https://www.example.com/travel/deals", "<title>#{parts.join(' | ')} | Example.com</title>")[:title]

    (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).should < 2
    title.should == parts.join(" | ")
  end

  it "takes the last part of a breadcrumb title that the site's name leads" do
    metadata_at("http://www.gta-series.com/it/gta-5/armi.html", "<title>GTA-Series.com » GTA 5 » Armi » Fucili d'assalto</title>")[:title]
      .should == "Fucili d'assalto"
  end

  it "keeps the page's own separators after a breadcrumb that the site's name leads" do
    metadata_at("https://acme-blog.com/2020/rust/", "<title>Acme Blog » Blog Archive » Why we moved to Rust - Part 2</title>")[:title]
      .should == "Why we moved to Rust - Part 2"
    metadata_at("https://ppag.pl/dzien-1/", "<title>PPAG » Dzień 1 – Aby urosnąć, trzeba obumrzeć</title>")[:title]
      .should == "Dzień 1 – Aby urosnąć, trzeba obumrzeć"
  end

  it "takes the <title> when the declared title only names the site" do
    head = '<meta property="og:title" content="Seongnam Library"><title>Seongnam Library > Notices > Card spending report</title>'

    metadata(head, '<h1 class="header-logo"><a href="/sn/index.do">Seongnam Library</a></h1>')[:title].should == "Card spending report"
  end

  it "keeps the site's name in the title of its home page" do
    metadata_at("https://hughlupton.com/", "<title>Hugh Lupton - Storyteller</title>")[:title].should == "Hugh Lupton - Storyteller"
  end

  it "keeps the site's name in the title of a language's home page" do
    metadata_at("https://hughlupton.com/en/", "<title>Hugh Lupton - Storyteller</title>")[:title].should == "Hugh Lupton - Storyteller"
  end

  it "cuts the title after the H1's words before the site's name" do
    metadata_at("https://www.eventernote.com/events", "<title>June 2016 events and lives Eventernote</title>", "<h1>June 2016 events and lives</h1>")[:title]
      .should == "June 2016 events and lives"
  end

  it "reads a URL given as bytes" do
    url = "https://münchen.de/kultur/die-neue-bibliothek-%zz".b

    metadata_at(url, "<title>Die neue Bibliothek - München.de</title>")[:title].should == "Die neue Bibliothek"
  end

  it "reads a line break in the H1 as a space between its words" do
    body = "<h1>Máquinas de café<br><span>para caterings</span></h1>"

    metadata("<title>Máquinas de café para caterings: guía de compra</title>", body)[:title].should == "Máquinas de café para caterings"
  end

  it "leaves styles and scripts set inside the H1 out of its text" do
    body = "<h1><style>.css-1a{font-weight:700}</style><a href='/brand/bader'>Bader</a><br>" \
           "<script>window.x = 1</script><span>The Cream Face Moisturizer</span></h1>"

    metadata("<title>Bader The Cream Face Moisturizer, 50 ml for all skin types</title>", body)[:title].should == "Bader The Cream Face Moisturizer"
  end

  it "leaves a noscript copy of an image in the H1 out of its text" do
    body = "<h1><img data-src='/a.jpg'><noscript><img src='/a.jpg' alt='x'></noscript>Council votes on the new bridge</h1>"

    metadata("<title>Council votes on the new bridge: what it means</title>", body)[:title].should == "Council votes on the new bridge"
  end

  it "reads an H1 with a line break thousands of levels deep" do
    body = "<h1>Deep#{'<span>' * 20_000}<br>heading#{'</span>' * 20_000}</h1>"

    Thread.new { metadata_at("https://example.com/deep-heading", "<title>Deep heading</title>", body)[:title] }.value.should == "Deep heading"
  end

  it "does not match an H1 without words to the end of a title without words" do
    body = '<h1><img src="/logo.png" alt=""></h1><h2>Understanding Ownership Rules</h2>'

    metadata("<title>Understanding Ownership Rules - ★★★</title>", body)[:title].should == "Understanding Ownership Rules - ★★★"
  end

  it "uses the document byline and language when there is no metadata" do
    result = metadata("<title>Post title with enough words</title>", '<p class="byline">By Sam Rivera</p>')

    result[:byline].should == "Sam Rivera"
    Nokodown.extract('<html lang="pt-BR"><p>Olá</p></html>').lang.should == "pt-BR"
  end

  it "reads the language from the first content-language tag, also when that has no content" do
    tags = '<meta http-equiv="content-language"><meta http-equiv="content-language" content="en">'

    Nokodown.extract("<html><head>#{tags}</head><body><p>Hello</p></body></html>").lang.should be_nil
    Nokodown.extract("<html><head><meta http-equiv=\"content-language\" content=\"en\"></head><body><p>Hello</p></body></html>").lang.should == "en"
  end
end
