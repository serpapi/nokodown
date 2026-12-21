# frozen_string_literal: true

RSpec.describe "Introductions before the article body" do
  let(:steps) do
    Array.new(40) do |index|
      "Step #{index + 1} of the walkthrough sets one option of the request, shows it in a short example, and says when it matters."
    end
  end
  let(:first) { "The Fetch API provides an interface for fetching resources, including across the network, from scripts." }
  let(:second) { "It is the modern replacement for the older request object, and unlike it, every call is based on promises." }

  def page(lead)
    body = steps.map { |text| "<p>#{text}</p>" }.join
    html = "<html><head><title>Using fetch</title></head><body><main><h1>Using fetch</h1>#{lead}" \
           "<div class=\"reference-body\"><h2>Making a request</h2>#{body}</div></main></body></html>"
    Nokodown.extract(html, url: "https://example.com/docs/using-fetch")
  end

  it "keeps paragraphs that open the page in a block of their own" do
    result = page(%(<div class="reference-header"><p>#{first}</p><p>#{second}</p></div>))

    result.mode.should == :article
    result.markdown.should start_with("# Using fetch\n\n#{first}\n\n#{second}\n\n## Making a request")
    result.markdown.should include("Step 40 of the walkthrough")
  end

  it "also keeps a genuine introduction when formatting spans two paragraphs in the body" do
    body = steps.map { |text| "<p>#{text}</p>" }.join
    html = %(<main><h1>Using fetch</h1><div><p>#{first}</p><p>#{second}</p></div>) +
           %(<div class="reference-body"><h2>Making a request</h2>#{body}<p><b class="font">start</p><p>end</b></p></div></main>)

    Nokodown.to_markdown(html).should include(first)
  end

  it "keeps them when other blocks stand between them and the body" do
    result = page(%(<div class="summary"><p>#{first}</p><p>#{second}</p></div><div class="badges"><span>Baseline</span></div>))

    result.markdown.should include(first)
    result.markdown.index(second).should < result.markdown.index("## Making a request")
  end

  it "keeps them under a heading of their own" do
    result = page(%(<div class="summary"><h2>Key takeaways</h2><p>#{first}</p><p>#{second}</p></div>))

    result.markdown.should start_with("# Using fetch\n\n## Key takeaways\n\n#{first}\n\n#{second}\n\n## Making a request")
  end

  it "keeps a summary in a layout cell but checks its container for attribution" do
    summary = %(<table><tr><td><p>#{first}</p><p>#{second}</p></td></tr></table>)
    page(%(<div class="summary">#{summary}</div>)).markdown.should include(first, second)
    page(%(<div>#{summary.sub("<td>", '<td id="author-box">')}</div>)).markdown.should_not include(first)
  end

  it "keeps an introduction that also has a list of takeaways" do
    takeaway = "The browser chooses how it handles the response based on the options supplied by the caller and the server headers."
    summary = %(<div><h2>Key takeaways</h2><ul><li><p>#{takeaway}</p></li></ul><p>#{first}</p><p>#{second}</p></div>)
    page(summary).markdown.should include(takeaway, first, second)
  end

  it "reads thousands of blocks before the body in time linear in their number" do
    notes = Array.new(3000) { |index| %(<div class="note"><p>Note #{index}: #{first}</p><p>Note #{index}: #{second}</p></div>) }.join
    started = Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID)
    result = page(notes)

    (Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID) - started).should < 5
    result.markdown.should include("Step 40 of the walkthrough")
  end

  it "leaves out paragraphs that stand above the page's heading" do
    notice = %(<div class="opening"><p>#{first}</p><p>#{second}</p></div>)
    html = "<html><head><title>Using fetch</title></head><body><main>#{notice}<h1>Using fetch</h1>" \
           "<div class=\"reference-body\"><h2>Making a request</h2>#{steps.map { |text| "<p>#{text}</p>" }.join}</div></main></body></html>"
    markdown = Nokodown.to_markdown(html, url: "https://example.com/docs/using-fetch")

    markdown.should start_with("# Using fetch\n\n## Making a request")
    markdown.should_not include(first)
  end

  it "leaves out a block of short paragraphs" do
    short = Array.new(4) { |index| "<p>Short line #{index} of forty characters or so.</p>" }.join
    result = page(%(<div class="opening">#{short}</div>))

    result.markdown.should_not include("Short line 2")
  end

  it "leaves out notices before the heading inside the selected article" do
    body = steps.map { |text| "<p>#{text}</p>" }.join
    html = %(<main><div><p>#{first}</p><p>#{second}</p></div>) +
           %(<div class="reference-body"><h1>Using fetch</h1><h2>Making a request</h2>#{body}</div></main>)
    markdown = Nokodown.to_markdown(html)

    markdown.should start_with("# Using fetch\n\n## Making a request")
    markdown.should_not include(first)
  end

  it "does not take a previous post with a linked title for an introduction" do
    ['<h2><a href="/earlier">Handling responses</a></h2>', '<a href="/earlier"><h2>Handling responses</h2></a>'].each do |title|
      result = page(%(<div class="post">#{title}<p>#{first}</p><p>#{second}</p></div>))

      result.markdown.should_not include("Handling responses")
      result.markdown.should_not include(first)
    end
  end

  it "checks the paragraph containers inside neutral wrappers" do
    ['id="author-box"', 'class="comment-body"', 'role="complementary"', 'aria-label="Information"'].each do |attribute|
      result = page(%(<div><div #{attribute}><div><p>#{first}</p><p>#{second}</p></div></div></div>))

      result.markdown.should_not include(first)
    end
  end

  it "leaves out a block of several paragraphs that are each under 80 characters" do
    lines = Array.new(4) { |index| "<p>Line #{index} is a short note of sixty characters, more or less.</p>" }.join
    result = page(%(<div class="opening">#{lines}</div>))

    result.markdown.should_not include("Line 2 is a short note")
  end

  it "writes them once when the body is short enough for its score to take them too" do
    lead = %(<div class="summary"><h2>Key takeaways</h2><p>#{first}</p><p>#{second}</p><ul><li>Requests</li><li>Responses</li></ul></div>)
    html = "<html><head><title>Using fetch</title></head><body><main><h1>Using fetch</h1>#{lead}" \
           "<div class=\"reference-body\"><h2>Making a request</h2>#{steps.first(3).map { |text| "<p>#{text}</p>" }.join}</div></main></body></html>"
    markdown = Nokodown.to_markdown(html, url: "https://example.com/docs/using-fetch")

    markdown.scan("## Key takeaways").size.should == 1
    markdown.scan("- Responses").size.should == 1
  end

  it "leaves out paragraphs that stand outside the page's main element" do
    body = steps.map { |text| "<p>#{text}</p>" }.join
    html = "<html><head><title>Using fetch</title></head><body><div class=\"opening\"><p>#{first}</p><p>#{second}</p></div>" \
           "<main><h1>Using fetch</h1>#{body}</main></body></html>"

    Nokodown.to_markdown(html, url: "https://example.com/docs/using-fetch").should_not include(first)
  end

  it "leaves out a block that follows the body" do
    body = steps.map { |text| "<p>#{text}</p>" }.join
    html = "<html><head><title>Using fetch</title></head><body><main><h1>Using fetch</h1>" \
           "<div class=\"reference-body\"><h2>Making a request</h2>#{body}</div>" \
           "<div class=\"closing\"><p>#{first}</p><p>#{second}</p></div></main></body></html>"

    Nokodown.to_markdown(html, url: "https://example.com/docs/using-fetch").should_not include(first)
  end

  it "leaves out a block with a single paragraph" do
    result = page(%(<div class="deck"><p>#{first}</p></div>))

    result.markdown.should_not include(first)
    result.markdown.should include("## Making a request")
  end

  it "leaves out a block that is mostly links" do
    links = [first, second].map { |text| %(<p><a href="/docs/other">#{text}</a></p>) }.join
    result = page(%(<div class="see">#{links}</div>))

    result.markdown.should_not include(first)
  end

  it "leaves out a block named as a promotion or a comment thread" do
    %w[promo-banner comments].each do |name|
      result = page(%(<div class="#{name}"><p>#{first}</p><p>#{second}</p></div>))

      result.markdown.should_not include(first)
    end
  end

  it "leaves out a block named as a widget or as a list of what is popular" do
    %w[widget trending].each do |name|
      page(%(<div class="#{name}"><p>#{first}</p><p>#{second}</p></div>)).markdown.should_not include(first)
    end
  end

  it "leaves out paragraphs inside a block named after an author, however deep" do
    %w[author-box AuthorBox].each do |name|
      result = page(%(<div class="top"><div class="#{name}"><div class="inner"><p>#{first}</p><p>#{second}</p></div></div></div>))

      result.markdown.should_not include(first)
    end
  end

  it "leaves out a block that is more than a plain container" do
    %w[aside header footer figure details blockquote].each do |tag|
      page("<#{tag}><p>#{first}</p><p>#{second}</p></#{tag}>").markdown.should_not include(first)
    end
    ['role="complementary"', 'role="dialog"', 'aria-label="About the author"'].each do |attribute|
      page("<div #{attribute}><p>#{first}</p><p>#{second}</p></div>").markdown.should_not include(first)
    end
  end

  it "leaves out a block named after an author, a notice or an offer" do
    %w[author-box byline bio about-me paywall privacy-notice premium-teaser previous].each do |name|
      page(%(<div class="#{name}"><p>#{first}</p><p>#{second}</p></div>)).markdown.should_not include(first)
      page(%(<div class="wrap"><div class="#{name}"><p>#{first}</p><p>#{second}</p></div></div>)).markdown.should_not include(first)
    end
  end

  it "leaves out a block whose heading names page furniture" do
    ["About the author", "Newsletter", "You may also like", "Related articles", "Customers also bought", "Keep reading"].each do |heading|
      page(%(<div class="box"><h4>#{heading}</h4><p>#{first}</p><p>#{second}</p></div>)).markdown.should_not include(first)
    end
  end

  it "leaves out a block whose paragraphs each sit in a card of their own" do
    reviews = [first, second].map { |text| %(<div class="card"><img src="/face.png" alt=""><p>#{text}</p><b>A customer</b></div>) }.join
    result = page(%(<div class="pane">#{reviews}</div>))

    result.markdown.should_not include(first)
    result.markdown.should_not include("A customer")
  end

  it "leaves out a block whose paragraphs are a small part of it" do
    filler = Array.new(12) { |index| "<span>Option #{index} of the settings panel shown above the text</span>" }.join(" ")
    result = page(%(<div class="panel"><div>#{filler}</div><p>#{first}</p><p>#{second}</p></div>))

    result.markdown.should_not include(first)
  end
end
