# frozen_string_literal: true

RSpec.describe "Inline items written side by side" do
  describe "links" do
    it "separates links to different pages" do
      convert('<p><a href="/tag/a">catering</a><a href="/tag/b">trends</a><a href="/tag/c">2024</a></p>')
        .should == "[catering](https://example.com/tag/a) [trends](https://example.com/tag/b) [2024](https://example.com/tag/c)"
    end

    it "separates the letters of an index and the numbers of a pager" do
      convert('<div><a href="/a">A</a><a href="/b">B</a><a href="/c">C</a></div>')
        .should == "[A](https://example.com/a) [B](https://example.com/b) [C](https://example.com/c)"
      convert('<div><a href="?page=2">2</a><a href="?page=3">3</a></div>', links: false).should == "2 3"
    end

    it "separates items that each hold one link" do
      convert('<p><span class="tag"><a href="/t/a">catering</a></span><span class="tag"><a href="/t/b">trends</a></span></p>')
        .should == "[catering](https://example.com/t/a) [trends](https://example.com/t/b)"
    end

    it "keeps a link split in two together" do
      convert('<p>Crispy <a href="/bacon">b</a><a href="/bacon">acon</a> bits</p>')
        .should == "Crispy [b](https://example.com/bacon)[acon](https://example.com/bacon) bits"
      convert('<div><a class="name" href="/people/1">Mc</a><a class="name" href="/people/1">Donald</a></div>', links: false).should == "McDonald"
    end

    it "keeps a wrapped link split in two together" do
      convert('<p><span class="t"><a href="/x">read</a></span><span class="t"><a href="/x">more</a></span></p>')
        .should == "[read](https://example.com/x)[more](https://example.com/x)"
    end

    it "keeps items that hold more than their one link together" do
      convert('<p><span class="t"><a href="/a">alpha</a><sup>2</sup></span><span class="t"><a href="/b">beta</a><sup>3</sup></span></p>', links: false)
        .should == "alpha²beta³"
      convert('<p><span class="t"><a href="/a">alpha</a><a href="/b"><img src="/i.png" alt="i"></a></span><span class="t"><a href="/c">beta</a></span></p>', links: false)
        .should == "alpha![i](https://example.com/i.png)beta"
      convert('<p><span class="t"><a href="/a">alpha</a> one</span><span class="t"><a href="/b">gamma</a> two</span></p>', links: false)
        .should == "alpha onegamma two"
    end

    it "keeps a small letter that a link splits off a word together" do
      convert('<div><a href="http://a.example/x">s</a><a href="https://b.example/y">implefastflexible.com</a></div>', links: false)
        .should == "simplefastflexible.com"
      convert('<div><a href="/wiki/kettle">kettle</a><a href="/wiki/plural">s</a></div>', links: false).should == "kettles"
    end

    it "separates the numbers of a pager from the words beside them" do
      pager = %w[Previous 1 2 3 Next].each_with_index.map { |label, page| %(<a href="?page=#{page}">#{label}</a>) }.join
      convert(%(<div class="pager">#{pager}</div>), links: false).should == "Previous 1 2 3 Next"
    end

    it "keeps links inside a sentence together" do
      convert('<p>One <a href="/wiki/kilo">kilo</a><a href="/wiki/metre">metre</a> away.</p>', links: false).should == "One kilometre away."
      convert('<p>Die <a href="/wiki/Donau">Donau</a><a href="/wiki/Dampfschiff">dampfschiff</a> legt ab.</p>', links: false)
        .should == "Die Donaudampfschiff legt ab."
      convert('<p>One <b><a href="/wiki/kilo">kilo</a><a href="/wiki/metre">metre</a></b> away.</p>', links: false).should == "One **kilometre** away."
      convert('<table><tr><th>Distance</th></tr><tr><td>One <a href="/wiki/kilo">kilo</a><a href="/wiki/metre">metre</a> away</td></tr></table>', links: false)
        .should include("| One kilometre away |")
    end

    it "keeps a word that may break between two links together" do
      convert('<div><a href="/a">super</a><wbr><a href="/b">cali</a></div>', links: false).should == "supercali"
      convert('<h2><a href="/a">super</a><wbr><a href="/b">cali</a></h2>', links: false).should == "## supercali"
      convert('<ul><li><a href="/a">super</a><wbr><a href="/b">cali</a></li></ul>', links: false).should == "- supercali"
    end

    it "adds nothing where the page has a space or punctuation" do
      convert('<p><a href="/a">one</a> <a href="/b">two</a>, <a href="/c">three</a><a href="/d">.</a></p>')
        .should == "[one](https://example.com/a) [two](https://example.com/b), [three](https://example.com/c)[.](https://example.com/d)"
    end

    it "keeps links together in scripts written without spaces" do
      convert('<p><a href="/zh/1">中国</a><a href="/zh/2">历史</a></p>')
        .should == "[中国](https://example.com/zh/1)[历史](https://example.com/zh/2)"
    end
  end

  describe "items of one class" do
    it "separates items that each start a word" do
      convert('<div><span class="meta">2026</span><span class="meta">1h 54m</span><span class="meta">R</span></div>')
        .should == "2026 1h 54m R"
      convert('<p><span class="badge">SOC 2 TYPE II</span><span class="badge">ISO 27001</span><span class="badge">GDPR</span></p>')
        .should == "SOC 2 TYPE II ISO 27001 GDPR"
    end

    it "separates them in headings, list items and table cells" do
      convert('<h2><span class="part">Part</span><span class="part">One</span></h2>').should == "## Part One"
      convert('<ul><li><span class="chip">News</span><span class="chip">Tech</span></li></ul>').should == "- News Tech"
      convert('<table><tr><th>Name</th><th>Tags</th></tr><tr><td>Kettle</td><td><span class="t">Steel</span><span class="t">Quiet</span></td></tr></table>')
        .should include("| Kettle | Steel Quiet |")
    end

    it "keeps items inside a sentence together" do
      convert('<p>Use <span class="hit">Java</span><span class="hit">Script</span> here</p>').should == "Use JavaScript here"
      convert('<h2>Use <span class="hit">Java</span><span class="hit">Script</span> here</h2>').should == "## Use JavaScript here"
      convert('<ul><li>Use <span class="hit">Java</span><span class="hit">Script</span> here</li></ul>').should == "- Use JavaScript here"
      convert('<p>Use <strong><span class="hit">Java</span><span class="hit">Script</span></strong> here</p>').should == "Use **JavaScript** here"
      convert("<p><span class=\"part\">Inter</span>\u200B<span class=\"part\">National</span></p>").should == "InterNational"
      convert("<h2><span class=\"part\">Inter</span>\u200B<span class=\"part\">National</span></h2>").should == "## InterNational"
      convert('<p><span class="run">In 20</span><span class="run">26 we shipped </span><span class="run">Power</span><span class="run">Point</span></p>')
        .should == "In 2026 we shipped PowerPoint"
    end

    it "keeps the groups of a number and a first letter with what follows" do
      convert('<div><span class="group">1</span><span class="group">000</span><span class="group">000</span></div>').should == "1000000"
      convert('<div><span class="part">555</span><span class="part">0100</span></div>').should == "5550100"
      convert('<div><span class="cap">T</span><span class="cap">HE QUICK</span></div>').should == "THE QUICK"
      convert('<div><span class="chem">CO</span><span class="chem">2</span></div>').should == "CO2"
    end

    it "leaves emphasis, marks and times as they are written" do
      convert('<div><mark class="hit">Java</mark><mark class="hit">Script</mark></div>').should == "JavaScript"
      convert('<div><em class="part">un</em><em class="part">Do</em></div>').should == "*un**Do*"
      convert('<div><time class="part">12</time><time class="part">34</time></div>').should == "1234"
    end

    it "keeps a word split across runs together" do
      convert('<p><span class="run">Opportunities for child</span><span class="run">ren and their method</span><span class="run">s</span></p>')
        .should == "Opportunities for children and their methods"
      convert('<p><span class="drop">The Co</span><span class="drop">rnell guide</span></p>').should == "The Cornell guide"
    end

    it "keeps letters and digits set one to an element together" do
      convert('<p><span class="char">G</span><span class="char">e</span><span class="char">t</span></p>').should == "Get"
      convert('<p><span class="digit">1</span><span class="digit">0</span><span class="digit">0</span> days</p>').should == "100 days"
      convert('<p><span class="char">O</span><span class="char">K</span></p>').should == "OK"
    end

    it "keeps an item and a link of one class together" do
      convert('<p><span class="tag">Kitchen</span><a class="tag" href="/reviews">Reviews</a></p>').should == "Kitchen[Reviews](https://example.com/reviews)"
    end

    it "keeps a sign or an opening bracket with what follows it" do
      convert('<div><span class="p">$</span><span class="p">19</span> <span class="q">(</span><span class="q">Draft</span></div>').should == "$19 (Draft"
    end

    it "keeps a digit with the word it begins" do
      convert('<div><span class="k">3</span><span class="k">D printing</span></div>').should == "3D printing"
    end

    it "separates items in a block of their own inside a block with words" do
      convert('<div class="box">Filed under <div class="tags"><span class="tag">Kitchen</span><span class="tag">Reviews</span></div></div>')
        .should == "Filed under\n\nKitchen Reviews"
    end

    it "separates items in a wrapper whose own text starts or ends with a blank" do
      convert('<div class="entry-tags"> <span class="meta-tags"> <a href="/tag/book/">book</a><a href="/tag/review/">review</a> </span></div>', links: false)
        .should == "book review"
      convert('<div class="facts"> <span class="row"> <span class="fact">2026</span><span class="fact">1h 54m</span><span class="fact">R</span> </span> </div>')
        .should == "2026 1h 54m R"
      convert("<p><small>\n<a href=\"/contact\">Contact Us</a><a href=\"/faq\">FAQ</a></small></p>", links: false).should == "Contact Us FAQ"
    end

    it "keeps such a wrapper's items together when words stand beside it" do
      convert('<p><span class="w"> <a href="/tag/book/">book</a><a href="/tag/review/">review</a> </span> are the tags of this post</p>', links: false)
        .should == "bookreview are the tags of this post"
    end

    it "reads thousands of cards of items in one grid in time linear in their number" do
      cards = Array.new(4000) { |index| %(<a class="card" href="/film/#{index}"><span class="fact">Film</span><span class="fact">2026</span><span class="fact">R</span></a>) }.join
      started = Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID)
      markdown = convert(%(<div class="grid">#{cards}</div>), links: false)

      (Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID) - started).should < 3
      markdown.should start_with("Film 2026 R Film 2026 R")
    end

    it "separates items beside emphasis that ends in a space" do
      convert('<p><b><a href="/a">Alpha </a></b><span class="t">One</span><span class="t">Two</span></p>')
        .should == "**[Alpha](https://example.com/a)** One Two"
    end

    it "keeps items of different classes or without a class together" do
      convert('<p><span class="thin">You</span><span class="bold">Tube</span></p>').should == "YouTube"
      convert("<p><span>Java</span><span>Script</span></p>").should == "JavaScript"
      convert("<p>H<sub>2</sub>O and 10<sup>th</sup></p>").should == "H₂O and 10th"
    end

    it "adds nothing where the page has a space" do
      convert('<p><span class="meta">2026</span> <span class="meta">1h 54m</span></p>').should == "2026 1h 54m"
      convert('<p><span class="meta">2026 </span><span class="meta">Drama</span></p>').should == "2026 Drama"
    end

    it "separates thousands of items in time linear in their number" do
      chips = Array.new(20_000) { |index| %(<span class="chip">Tag#{index}</span>) }.join
      started = Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID)
      markdown = convert("<p>#{chips}</p>")

      (Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID) - started).should < 3
      markdown.should start_with("Tag0 Tag1 Tag2")
      markdown.should end_with("Tag19998 Tag19999")
    end

    it "leaves code as it is written" do
      convert('<pre><code><span class="n">foo</span><span class="n">Bar</span>(<span class="n">a</span><span class="n">B</span>)</code></pre>')
        .should == "```\nfooBar(aB)\n```"
      convert('<p>Call <code><span class="n">foo</span><span class="n">Bar</span></code> first</p>').should == "Call `fooBar` first"
    end
  end
end
