# frozen_string_literal: true

RSpec.describe "Inline items written side by side" do
  describe "links" do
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

    it "keeps links inside a sentence together" do
      convert('<p><a href="/one">One </a><a href="/kilo">kilo</a><a href="/metre">metre</a><a href="/end"> away.</a></p>', links: false).should == "One kilometre away."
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
    it "preserves numbers split across formatting runs" do
      convert('<p><span class="run">web:80</span><span class="run" style="color:red">80</span>;</p>').should == "web:8080;"
      convert('<p><span class="run">20</span><span class="run">24-12-01</span></p>').should == "2024-12-01"
      convert('<p><span class="run">research9</span><span class="run">12&amp;dev@example.org</span></p>').should == "research912&dev@example.org"
    end

    it "keeps the highlighted parts of a link label together" do
      convert('<a href="/JavaScript"><span class="hit">Java</span><span class="hit">Script</span></a>').should == "[JavaScript](https://example.com/JavaScript)"
      convert('<span class="tag"><a href="/a">Mc</a></span><span class="tag"><a href="/a">Donald</a></span>', links: false).should == "McDonald"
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

    it "keeps such a wrapper's items together when words stand beside it" do
      convert('<p><span class="w"> <a href="/tag/book/">book</a><a href="/tag/review/">review</a> </span> are the tags of this post</p>', links: false)
        .should == "bookreview are the tags of this post"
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

    it "leaves code as it is written" do
      convert('<pre><code><span class="n">foo</span><span class="n">Bar</span>(<span class="n">a</span><span class="n">B</span>)</code></pre>')
        .should == "```\nfooBar(aB)\n```"
      convert('<p>Call <code><span class="n">foo</span><span class="n">Bar</span></code> first</p>').should == "Call `fooBar` first"
    end
  end
end
