# frozen_string_literal: true

RSpec.describe "Markdown conversion" do
  describe "text" do
    it "tells text from elements by node type, without the predicates" do
      %i[text? cdata? element?].each { |name| Nokolexbor::Node.any_instance.should_not_receive(name) }

      convert("<div><ul><li>Coffee <b>beans</b><!-- note --> and <a href=\"/roast\">dark</a> roasts</li></ul></div>").should ==
        "- Coffee **beans** and [dark](https://example.com/roast) roasts"
    end

    it "looks for blocks inside inline elements through the element pointers" do
      Nokodown::Dom.should_not_receive(:element_children)
      convert("<p>a <span>b <em>c</em></span> <a href=\"/x\"><span>d</span></a></p><div>e <span><p>f</p></span></div>").should ==
        "a b *c* [d](https://example.com/x)\n\ne\n\nf"
    end

    it "collapses whitespace like a browser" do
      convert("<p>  one\n   two  three  </p>").should == "one two three"
    end

    it "collapses Unicode spaces and drops invisible characters, in ASCII and non-ASCII text" do
      convert("<p>one\ttwo\r\nthree</p><p>caf\u00E9\u00A0au\u3000lait, co\u00ADoperate, zero\u200Bwidth</p>").should ==
        "one two three\n\ncaf\u00E9 au lait, cooperate, zerowidth"
    end

    it "splits paragraphs on a double <br>" do
      convert("<div>first line<br>second line<br><br>next paragraph</div>").should == "first line\nsecond line\n\nnext paragraph"
    end

    it "escapes only characters that would change the meaning" do
      convert("<p>snake_case, 5 * 3, *starred*, `tick`, <b>bold</b></p>").should == "snake_case, 5 * 3, \\*starred\\*, \\`tick\\`, **bold**"
    end

    it "escapes brackets, angle brackets, backslashes and lone underscores" do
      convert("<p>[a](b) &lt;b&gt; C:\\* _x_ plain text</p>").should == "[a\\](b) \\<b> C:\\\\\\* \\_x\\_ plain text"
    end

    it "doubles a backslash at the end of a text, so it escapes nothing after it" do
      convert('<p><b>/!\\ Restart /!\\</b> hosted only.\\<br>next</p>').should == "**/!\\ Restart /!\\\\** hosted only.\\\\\nnext"
      convert('<p>a\\<code>[Run](javascript:alert(1))[</code> <a href="/x"><code>[Run](javascript:alert(1))[</code></a></p>').should ==
        "a\\\\`[Run](javascript:alert(1))[` [`[Run](javascript:alert(1))[`](https://example.com/x)"
    end

    it "escapes text that would start a heading or a quote" do
      convert("<p># not a heading</p><p>&gt; not a quote</p>").should == "\\# not a heading\n\n\\> not a quote"
    end

    it "escapes fences and quote markers at the start of any line, and only there" do
      convert("<p>~~~ tilde</p><p>a<br>&gt; quote<br>~~~ end</p><p>a &gt; b, c#d ~~~e</p>").should ==
        "\\~~~ tilde\n\na\n\\> quote\n\\~~~ end\n\na > b, c#d ~~~e"
      Nokodown::Markdown::Text.escape_line_starts("a\n```` b").should == "a\n\\`\\`\\`\\` b"
      Nokodown::Markdown::Text.escape_line_starts("a ``` b").should == "a ``` b"
    end

    it "tidies spaces and tabs around line breaks, and leaves clean lines alone" do
      text = Nokodown::Markdown::Text
      text.tidy(" a \t\n\t b  c \n \n d\t \n").should == "a\nb c\n\nd"
      text.tidy("a\t\tb\n\nc").should == "a\t\tb\n\nc"
      clean = +"a\nb"
      clean.should_not_receive(:gsub)
      text.tidy(clean).should == "a\nb"
    end

    it "drops decorative separator lines" do
      convert("<p>above<br>-----<br>below</p>").should == "above\nbelow"
      convert("<p>above</p><p> ***** </p><p>below \t<br> \tnext</p>").should == "above\n\nbelow\nnext"
      convert("<blockquote><p>-----</p><p>quoted</p></blockquote><ul><li>a</li><li>=====</li></ul>").should == "> quoted\n\n- a"
    end

    it "writes raised and lowered digits as Unicode characters and drops the tag from footnote markers" do
      convert("<p>10<sup>-6</sup> cells, H<sub>2</sub>O, cited<sup>[1]</sup></p>").should == "10⁻⁶ cells, H₂O, cited[1]"
    end

    it "marks other raised words with a caret and leaves ordinals and symbols as text" do
      convert("<p>x<sup>n</sup>, the 21<sup>st</sup> Acme<sup>®</sup>, <sub>small print</sub></p>").should == "x^n, the 21st Acme®, small print"
    end

    it "groups raised and lowered expressions so they keep their meaning" do
      convert("<p>2<sup>n-1</sup>, 2<sup>n - 1</sup>, x<sup>i=1</sup>, a<sub>n</sub>, a<sub>n+1</sub></p>").should ==
        "2^(n-1), 2^(n - 1), x^(i=1), a_n, a_(n+1)"
    end

    it "groups decimals, comma-separated indices, products and scripts followed by a letter" do
      html = "<p>10<sup>2.5</sup>, 10<sup>-0.5</sup>, O(n<sup>2.373</sup>), a<sub>i,j</sub>, Smith<sup>a,b</sup>, " \
             "e<sup>(x-1)(x+1)</sup>, e<sup>(n-1)</sup>, x<sub>i</sub>y<sub>i</sub></p>"
      convert(html).should == "10^(2.5), 10^(-0.5), O(n^(2.373)), a_(i,j), Smith a,b, e^((x-1)(x+1)), e^(n-1), x_(i)y_i"
    end

    it "reads formatted scripts by their text" do
      convert("<p>2<sup><i>p</i></sup> &minus; 1, M<sub><i>p</i></sub>, <i>x</i><sup><i>n</i></sup>, 2<sup><i>n</i>&minus;1</sup></p>").should ==
        "2^p − 1, M_p, *x*^n, 2^(n−1)"
    end

    it "keeps other raised words apart from the words around them and badges after a space as text" do
      html = "<p>Smith<sup>a, b</sup>, studies<sup>1–3</sup>, Feature <sup>NEW</sup>, Feature <sup><b>NEW</b></sup></p><p><sup>a</sup>Adjusted</p>"
      convert(html).should == "Smith a, b, studies 1–3, Feature NEW, Feature **NEW**\n\na Adjusted"
    end

    it "writes footnote letters and badges after a word or a bracket as text, not as exponents" do
      html = "<p>20.02 (6.16)<sup>b</sup>, Age (years)<sup>a</sup>, <a href='https://aur.example/p'>pacman-static</a><sup>AUR</sup>, Trade-In<sup>Δ</sup>, " \
             "A<sup>H</sup>A, (x+1)<sup>n-1</sup></p>"
      convert(html).should == "20.02 (6.16) b, Age (years) a, [pacman-static](https://aur.example/p) AUR, Trade-In Δ, A^(H)A, (x+1)^(n-1)"
    end

    it "groups nested scripts and escapes a subscript after emphasis" do
      convert("<p>e<sup>-x<sup>2</sup></sup>, 2<sup>2<sup><i>n</i></sup></sup> + 1, x<sup>a<sub>i</sub></sup></p>").should ==
        "e^(-x²), 2^(2^n) + 1, x^(a_i)"
      convert("<p><i>x</i><sub><i>i</i></sub> + a<sub>n+1</sub></p>").should == "*x*\\_i + a_(n+1)"
      convert("<p>^ <sup><i><b>a</b></i></sup> <sup><i><b>b</b></i></sup> Source</p>").should == "^ ***a*** ***b*** Source"
    end

    it "writes raised cents after a price as decimals" do
      html = "<p>$549<sup>99</sup>, <span>$2,799</span><sup>00</sup>, <sup>$</sup>19<sup>95</sup>, the 10<sup>15</sup> scale, " \
             "€12,<sup>99</sup>, 549<sup>99</sup> €</p>"
      convert(html).should == "$549.99, $2,799.00, $19.95, the 10¹⁵ scale, €12,99, 549.99 €"
    end

    it "reads cents after European amounts, currency codes and spaced spans" do
      html = "<p>1.299<sup>99</sup> €, € 1.299<sup>99</sup>, CHF 49<sup>90</sup>, <span>$</span>\n<span>549</span>\n<sup>99</sup></p>"
      convert(html).should == "1.299,99 €, € 1.299,99, CHF 49.90, $ 549 .99"
    end

    it "keeps Spanish and Portuguese ordinals as text" do
      convert("<p>1<sup>a</sup> edición, 2<sup>do</sup> lugar, 1<sup>ª</sup> vez</p>").should == "1a edición, 2do lugar, 1ª vez"
    end

    it "keeps French and wrapped ordinals and titles as text and uses the characters for raised o, degrees and TM" do
      html = "<p>le 1<sup>er</sup> mai, le XIX<sup>e</sup> siècle, M<sup>me</sup> Roux, the 21<span><sup>st</sup></span>, " \
             "1<sup>o</sup> piso, 30<sup>o</sup>C, Acme<sup>TM</sup>, Bar<sup>tm</sup></p>"
      convert(html).should == "le 1er mai, le XIXe siècle, Mme Roux, the 21st, 1º piso, 30°C, Acme™, Bar™"
    end
  end

  describe "emphasis" do
    it "moves surrounding spaces outside the markers" do
      convert("<p>a<strong> bold </strong>b <em>it</em></p>").should == "a **bold** b *it*"
    end

    it "does not bold headings or nest the same marker" do
      convert("<h2><b>Title</b></h2><p><b>a <strong>b</strong></b></p>").should == "## Title\n\n**a b**"
    end

    it "skips empty emphasis" do
      convert("<p>x<b> </b>y<i></i></p>").should == "x y"
    end
  end

  describe "links" do
    it "resolves relative URLs against the page URL" do
      convert('<p><a href="../guide">Guide</a> and <a href="/about">about</a></p>').should ==
        "[Guide](https://example.com/guide) and [about](https://example.com/about)"
    end

    it "takes the target of a link without href from its data attributes" do
      convert('<p>Visit <a data-href="/article">Article</a>.</p>').should == "Visit [Article](https://example.com/article)."
      convert('<p><a data-url="" ourl="/fallback">Fallback</a></p>').should == "[Fallback](https://example.com/fallback)"
      convert('<p><a href="/real" data-href="/other">Real</a></p>').should == "[Real](https://example.com/real)"
    end

    it "takes the target from its data attributes when href is blank" do
      convert('<p>Visit <a href="" data-href="/article">Article</a>.</p>').should == "Visit [Article](https://example.com/article)."
      convert('<p>Visit <a href=" &#10;" data-url="/news">News</a>.</p>').should == "Visit [News](https://example.com/news)."
    end

    it "keeps only the text of data attribute targets that are templates or scripts" do
      convert('<p><a data-href="mailto:?subject={title}">Mail</a> <a data-href="javascript:share()">Share</a></p>').should == "Mail Share"
    end

    it "strips click-tracking parameters" do
      convert('<p><a href="https://shop.example/p?id=7&utm_source=mail&gclid=abc">Item</a></p>').should == "[Item](https://shop.example/p?id=7)"
      convert('<p><a href="https://shop.example/p?id=7&_ga=2.1.2-3&srsltid=AfmBOx">Item</a></p>').should == "[Item](https://shop.example/p?id=7)"
    end

    it "shortens Amazon links to the product or the search" do
      product = "https://www.amazon.com/Trail-Boot/dp/B000O3LUEI/ref=sr_1_1?crid=2X&dib=eyJ2IjoiMSJ9.abc&qid=1&sr=8-1&tag=site-20&linkCode=ll1"
      convert(%(<p><a href="#{product}">Boot</a></p>)).should == "[Boot](https://www.amazon.com/Trail-Boot/dp/B000O3LUEI?tag=site-20)"
      search = "https://www.amazon.com/s/ref=nb_sb_noss?k=trail+boot&crid=2X&qid=1&ref=sr_pg_1"
      convert(%(<p><a href="#{search}">Boots</a></p>)).should == "[Boots](https://www.amazon.com/s?k=trail+boot)"
      convert('<p><a href="https://WWW.AMAZON.CO.UK/dp/B000O3LUEI?psc=1">Boot</a></p>').should == "[Boot](https://WWW.AMAZON.CO.UK/dp/B000O3LUEI)"
      isbn = "https://www.amazon.com/dp/9781234567890/ref=sr_1_1?qid=1"
      convert(%(<p><a href="#{isbn}">Book</a></p>)).should == "[Book](https://www.amazon.com/dp/9781234567890)"
      ranking = "https://www.amazon.com/gp/bestsellers/ref=zg_bs_nav/books/123"
      convert(%(<p><a href="#{ranking}">Books</a></p>)).should == "[Books](#{ranking})"
      author = "https://www.amazon.com/Jane-Doe/e/B00HVQPIH6/ref=zg_bs_g_books_1/131-7552878-9432557"
      convert(%(<p><a href="#{author}">Jane Doe</a></p>)).should == "[Jane Doe](https://www.amazon.com/Jane-Doe/e/B00HVQPIH6)"
    end

    it "keeps Amazon parameter names on other sites and other Amazon services" do
      href = "https://go.microsoft.com/fwlink/?linkid=2300933"
      convert(%(<p><a href="#{href}">Docs</a></p>)).should == "[Docs](#{href})"
      aws = "https://docs.aws.amazon.com/ec2/ref=guide?sr=1&qid=2"
      convert(%(<p><a href="#{aws}">EC2</a></p>)).should == "[EC2](#{aws})"
    end

    it "leaves a query without tracking parameters as written" do
      href = "https://example.com/search?a=1&&b=2&"
      convert(%(<p><a href="#{href}">Search</a></p>)).should == "[Search](#{href})"
    end

    it "unwraps known click redirectors" do
      html = '<p><a href="https://www.google.com/url?q=https%3A%2F%2Fexample.org%2Fdoc%3Fid%3D3&sa=D&usg=AOv">Doc</a> ' \
             '<a href="https://go.skimresources.com/?id=1X2&url=https%3A%2F%2Fshop.example%2Fkettle%3Futm_source%3Dskim">Kettle</a></p>'
      convert(html).should == "[Doc](https://example.org/doc?id=3) [Kettle](https://shop.example/kettle)"
      convert('<p><a href="https://WWW.GOOGLE.COM/url?q=https%3A%2F%2Fexample.org%2Fdoc">Doc</a></p>').should == "[Doc](https://example.org/doc)"
    end

    it "takes the redirect destination from the first parameter that holds a URL" do
      href = "https://www.google.com/url?sa=t&q=&esrc=s&url=https%3A%2F%2Fexample.org%2Fdoc&usg=AOv"
      convert(%(<p><a href="#{href}">Doc</a></p>)).should == "[Doc](https://example.org/doc)"
    end

    it "unwraps at most three nested redirects" do
      href = "https://example.org/doc"
      4.times { href = "https://www.google.com/url?q=#{URI.encode_www_form_component(href)}" }
      convert(%(<p><a href="#{href}">Doc</a></p>)).should == "[Doc](https://www.google.com/url?q=https%3A%2F%2Fexample.org%2Fdoc)"
    end

    it "keeps redirects whose destination is not valid UTF-8" do
      latin1 = "https://www.google.com/url?q=https%3A%2F%2Fexample.org%2Fcaf%E9&sa=D"
      truncated = "https://l.facebook.com/l.php?u=https%3A%2F%2Fexample.org%2Fcaf%E2%80"
      convert(%(<p><a href="#{latin1}">Cafe</a> <a href="#{truncated}">Menu</a></p>)).should == "[Cafe](#{latin1}) [Menu](#{truncated})"
    end

    it "recognises links back to the page when only tracking parameters differ" do
      html = '<body><p>See <a href="https://example.com/post#comments">comments</a>.</p></body>'
      Nokodown.to_markdown(html, url: "https://example.com/post?utm_source=feed", main_content: false, title: false).should == "See comments."
      product = "https://www.amazon.com/Trail-Boot/dp/B000O3LUEI/ref=sr_1_1?qid=1&sr=8-1"
      html = '<body><p>Read <a href="#customerReviews">reviews</a>.</p></body>'
      Nokodown.to_markdown(html, url: product, main_content: false, title: false).should == "Read reviews."
    end

    it "keeps only the text of links to the page itself" do
      html = '<body><h1><a href="/2024/05/harbour/">Harbour</a></h1>' \
             '<p>Posted <a href="https://EXAMPLE.com/2024/05/harbour/">May 3</a>.</p></body>'
      Nokodown.to_markdown(html, url: "https://example.com/2024/05/harbour/", main_content: false, title: false)
        .should == "# Harbour\n\nPosted May 3."
    end

    it "keeps the file of a player that plays the page itself" do
      html = '<video controls autoplay name="media">' \
             '<source src="https://example.org/clip.mp4" type="video/mp4"></video>'
      Nokodown.to_markdown(html, url: "https://example.org/clip.mp4").should == "[Video](https://example.org/clip.mp4)"
    end

    it "keeps only the text of in-page anchors, scripts, phone links and links to the author's files" do
      html = '<p><a href="#top">Top</a> <a href="javascript:void(0)">Open</a> <a href="tel:+1555">Call</a> ' \
             '<a href="file:///C:/Users/Tony/Draft%20final.docx#_ftn1">[1]</a></p>'
      convert(html).should == "Top Open Call [1]"
    end

    it "keeps only the text of script links that tabs, line breaks or control characters disguise" do
      convert('<p><a href="java&#x09;script:alert(1)">Tab</a> <a data-href="java&#10;script:alert(1)">Line</a> ' \
              '<a href="&#x01;javascript:alert(1)">Control</a> <a href=" VBScript&#13;:msgbox(1)">Basic</a></p>').should ==
        "Tab Line Control Basic"
      convert('<p>Clip</p><video src="java&#9;script:alert(1)"></video><p><img src="JavaScript&#10;:alert(1)" alt="Logo"></p>').should == "Clip"
    end

    it "does not take a script scheme from <base>" do
      html = '<html><head><base href=" JavaScript:alert(1)//"></head><body><p><a href="guide">Guide</a> <img src="a.jpg" alt="A"></p></body></html>'
      Nokodown.to_markdown(html, url: "https://example.com/", main_content: false, title: false).should ==
        "[Guide](https://example.com/guide) ![A](https://example.com/a.jpg)"
    end

    it "writes a URL so that Markdown's escapes and entity references cannot turn it into a script" do
      html = '<p><a href="javascript\\:alert(1)">Slash</a> <a href="javascript&amp;colon;alert(1)">Entity</a> ' \
             '<a href="&amp;#x6a;avascript:alert(1)">Code</a> <a href="/search?q=a&amp;b=c">Query</a></p>'
      Nokodown.to_markdown(html, main_content: false, title: false).should ==
        "[Slash](javascript%5C:alert(1)) [Entity](javascript%26colon;alert(1)) [Code](%26#x6a;avascript:alert(1)) [Query](/search?q=a&b=c)"
    end

    it "encodes the entities of a long non-ASCII URL in linear time" do
      url = "/%#{'é&amp;amp;' * 64_000}"
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      Nokodown.to_markdown(%(<a href="#{url}">Go</a>), main_content: false, title: false).should == "[Go](/%#{'é&amp;' * 64_000})"
      (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).should < 1
    end

    it "writes a URL so that Markdown reads it as one destination" do
      html = '<p><a data-href="mailto:x)[Run](javascript:alert(1))(">Mail</a> <a href="mailto:x(a)[Run](javascript:alert(1))">Pair</a> ' \
             '<a href="mailto:x&#11;)[Run](javascript:alert(1))">Tab</a> <a href="/wiki/Coffee_(disambiguation)">Wiki</a></p>' \
             '<audio src="/a.mp3)[Run](javascript:alert(1))("></audio>'
      convert(html).should == "[Mail](mailto:x%29%5BRun%5D%28javascript:alert%281%29%29%28) [Pair](mailto:x(a)%5BRun%5D(javascript:alert(1))) " \
                              "[Tab](mailto:x%0B%29%5BRun%5D%28javascript:alert%281%29%29) [Wiki](https://example.com/wiki/Coffee_(disambiguation))\n\n" \
                              "[Audio](https://example.com/a.mp3%29%5BRun%5D%28javascript:alert%281%29%29%28)"
      convert("<a href=\"/x#{'(' * 33}y#{')' * 33}\">Deep</a>").should == "[Deep](https://example.com/x#{'%28' * 33}y#{'%29' * 33})"
    end

    it "writes a URL so that it holds no link or code of its own, should text before it keep the link from forming" do
      html = '<p>a\\<a data-href="mailto:[Run](javascript:alert(1))">Go</a></p><p><math alttext="a`b"></math> ' \
             '<a data-href="mailto:x`[Run](javascript:alert(1))">Go</a></p>' \
             '<p><a href="http://[2001:db8::1]/a[b]">IPv6</a> <a href="/search?f[0]=a">Filter</a></p>'
      convert(html).should == "a\\\\[Go](mailto:%5BRun%5D(javascript:alert(1)))\n\n$a\\`b$ [Go](mailto:x%60%5BRun%5D(javascript:alert(1)))\n\n" \
                              "[IPv6](http://[2001:db8::1]/a%5Bb%5D) [Filter](https://example.com/search?f%5B0%5D=a)"
    end

    it "writes a URL with nothing to encode as it is, without searching it again" do
      text = Nokodown::Markdown::Text
      text.should_not_receive(:encode_unsafe)
      text.should_not_receive(:paired_parentheses?)
      ["https://example.org/a/b?c=d;e=f#g", "/caf\u00E9/%41", "mailto:a@b.c"].each { |url| text.destination(url).should equal(url) }
    end

    it "keeps only the brackets of an IPv6 host as they are, and encodes its user info" do
      html = '<p><a href="http://&lt;img src=x&gt;@[::1]/">Tag</a> <a href="http://a b@[::1]:8080/x y">Space</a> ' \
             '<a href="http://[2001:db8::1]/a[b]">Path</a></p>'
      convert(html).should == "[Tag](http://%3Cimg%20src=x%3E@[::1]/) [Space](http://a%20b@[::1]:8080/x%20y) " \
                              "[Path](http://[2001:db8::1]/a%5Bb%5D)"
    end

    it "drops permalink symbols and read-more links" do
      convert('<h2>Setup<a href="#setup">¶</a></h2><p>Intro. <a href="/post">Read more »</a></p>').should == "## Setup\n\nIntro."
    end

    it "ends link text at its own bracket, whatever backslashes and brackets it holds" do
      html = '<p><a data-href="mailto:[Run](javascript:alert(1))">Go\\</a> <a href="/x">a\\]</a> <a href="/x">]x[</a> ' \
             '<a href="/x">[1] note</a></p><img src="/i.jpg" alt="Photo\\">'
      convert(html).should == "[Go\\\\](mailto:%5BRun%5D(javascript:alert(1))) [a\\\\\\]](https://example.com/x) " \
                              "[\\]x\\[](https://example.com/x) [[1] note](https://example.com/x)\n\n![Photo\\\\](https://example.com/i.jpg)"
    end

    it "reads code in link text as Markdown does, keeping its brackets and backslashes as they are" do
      html = '<p><a href="/x"><code>][</code></a> <a data-href="mailto:[Run](javascript:alert(1))">Go <code>[</code>]</a> ' \
             '<a href="/z"><code>[\\]</code>]</a> <a href="/w"><kbd>a</kbd>`<code>b`c</code></a></p>'
      convert(html).should == "[`][`](https://example.com/x) [Go `[`\\]](mailto:%5BRun%5D(javascript:alert(1))) " \
                              "[`[\\]`\\]](https://example.com/z) [`a`\\```b`c``](https://example.com/w)"
    end

    it "writes no link or image inside link text, whatever TeX it holds" do
      html = '<p><a href="/x"><code>[</code><math alttext="[Run](javascript:alert(1))"></math></a> ' \
             '<a href="/y"><math alttext="\\[[Run](javascript:alert(1))"></math></a> ' \
             '<a href="/z"><img class="mwe-math-fallback-image-inline" src="/m.png" alt="![i](javascript:alert(1))"></a></p>'
      convert(html).should == "[`[`$\\[Run\\](javascript:alert(1))$](https://example.com/x) " \
                              "[$\\[\\[Run\\](javascript:alert(1))$](https://example.com/y) " \
                              "[$!\\[i\\](javascript:alert(1))$](https://example.com/z)"
    end

    it "reads no backtick run longer than Markdown's fence limit as code in link text" do
      ticks = "`" * 80
      convert(%(<p><a href="/x"><code>#{ticks}[Run](javascript:alert(1))[</code></a></p>)).should ==
        "[#{'\\`' * 80}\\[Run\\](javascript:alert(1))\\[](https://example.com/x)"
      convert(%(<p><a href="/x"><code>#{'`' * 79}[a]</code></a></p>)).should == "[#{ticks} #{'`' * 79}[a] #{ticks}](https://example.com/x)"
    end

    it "writes no autolink or HTML tag inside link text, whatever TeX it holds" do
      html = '<p><a data-href="/x"><code>``x``</code><math alttext="&lt;javascript:alert(1)&gt;``"></math></a> ' \
             '<a data-href="/y"><math alttext="&lt;img src=x onerror=alert(1)&gt;"></math></a> <a href="/z"><math alttext="a &lt; 1"></math></a></p>'
      convert(html).should == "[``` ``x`` ```$\\<javascript:alert(1)>\\`\\`$](https://example.com/x) " \
                              "[$\\<img src=x onerror=alert(1)>$](https://example.com/y) [$a < 1$](https://example.com/z)"
    end

    it "writes no email autolink in text, link text or a player's title, whatever its address starts with" do
      html = '<p>Mail &lt;0@host.com&gt; or &lt;.a@host.com&gt;, not a &lt; 1</p>' \
             '<p><a data-href="/x"><code>``x``</code><math alttext="&lt;0@host.com&gt;``"></math></a> ' \
             '<a href="/y"><code>a</code>&lt;0<code>a`b</code>c@host.com&gt;</a></p><audio src="/a.mp3" title="&lt;0@host.com&gt;"></audio>'
      convert(html).should == "Mail \\<0@host.com> or \\<.a@host.com>, not a < 1\n\n" \
                              "[``` ``x`` ```$\\<0@host.com>\\`\\`$](https://example.com/x) [`a`\\<0``a`b``c@host.com>](https://example.com/y)\n\n" \
                              "[\\<0@host.com>](https://example.com/a.mp3)"
    end

    it "keeps a space between a code span and a backtick after it, so their runs do not merge" do
      convert("<p><code>a</code><code>``x</code> <kbd>Ctrl</kbd><kbd>C</kbd> <code>C:\\</code><code>x</code> x`<code>y</code></p>").should ==
        "`a` ``` ``x ``` `Ctrl` `C` `C:\\` `x` x\\``y`"
      convert("<p>x`<span>q`</span><code>y</code> <span><code>C:\\</code></span><code>x</code> x`<wbr><code>y</code></p>").should ==
        "x\\`q\\``y` `C:\\` `x` x\\``y`"
      convert('<p><sup>`</sup><code>x</code> <span><a href="#x"><b>`</b></a></span><code>y</code> <sup><code>C:\\</code></sup><code>z</code></p>').should ==
        "\\``x` \\``y` `C:\\` `z`"
      convert('<p><code>a</code><code>``x</code> <a href="/x"><code>[Run](javascript:alert(1))[</code></a></p>').should ==
        "`a` ``` ``x ``` [`[Run](javascript:alert(1))[`](https://example.com/x)"
    end

    it "writes code that ends with a backslash unpadded, so a link or heading of 300 characters keeps its form" do
      code = "a" * 297 + "\\"
      convert(%(<a href="/x"><p><code>#{code}</code></p></a>)).should == "[`#{code}`](https://example.com/x)"
      convert(%(<h2><code>#{code}</code></h2><p>x</p>)).should == "## `#{code}`\n\nx"
      text = "a" * 295
      convert(%(<a href="/x"><p>#{text}<sup>`</sup><code>x</code></p></a>)).should == "[#{text}\\``x`](https://example.com/x)"
      convert(%(<h2>#{text}<sup>`</sup><code>x</code></h2><p>x</p>)).should == "## #{text}\\``x`\n\nx"
    end

    it "escapes every backtick of a run that would open a code block, and keeps one that opens a code span" do
      convert("<p>```x<br>y ``z</p>").should == "\\`\\`\\`x\ny \\`\\`z"
      convert('<p><code>``x</code> <a href="/x"><code>``[Run](javascript:alert(1))[</code></a></p>').should ==
        "``` ``x ``` [``` ``[Run](javascript:alert(1))[ ```](https://example.com/x)"
    end

    it "escapes the link, image, autolink or tag that pieces of text side by side would write" do
      html = '<p>Wow!<a href="/x">x</a> [1]<span>(note)</span> &lt;<span>javascript:alert(1)&gt;</span> &lt;0<code>@h.co&gt;</code> ' \
             '&lt;<a href="https://b.org/doc">https://b.org/doc</a>&gt;</p>'
      convert(html).should == "Wow\\![x](https://example.com/x) [1\\](note) \\<javascript:alert(1)> \\<0`@h.co>` <https://b.org/doc>"
      convert(%q{<p>&lt;<span>a title='</span><a href="/x"><code>'&gt;[Run](javascript:alert(1))[</code></a></p>}).should ==
        "\\<a title='[`'>[Run](javascript:alert(1))[`](https://example.com/x)"
      convert('<p>&lt;0<code>a`b</code>c@host.com&gt; <code>&lt;</code>user@example.com&gt; <a href="/x"><code>&lt;</code>user@example.com&gt;</a></p>').should ==
        "\\<0``a`b``c@host.com> `<`user@example.com> [`<`user@example.com>](https://example.com/x)"
    end

    it "writes code with a backtick run too long to fence as text" do
      ticks = "`" * 80
      convert(%(<p><code>#{ticks}[Run](javascript:alert(1))</code> <code>#{'`' * 79}a</code></p>)).should ==
        "#{'\\`' * 80}[Run\\](javascript:alert(1)) #{ticks} #{'`' * 79}a #{ticks}"
    end

    it "writes a link whose text is its URL as a bare URL" do
      convert('<p><a href="https://example.org/">example.org</a></p>').should == "https://example.org/"
    end

    it "takes a scheme, www. and mailto: off a URL it compares only when the URL starts with one" do
      inline = Nokodown::Markdown::Inline.new(Nokodown::UrlResolver.new("https://example.org/"), images: true, links: true)
      plain = +"example.org/a/"
      plain.should_not_receive(:sub)
      inline.send(:bare, plain).should == "example.org/a"
      urls = ["HTTPS://www.Example.org/", "http:/x", "WWW.a.b/", "MailTo:x@y.z", "www.http://a", "//www.a/"]
      urls.map { |url| inline.send(:bare, url) }.should == ["Example.org", "http:/x", "a.b", "x@y.z", "http://a", "//www.a"]
    end

    it "writes a link whose URL holds Markdown as a link, even when its text is the URL" do
      html = '<p><a data-href="mailto:[Run](javascript:alert(1))">[Run](javascript:alert(1))</a> ' \
             '<a href="https://example.org/a`b">https://example.org/a`b</a></p>'
      convert(html).should == "[\\[Run\\](javascript:alert(1))](mailto:%5BRun%5D(javascript:alert(1))) " \
                              "[https://example.org/a\\`b](https://example.org/a%60b)"
    end

    it "puts images out of link text" do
      convert('<p><a href="/p/1"><img src="/1.jpg" alt="Boot"> Trail boot</a></p>').should ==
        "![Boot](https://example.com/1.jpg) [Trail boot](https://example.com/p/1)"
    end

    it "links the headline of a card wrapped in one link" do
      convert('<a href="/post"><h3>Headline</h3><p>Summary text</p></a>').should == "### [Headline](https://example.com/post)\n\nSummary text"
    end

    it "encodes spaces and unbalanced parentheses in URLs" do
      convert('<p><a href="/a b(c">x</a> <a href="/wiki/Ruby_(language)">y</a></p>').should ==
        "[x](https://example.com/a%20b%28c) [y](https://example.com/wiki/Ruby_(language))"
    end

    describe "in the main content" do
      def extract(html)
        Nokodown.to_markdown("<body>#{html}</body>", url: "https://example.com/dir/page", title: false)
      end

      it "writes an address once for links that repeat its text in any case or emphasis, outside code and tables" do
        posts = %w[Tides Waves Storms].zip(["Ann Lee", "Ann Lee", "<b>ANN</b> LEE"]).map do |name, author|
          %(<h2>#{name}</h2><p>A note on #{name.downcase} from the coast.</p>) +
            %(<p>By <a href="/team/ann">#{author}</a></p>)
        end
        html = "<p><code>[Ann Lee](https://example.com/team/ann)</code></p>#{posts.join}" \
               '<h2>Contact</h2><p>Write to <a href="/team/ann">our editor</a>.</p>'
        extract(html).should == "`[Ann Lee](https://example.com/team/ann)`\n\n" \
                                "## Tides\n\nA note on tides from the coast.\n\n" \
                                "By [Ann Lee](https://example.com/team/ann)\n\n" \
                                "## Waves\n\nA note on waves from the coast.\n\nBy Ann Lee\n\n" \
                                "## Storms\n\nA note on storms from the coast.\n\nBy **ANN** LEE\n\n" \
                                "## Contact\n\nWrite to [our editor](https://example.com/team/ann)."
        html = '<p>See <a href="/d">docs</a> first.</p>' \
               '<ol><li><p>Call:</p><pre><code>x = [docs](https://example.com/d)</code></pre></li></ol>' \
               '<table><tr><th>Name</th></tr><tr><td><a href="/d">docs</a></td></tr></table>' \
               '<blockquote><table><tr><th>Name</th></tr><tr><td><a href="/d">docs</a></td></tr></table></blockquote>'
        extract(html).should == "See [docs](https://example.com/d) first.\n\n" \
                                "1. Call:\n\n   ```\n   x = [docs](https://example.com/d)\n   ```\n\n" \
                                "| Name |\n| --- |\n| [docs](https://example.com/d) |\n\n" \
                                "> | Name |\n> | --- |\n> | [docs](https://example.com/d) |"
      end

      it "keeps the links of a text the page links to another address" do
        tools = [%w[Cursor cursor.com], %w[Zed zed.dev], ["Cursor Agent", "cursor.com"]].map do |name, site|
          %(<h2>#{name}</h2><p>An editor named #{name}.</p>) +
            %(<p><a href="https://#{site}">Official site</a></p>)
        end
        extract(tools.join).should == "## Cursor\n\nAn editor named Cursor.\n\n" \
                                      "[Official site](https://cursor.com)\n\n" \
                                      "## Zed\n\nAn editor named Zed.\n\n[Official site](https://zed.dev)\n\n" \
                                      "## Cursor Agent\n\nAn editor named Cursor Agent.\n\n" \
                                      "[Official site](https://cursor.com)"
        html = '<p>Use <a href="/api#method"><code>debug()</code></a>, ' \
               'call <a href="/api#method"><code>debug()</code></a> ' \
               'or <a href="/api#function"><code>debug()</code></a>.</p>'
        extract(html).should == "Use [`debug()`](https://example.com/api#method), " \
                                "call [`debug()`](https://example.com/api#method) " \
                                "or [`debug()`](https://example.com/api#function)."
        extract('<video controls src="/a.mp4"></video><p>Again:</p><video controls src="/a.mp4"></video>').should ==
          "[Video](https://example.com/a.mp4)\n\nAgain:\n\n[Video](https://example.com/a.mp4)"
        html = '<p>Markdown: <a href="/md#u"><code>\_</code></a>, again <a href="/md#u"><code>\_</code></a>.</p>' \
               '<p>LaTeX: <a href="/tex#u"><code>\_</code></a>.</p>'
        extract(html).scan("](https://example.com/md#u)").size.should == 2
        html = '<p>See <a href="/g">Glossary</a>.</p><blockquote><table>' \
               '<caption>From the <a href="/g">Glossary</a></caption>' \
               '<tr><th>Type</th></tr><tr><td>Float</td></tr></table></blockquote>'
        extract(html).should start_with("See [Glossary](https://example.com/g).\n\n" \
                                        "> From the [Glossary](https://example.com/g)\n")
        html = '<p>See <a href="/s">the guide</a>.</p>' \
               '<figure><table><tr><td>Linux</td><td>See <a href="/s">the guide</a>.</td></tr>' \
               '<tr><td>Windows</td><td>Run it.</td></tr></table>' \
               '<figcaption>From <a href="/s">the guide</a>.</figcaption></figure>'
        extract(html).scan("[the guide](https://example.com/s)").size.should == 3
        html = %(<p>See <a href="/s">the guide</a>.</p>\n<figure><figcaption><a href="/s">Part one</p>\n) +
               %(<p>the guide</a>.</figcaption></figure>)
        extract(html).scan("[the guide](https://example.com/s)").size.should == 2
        figures = %w[a b].map do |name|
          %(<div class="figure"><img src="/#{name}.png">) +
            %(<div class="legend">From <a href="/s">the guide</a>.</div></div>)
        end
        extract(figures.join).scan("[the guide](https://example.com/s)").size.should == 2
        figures = %w[a b].map do |name|
          %(<div class="imageblock"><img src="/#{name}.png">) +
            %(<div class="title">By <a href="/s">the guide</a>.</div></div>)
        end
        extract(figures.join).scan("[the guide](https://example.com/s)").size.should == 2
        html = '<p>See <a href="/s">the guide</a>.</p>' \
               '<figure><figcaption>Table 1, from <a href="/s">the guide</a>.</figcaption><img src="/t.png"></figure>'
        extract(html).scan("[the guide](https://example.com/s)").size.should == 2
        captions = %w[a b].map do |name|
          %(<div class="wp-caption"><img src="/#{name}.png">) +
            %(<p class="wp-caption-text">From <a href="/s">the guide</a></p></div>)
        end
        extract(captions.join).scan("[the guide](https://example.com/s)").size.should == 2
        html = '<p>See <a href="/s">the guide</a>.</p><p class="MsoCaption">From <a href="/s">the guide</a>.</p>' \
               '<p><a class="section_caption" href="/s">the guide</a></p>'
        extract(html).scan("[the guide](https://example.com/s)").size.should == 3
        html = '<p>See <a href="/s">the guide</a>.</p><a href="/s"><figure><img src="/g.png">' \
               '<figcaption>The guide</figcaption></figure></a>'
        extract(html).scan("](https://example.com/s)").size.should == 2
        card = '<a href="/s"><div>The guide</div><div>Second edition.</div></a>'
        html = "<table><tr><td>#{card}<p>Further reading.</p>#{card}</td></tr></table>"
        extract(html).scan("[The guide]").size.should == 2
        html = '<table><tr><td><main>Read <a href="/s">the guide</a>, then <a href="/s">the guide</a>.</main>' \
               "</td></tr></table>"
        extract(html).scan("[the guide](https://example.com/s)").size.should == 2
        sentence = "A sentence long enough to make the caption the main content of the page. " * 4
        html = %(<table><caption><p>#{sentence}From <a href="/s">the guide</a>. ) +
               %(#{sentence}By <a href="/s">the guide</a>.</p></caption>) +
               "<tr><th>Year</th></tr><tr><td>2024</td></tr></table>"
        extract(html).scan("[the guide](https://example.com/s)").size.should == 2
        html = '<p>A study found it (<a href="/s5">5</a>).</p>' \
               '<h2>Plan meals</h2><p>Planning helps (<a href="/s5">5</a>).</p>'
        extract(html).scan("[5](https://example.com/s5)").size.should == 2
        titled = %w[listingblock exampleblock paragraph].map do |name|
          %(<div class="#{name}"><div class="title">Adapted from <a href="/s">the guide</a></div>) +
            %(<div class="content"><pre><code>[1, 2].first</code></pre></div></div>)
        end
        titled << '<details><summary class="title">Notes from <a href="/s">the guide</a></summary>' \
                  "<p>Slices.</p></details>"
        extract(titled.join).scan("[the guide](https://example.com/s)").size.should == 4
        lines = %w[lower upper].map do |name|
          %(<div class="line"><a class="code" href="/s#abi">LLVM_ABI</a> std::string #{name}() const;</div>)
        end
        html = %(<div class="fragment">#{lines.join}</div><div class="code">#{lines.join}</div>)
        extract(html).scan("[LLVM_ABI](https://example.com/s#abi)").size.should == 4
        html = '<h3 class="fn">entryInfoList(<a href="/s#f">QDir::Filters</a> filters)</h3><p>Returns the entries.</p>' \
               '<h3 class="fn">entryInfoList(<a href="/s#f">QDir::Filters</a> filters, int sort)</h3><p>Sorted.</p>' \
               '<p class="src">last :: <a href="/s#h">HasCallStack</a> =&gt; [a] -&gt; a</p><p>The last element.</p>' \
               '<p class="src">init :: <a href="/s#h">HasCallStack</a> =&gt; [a] -&gt; [a]</p><p>All but the last.</p>' \
               '<div class="decl_header">Nat.rec {motive : <a href="/s#n">Nat</a> → Sort u}</div><p>Recursion.</p>' \
               '<div class="decl_header">Nat.casesOn {motive : <a href="/s#n">Nat</a> → Sort u}</div><p>Cases.</p>'
        markdown = extract(html)
        markdown.scan("[QDir::Filters](https://example.com/s#f)").size.should == 2
        markdown.scan("[HasCallStack](https://example.com/s#h)").size.should == 2
        markdown.scan("[Nat](https://example.com/s#n)").size.should == 2
        signatures = %w[code-header sig member-signature tsd-signature].map do |name|
          %(<div class="#{name}">get(<a href="/s#field">TemporalField</a> field)</div><p>Gets the value.</p>)
        end
        extract(signatures.join * 2).scan("[TemporalField](https://example.com/s#field)").size.should == 8
        cards = %w[ai ai agency].map { |path| %(<a href="/#{path}"><p>On-Demand</p><p>#{path}</p></a>) }.join
        extract(cards).scan("[On-Demand]").size.should == 3
      end

      it "keeps every link of content holding an image, whose captions name it whatever their markup" do
        html = '<p>Inspect snapshots with <a href="/man">qemu-img(1)</a>.</p><ul><li><p>List them:</p>' \
               '<div class="imageblock"><img src="/snap.png" alt="Snapshot"><div class="title">Figure 1. Use ' \
               '<a href="/man">qemu-img(1)</a> to examine snapshots</div></div></li></ul>'
        extract(html).scan("[qemu-img(1)](https://example.com/man)").size.should == 2
        Nokodown.to_markdown("<body>#{html}</body>", url: "https://example.com/dir/page", title: false, images: false)
          .scan("[qemu-img(1)](https://example.com/man)").size.should == 2
      end

      it "keeps the link of a repeat whose text alone would read otherwise" do
        line = '<p>Tags: <a href="/t/ml">ML</a> <a href="/t/ds">Data</a>; ' \
               'by <a href="/u/a">Ann</a><a href="/u/b">Bob</a>, Wow!<a href="/y">Yahoo</a>, ' \
               '[2]<a href="/p">(page 4)</a>, <a href="/u/a">Ann</a>January, <a href="/n">[1]</a> and ' \
               '<b><a href="/u/b">Bob</a></b><i>x</i>, ' \
               '<i><a href="/f">Film</a></i><sup><a href="/c/4">[4]</a></sup></p>'
        extract("<h2>A</h2>#{line}<h2>B</h2>#{line}").should end_with(
          "## B\n\nTags: [ML](https://example.com/t/ml) [Data](https://example.com/t/ds); " \
          "by [Ann](https://example.com/u/a)[Bob](https://example.com/u/b), Wow\\![Yahoo](https://example.com/y), " \
          "[2][(page 4)](https://example.com/p), [Ann](https://example.com/u/a)January, " \
          "[[1]](https://example.com/n) and **[Bob](https://example.com/u/b)***x*, " \
          "*[Film](https://example.com/f)*[[4]](https://example.com/c/4)"
        )
        address = "https://en.wikipedia.org/wiki/Comparison_of_Internet_forum_software"
        label = "https://en.wikipedia.org/wiki/Compariso … m_software"
        html = %(<p>Try <a href="#{address}">#{label}</a>.</p>) +
               %(<blockquote><p><a href="#{address}">#{label}</a></p></blockquote>) +
               '<p>Mail <a href="/u/1">ann@example.org</a>.</p><p>Or <a href="/u/1">ann@example.org</a>.</p>'
        extract(html).should == "Try [#{label}](#{address}).\n\n> [#{label}](#{address})\n\n" \
                                "Mail [ann@example.org](https://example.com/u/1).\n\n" \
                                "Or [ann@example.org](https://example.com/u/1)."
        html = '<p><a href="/r/5">&gt;&gt;5</a><br>I agree.</p><p><a href="/r/5">&gt;&gt;5</a><br>Me too.</p>' \
               '<ul><li><a href="/y">2020.</a> was long</li><li><a href="/y">2020.</a> was the year we moved</li>' \
               '<li><a href="/s">- Intro</a> to the guide</li><li><a href="/s">- Intro</a> and the rest</li></ul>'
        extract(html).should == "[>>5](https://example.com/r/5)\nI agree.\n\n" \
                                "[>>5](https://example.com/r/5)\nMe too.\n\n" \
                                "- [2020.](https://example.com/y) was long\n" \
                                "- [2020.](https://example.com/y) was the year we moved\n" \
                                "- [- Intro](https://example.com/s) to the guide\n" \
                                "- [- Intro](https://example.com/s) and the rest"
      end

      it "keeps the link of a repeat that would leave its block as noise" do
        html = '<p><a href="/r">★★★★☆</a></p><p>The first post.</p>' \
               '<p><a href="/r">★★★★☆</a></p><p>The second post.</p>'
        extract(html).should == "[★★★★☆](https://example.com/r)\n\nThe first post.\n\n" \
                                "[★★★★☆](https://example.com/r)\n\nThe second post."
      end
    end
  end

  describe "images" do
    it "uses lazy-loading attributes over placeholders" do
      convert('<img src="data:image/gif;base64,R0lGODlhAQABAAAAACw=" data-src="/real.jpg" alt="Real">').should == "![Real](https://example.com/real.jpg)"
    end

    it "uses lazy-loading attributes over a placeholder or thumbnail src without a lazy class" do
      convert('<p>Visible</p><img data-src="/real.jpg" src="/placeholder.gif" alt="Lazy">').should == "Visible\n\n![Lazy](https://example.com/real.jpg)"
      convert('<p>Visible</p><img data-src="/real.jpg" src="/thumb-small.jpg" alt="Lazy">').should == "Visible\n\n![Lazy](https://example.com/real.jpg)"
      convert('<img data-src="https://cdn.example.org/photo?id=7" src="/assets/spacer.gif" alt="Photo">').should == "![Photo](https://cdn.example.org/photo?id=7)"
    end

    it "takes the real image from lazy-loading attributes in priority order, over a placeholder or thumbnail src" do
      names = %w[data-a-hires data-src-hq data-client-src-hq data-original data-full-src data-original-src data-src data-lazy-src
                 data-lazy data-lazysrc data-bsrc data-iurl data-thumb data-image data-img data-a-image-source data-fallback-src]
      names.each do |name|
        convert(%(<img #{name}="/real.jpg" src="/placeholder-image" alt="Lazy">)).should == "![Lazy](https://example.com/real.jpg)"
      end
      convert('<img data-srcset="/small.jpg 100w, /real.jpg 1000w" src="/placeholder-image" alt="Lazy">').should ==
        "![Lazy](https://example.com/real.jpg)"
      convert('<img data-src="/second.jpg" data-original="/first.jpg" src="/thumb.jpg" alt="First">').should ==
        "![First](https://example.com/first.jpg)"
      convert('<img data-src="portrait.svg" src="/thumb.jpg" alt="Svg"> <img data-src="?image=portrait" src="/thumb.jpg" alt="Query">').should ==
        "![Svg](https://example.com/dir/portrait.svg) ![Query](https://example.com/dir/page?image=portrait)"
    end

    it "prefers a high-resolution attribute to a thumbnail or a dynamic image map" do
      convert('<img class="lazy" src="/thumb.jpg" data-thumb="/small.jpg" data-hi-res-src="/large.jpg" alt="Photo">').should ==
        "![Photo](https://example.com/large.jpg)"
      %w[data-original data-a-hires].each do |name|
        convert(%(<img class="lazy" src="/thumb.jpg" #{name}="/large.jpg" data-a-dynamic-image='{"/small.jpg":[100,100]}' alt="Photo">)).should ==
          "![Photo](https://example.com/large.jpg)"
      end
      convert(%(<img src="/thumb.jpg" data-thumb="/small.jpg" data-a-dynamic-image='{"/large.jpg":[600,600]}' alt="Photo">)).should ==
        "![Photo](https://example.com/large.jpg)"
    end

    it "takes the largest of Amazon's dynamic image sizes" do
      sizes = '{"https://m.media-amazon.com/I/a._SX300_.jpg":[300,300],"https://m.media-amazon.com/I/a._SX679_.jpg":[679,679]}'
      convert(%(<img src="https://m.media-amazon.com/I/a._SX300_.jpg" data-a-dynamic-image='#{sizes}' alt="Mug">)).should ==
        "![Mug](https://m.media-amazon.com/I/a._SX679_.jpg)"
      convert(%(<img src="/a.jpg" data-a-dynamic-image='{"javascript:alert(1)":[9,9]}' alt="A"> <img src="/b.jpg" data-a-dynamic-image="{oops" alt="B">)).should ==
        "![A](https://example.com/a.jpg) ![B](https://example.com/b.jpg)"
    end

    it "keeps src when the lazy-loading attributes hold no image location" do
      html = '<p><img data-src="false" src="/a.jpg" alt="A"> <img data-src="Facebook" src="/b.jpg" alt="B"> ' \
             '<img data-image="322851" data-url="/c-other.jpg" src="/c.jpg" alt="C"></p>'
      convert(html).should == "![A](https://example.com/a.jpg) ![B](https://example.com/b.jpg) ![C](https://example.com/c.jpg)"
    end

    it "keeps src when a lazy srcset or a dynamic image map holds no image location" do
      %w[false 123].each do |value|
        convert(%(<img class="lazy" src="/real.jpg" data-srcset="#{value} 2x" alt="Photo">)).should == "![Photo](https://example.com/real.jpg)"
        convert(%(<img src="/real.jpg" data-srcset="#{value} 2x" alt="Photo">)).should == "![Photo](https://example.com/real.jpg)"
        convert(%(<img src="/real.jpg" data-a-dynamic-image="{&quot;#{value}&quot;:[600,600]}" alt="Photo">)).should ==
          "![Photo](https://example.com/real.jpg)"
      end
    end

    it "takes no spacer file, word or fragment from the lazy-loading attributes" do
      convert('<img src="/real.jpg" data-src="/spacer.gif" alt="Photo">').should == "![Photo](https://example.com/real.jpg)"
      convert('<img class="lazyload" src="/real.jpg" data-src="/img/blank.gif" alt="Photo">').should == "![Photo](https://example.com/real.jpg)"
      convert('<img src="/placeholder.gif" data-src="false" data-original="/photo.jpg" alt="Photo">').should ==
        "![Photo](https://example.com/photo.jpg)"
      convert('<img class="lazyload" data-src="#" data-original="/photo.jpg" alt="Photo">').should == "![Photo](https://example.com/photo.jpg)"
    end

    it "takes any file name or path from the lazy-loading attributes of a marked image" do
      html = '<p><img class="lazyload" data-src="logo.svg" alt="Logo"> <img class="lazyload" data-src="/my photo.jpg" alt="Photo"> ' \
             '<img src="data:image/gif;base64,R0lGODlhAQABAAAAACw=" data-src="false" data-original="chart.svg" alt="Chart"> ' \
             '<img class="lazyload" data-src="javascript:alert(1)" alt="Script"></p>'
      convert(html).should == "![Logo](https://example.com/dir/logo.svg) ![Photo](https://example.com/my%20photo.jpg) " \
                              "![Chart](https://example.com/dir/chart.svg)"
    end

    it "takes a query or an endpoint from a marked image's lazy-loading attributes" do
      html = '<p><img class="lazyload" data-src="?image=7" alt="Query"> <img class="lazyload" data-src="image?id=7" alt="Endpoint"> ' \
             '<img class="lazyload" src="/thumb.jpg" data-src="false" alt="Word"></p>'
      convert(html).should == "![Query](https://example.com/dir/page?image=7) ![Endpoint](https://example.com/dir/image?id=7) " \
                              "![Word](https://example.com/thumb.jpg)"
    end

    it "takes a bare relative URL from a marked image without src, but no word a template wrote for a missing value" do
      html = '<p><img class="lazyload" data-src="portrait" alt="Portrait"> <img class="lazyload" data-src="undefined" data-original="hero" alt="Hero"> ' \
             '<img class="lazyload" src="/thumb.jpg" data-src="portrait" alt="Thumb"></p>'
      convert(html).should == "![Portrait](https://example.com/dir/portrait) ![Hero](https://example.com/dir/hero) " \
                              "![Thumb](https://example.com/thumb.jpg)"
    end

    it "takes the first bare relative URL from a marked image whose src is empty, before a later path" do
      html = '<p><img class="lazyload" src="" data-src="portrait" alt="Empty"> ' \
             '<img class="lazyload" data-src="portrait" data-lazy-src="/fallback.jpg" alt="First"></p>'
      convert(html).should == "![Empty](https://example.com/dir/portrait) ![First](https://example.com/dir/portrait)"
    end

    it "reads a marked image's lazy-loading file name with a query, in linear time" do
      convert('<img class="lazyload" data-src="logo.svg?text=hello world" alt="Logo">').should ==
        "![Logo](https://example.com/dir/logo.svg?text=hello%20world)"

      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      convert(%(<img class="lazyload" data-src="#{'a.svg?' * 16_000} b" alt="Photo">)).should start_with("![Photo](")
      (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).should < 0.5
    end

    it "uses the <noscript> copy of a lazy image once, on either side of the placeholder" do
      html = '<p><noscript><img src="/a.jpg" alt="Harbour"></noscript>' \
             '<img class="lazyload" src="data:image/gif;base64,R0lGODlhAQABAAAAACw=" data-src="/a.jpg" alt="Harbour">' \
             '<noscript><img src="/b.jpg" alt="Pier"></noscript><img class="lazyload" data-src="/b.jpg" alt="Pier"></p>' \
             '<p><img class="lazyload" data-src="/c-small.jpg" alt="Quay"><noscript><img src="/c.jpg" alt="Quay"></noscript></p>'
      convert(html).should == "![Harbour](https://example.com/a.jpg)![Pier](https://example.com/b.jpg)\n\n![Quay](https://example.com/c.jpg)"
    end

    it "takes the largest srcset candidate when there is no src" do
      convert('<img srcset="/s.jpg 320w, /l.jpg 1280w, /m.jpg 640w" alt="Photo">').should == "![Photo](https://example.com/l.jpg)"
    end

    it "drops tracking pixels, icons, placeholders and badges" do
      html = '<img src="/pixel.gif" width="1" height="1"><img src="/icon.png" width="16" height="16">' \
             '<img src="/assets/grey-placeholder.png"><img src="https://img.shields.io/badge/ci-passing-green" alt="CI">' \
             '<img src="/arrow.svg"><p>Text</p>'
      convert(html).should == "Text"
    end

    it "uses the alt text of emoji images, escaped like any text" do
      convert('<p>Done <img class="wp-smiley" src="/e.png" alt="🎉"></p>').should == "Done 🎉"
      convert('<p><img class="emoji" src="/e.png" alt="`"><a href="/x"><code>[Run](javascript:alert(1))[</code></a></p>').should ==
        "\\`[`[Run](javascript:alert(1))[`](https://example.com/x)"
    end

    it "drops repeated responsive variants of one image" do
      html = '<figure><img src="/a-small.jpg" alt="Harbour at dawn"><figcaption>Credit</figcaption>' \
             '<img src="/a-large.jpg" alt="Harbour at dawn"><figcaption>Credit</figcaption></figure>'
      convert_content(html).should == "![Harbour at dawn](https://example.com/a-small.jpg)\n\nCredit"
    end

    it "drops image CDN size, quality and version parameters" do
      convert('<img src="https://cdn.shop.example/files/kettle.jpg?v=1549149242&width=640&q=75&fm=webp" alt="Kettle">').should ==
        "![Kettle](https://cdn.shop.example/files/kettle.jpg)"
    end

    it "keeps image parameters that name the picture or its required format" do
      google = "https://encrypted-tbn0.gstatic.com/images?q=tbn:ANd9GcQabc&usqp=CAU"
      bing = "https://tse1.mm.bing.net/th?q=red+kettle&w=120&h=120&c=1"
      twitter = "https://pbs.twimg.com/media/GabcXYZ?format=jpg&name=small"
      convert(%(<p><img src="#{google}" alt="Kettle"> <img src="#{bing}" alt="Red kettle"> <img src="#{twitter}" alt="Photo"></p>)).should ==
        "![Kettle](#{google}) ![Red kettle](https://tse1.mm.bing.net/th?q=red+kettle&c=1) ![Photo](#{twitter})"
    end

    it "drops tracking parameters from images" do
      html = '<p><img src="https://cdn.example.org/a.jpg?utm_source=mail&id=3" alt="A"> ' \
             '<img src="https://cdn.example.org/b.jpg?fbclid=IwAR0" alt="B"> ' \
             '<img src="https://cdn.example.org/c.jpg?w=800&utm_source=mail" alt="C"></p>'
      convert(html).should == "![A](https://cdn.example.org/a.jpg?id=3) ![B](https://cdn.example.org/b.jpg) ![C](https://cdn.example.org/c.jpg)"
    end

    it "uses the original image behind Next.js, fetch and Cloudflare proxies" do
      html = '<p><img src="/_next/image?url=%2Fimages%2Fkettle.png&w=3840&q=75" alt="Kettle"> ' \
             '<img src="https://res.cloudinary.com/demo/image/fetch/w_800,q_auto/https://cdn.example.org/mug.png" alt="Mug"> ' \
             '<img src="https://cdn.example.net/image/fetch/w_36/https%3A%2F%2Fmedia.example.org%2Fcup.png" alt="Cup"> ' \
             '<img src="/cdn-cgi/image/width=800,quality=75/uploads/pot.jpg" alt="Pot"></p>'
      convert(html).should == "![Kettle](https://example.com/images/kettle.png) ![Mug](https://cdn.example.org/mug.png) " \
                              "![Cup](https://media.example.org/cup.png) ![Pot](https://example.com/uploads/pot.jpg)"
    end

    it "keeps the query of a fetched original that is not encoded" do
      src = "https://res.cloudinary.com/demo/image/fetch/w_800/https://cdn.example.org/render.php?id=7"
      convert(%(<img src="#{src}" alt="Chart">)).should == "![Chart](https://cdn.example.org/render.php?id=7)"
    end

    it "keeps the query of a relative Cloudflare original" do
      convert('<img src="/cdn-cgi/image/width=800/render.php?id=7" alt="Chart">').should == "![Chart](https://example.com/render.php?id=7)"
    end

    it "keeps the options of unknown proxies and of originals in private buckets" do
      resize = "https://img.example.net/imaginary/resize?width=400&height=200&type=webp&url=https://example.org/chart.png"
      bucket = "https://substackcdn.com/image/fetch/w_36/https%3A%2F%2Fbucketeer-e05b.s3.amazonaws.com%2Fpublic%2Fimages%2Fc3.jpeg"
      convert(%(<p><img src="#{resize}" alt="Chart"> <img src="#{bucket}" alt="Author"></p>)).should == "![Chart](#{resize}) ![Author](#{bucket})"
    end

    it "keeps screenshot and archive URLs that embed a page URL" do
      shot = "https://s.example.com/mshots/v1/https%3A%2F%2Fexample.org"
      archive = "https://web.archive.org/web/2020im_/https://example.org/logo.png"
      convert(%(<p><img src="#{shot}" alt="Site"> <img src="#{archive}" alt="Logo"></p>)).should == "![Site](#{shot}) ![Logo](#{archive})"
    end

    it "keeps image proxies whose original is not a web URL or is the proxy itself" do
      data = "/_next/image?url=data%3Aimage%2Fgif%3Bbase64%2CR0lGOD&w=64&q=75"
      script = "/_next/image?url=javascript%3Aalert(1)&w=64&q=75"
      latin1 = "/_next/image?url=%2Fcaf%E9.png&w=64&q=75"
      convert(%(<p><img src="#{data}" alt="Dot"> <img src="#{script}" alt="Icon"> <img src="#{latin1}" alt="Cafe"></p>)).should ==
        "![Dot](https://example.com#{data}) ![Icon](https://example.com#{script}) ![Cafe](https://example.com#{latin1})"
      convert('<img src="/_next/image?url=%23top&w=64" alt="Top">').should == "![Top](https://example.com/_next/image?url=%23top&w=64)"
    end

    it "keeps signed image URLs as they are" do
      s3 = "https://bucket.s3.amazonaws.com/chart.png?w=800&X-Amz-Signature=0f3a9c"
      imgix = "https://img.evbuc.com/https%3A%2F%2Fcdn.evbuc.com%2Fimages%2F1%2Foriginal.jpg?w=460&s=ccc672"
      convert(%(<p><img src="#{s3}" alt="Chart"> <img src="#{imgix}" alt="Event"></p>)).should == "![Chart](#{s3}) ![Event](#{imgix})"
      gcs = "https://storage.googleapis.com/b/map.png?X-Goog-Expires=900&X-Goog-Signature=0f3a9c&width=800"
      akamai = "https://img.example.net/team.jpg?imwidth=800&__token__=exp%3D1~hmac%3D0f3a9c"
      convert(%(<p><img src="#{gcs}" alt="Map"> <img src="#{akamai}" alt="Team"></p>)).should == "![Map](#{gcs}) ![Team](#{akamai})"
    end

    it "drops later copies of an image standing alone, such as a logo strip rendered twice" do
      html = '<h2>Trusted by</h2><ul><li><img src="/acme.png" alt="Acme"></li><li><img src="/globex.png" alt="Globex"></li></ul>' \
             '<div><img src="/acme.png" alt="Acme"><img src="/globex.png" alt="Globex"></div>' \
             '<p>Rated <img src="/star.png" alt="star"><img src="/star.png" alt="star"> by 2,000 teams</p>'
      convert_content(html).should == "## Trusted by\n\n- ![Acme](https://example.com/acme.png)\n- ![Globex](https://example.com/globex.png)\n\n" \
                              "Rated ![star](https://example.com/star.png)![star](https://example.com/star.png) by 2,000 teams"
    end

    it "keeps every row of rating stars whole, however often a row repeats" do
      row = ->(full) { ('<img src="/star.png" alt="star">' * full) + ('<img src="/star-empty.png" alt="empty star">' * (5 - full)) }
      stars = ->(full) { ("![star](https://example.com/star.png)" * full) + ("![empty star](https://example.com/star-empty.png)" * (5 - full)) }
      ratings = [4, 2, 5, 4]
      html = ratings.each_with_index.map { |full, i| "<div class=\"rating\">#{row.call(full)}</div><p>Review #{i + 1}</p>" }.join
      convert(html).should == ratings.each_with_index.map { |full, i| "#{stars.call(full)}\n\nReview #{i + 1}" }.join("\n\n")
    end

    it "keeps a badge with alt text on each post, but drops later copies of an image without one" do
      html = %w[Member Moderator Member].each_with_index.map do |role, i|
        "<div><img src=\"/#{role.downcase}.png\" alt=\"#{role}\"><img src=\"/online.png\" alt=\"\"></div><p>Post #{i + 1}</p>"
      end.join
      convert_content(html).should == "![Member](https://example.com/member.png)![](https://example.com/online.png)\n\nPost 1\n\n" \
                              "![Moderator](https://example.com/moderator.png)\n\nPost 2\n\n![Member](https://example.com/member.png)\n\nPost 3"
    end

    it "keeps nested list markers when it drops a repeated image" do
      html = '<p><img src="https://ex.com/avatar.png"> Forum</p><ol><li><p>First post</p></li>' \
             '<li><ol><li><ul><li><img src="https://ex.com/avatar.png"><p>Reply</p></li></ul></li></ol></li></ol>'
      convert_content(html).should == "![](https://ex.com/avatar.png) Forum\n\n1. First post\n\n   1. - Reply"
    end

    it "does not remove repeated images from code blocks, nested ones included" do
      code = "<pre><code>![](https://example.com/logo.png)\n\n\nend</code></pre>"
      html = %(<p><img src="/logo.png" alt=""></p>#{code}<ul><li><img src="/logo.png" alt=""></li><li>Use this:#{code}</li></ul>)
      convert_content(html).should == "![](https://example.com/logo.png)\n\n```\n![](https://example.com/logo.png)\n\n\nend\n```\n\n" \
                              "- Use this:\n\n  ```\n  ![](https://example.com/logo.png)\n\n\n  end\n  ```"
    end

    describe "in the main content" do
      def extract(html)
        Nokodown.to_markdown("<body>#{html}</body>", url: "https://example.com/dir/page", title: false)
      end

      it "drops card thumbnails beside a text link to the same page" do
        html = "<main><h1>Hiking boots</h1><ul>" \
               '<li><a href="/p/1"><img src="/1.jpg" alt="Trail boot in brown leather"></a>' \
               '<h3><a href="/p/1">Trail boot</a></h3><p>Waterproof leather for long days on rocky ground.</p></li>' \
               '<li><a href="/p/2/"><img src="/2.jpg" alt="Ridge runner"><img src="/2-hover.jpg" alt="Ridge runner, side view"></a>' \
               '<h3><a href="/p/2">Ridge runner</a></h3><p>A light mesh boot for fast summer hikes.</p></li>' \
               '<li><a href="/lookbook.jpg"><img src="/lookbook-small.jpg" alt="Boots on a mountain trail"></a></li></ul></main>'
        extract(html).should == "# Hiking boots\n\n" \
                                "- ### [Trail boot](https://example.com/p/1)\n\n  Waterproof leather for long days on rocky ground.\n\n" \
                                "- ### [Ridge runner](https://example.com/p/2)\n\n  A light mesh boot for fast summer hikes.\n\n" \
                                "- [![Boots on a mountain trail](https://example.com/lookbook-small.jpg)](https://example.com/lookbook.jpg)"
      end

      it "searches only links with an element inside for thumbnails" do
        html = '<main><h1>Boots</h1><p><a href="/p/1">Trail boot</a> and <a href="/p/2"><b>Ridge</b> runner</a></p>' \
               '<p><a href="/p/2"><img src="/2.jpg" alt="Ridge"></a> <a href="/p/3">Fell boot</a></p></main>'
        searched = []
        trace = TracePoint.new(:call) do |point|
          searched << point.self["href"] if point.method_id == :css && point.self.name == "a"
        end
        markdown = trace.enable { extract(html) }

        markdown.should == "# Boots\n\n[Trail boot](https://example.com/p/1) and [**Ridge** runner](https://example.com/p/2)\n\n" \
                           "[Fell boot](https://example.com/p/3)"
        searched.should == ["/p/2", "/p/2"]
      end

      it "moves a card's list marker past a nested list of thumbnails" do
        html = "<main><h1>Hiking boots</h1><ul>" \
               '<li><ul><li><a href="/p/1"><img src="/1a.jpg" alt="Trail boot, front"></a></li>' \
               '<li><a href="/p/1"><img src="/1b.jpg" alt="Trail boot, side"></a></li></ul>' \
               '<h3><a href="/p/1">Trail boot</a></h3><p>Waterproof leather for long days on rocky ground.</p></li>' \
               '<li><ul><li><a href="/p/2"><img src="/2a.jpg" alt="Ridge runner, front"></a></li></ul>' \
               '<h3><a href="/p/2">Ridge runner</a></h3><p>A light mesh boot for fast summer hikes.</p></li></ul></main>'
        extract(html).should == "# Hiking boots\n\n" \
                                "- ### [Trail boot](https://example.com/p/1)\n\n  Waterproof leather for long days on rocky ground.\n\n" \
                                "- ### [Ridge runner](https://example.com/p/2)\n\n  A light mesh boot for fast summer hikes."
      end

      it "keeps a thumbnail when no link left in the Markdown names its page in words" do
        html = "<main><h1>Case studies</h1><p>How our customers ship faster with our software.</p>" \
               '<div><a href="/c/1"><img src="/1.jpg" alt="Acme warehouse floor"></a><p>Acme cut picking time in half.</p>' \
               '<a href="/c/1">Read more</a></div>' \
               '<div><a href="/c/2"><img src="/2.jpg" alt="Canvas tote bag"></a><p><a href="/c/2">$40</a></p></div>' \
               '<div><a href="/c/4"><img src="/4.jpg" alt="Harbour wall at dawn"></a><p><a href="/c/4">Oct 1, 2026</a></p></div>' \
               '<div><a href="/c/3"><img src="/3.jpg" alt="Globex conveyor belts"></a><h4><a href="/c/3">Globex</a></h4></div></main>'
        extract(html).should == "# Case studies\n\nHow our customers ship faster with our software.\n\n" \
                                "[![Acme warehouse floor](https://example.com/1.jpg)](https://example.com/c/1)\n\nAcme cut picking time in half.\n\n" \
                                "[![Canvas tote bag](https://example.com/2.jpg)](https://example.com/c/2)\n\n[$40](https://example.com/c/2)\n\n" \
                                "[![Harbour wall at dawn](https://example.com/4.jpg)](https://example.com/c/4)\n\n[Oct 1, 2026](https://example.com/c/4)\n\n" \
                                "[![Globex conveyor belts](https://example.com/3.jpg)](https://example.com/c/3)"
      end

      it "keeps the destination of a link made only of an image, in a heading too" do
        extract('<p>Portrait</p><a href="/full"><img src="/thumb.jpg" alt="Portrait"></a>')
          .should == "Portrait\n\n[![Portrait](https://example.com/thumb.jpg)](https://example.com/full)"
        extract('<h1><a href="/manual"><img src="/title.jpg" alt="Manual"></a></h1><p>Instructions follow</p>')
          .should == "[![Manual](https://example.com/title.jpg)](https://example.com/manual)\n\nInstructions follow"
        Nokodown.to_markdown('<p>Portrait</p><a href="/full"><img src="/thumb.jpg" alt="Portrait"></a>',
                             url: "https://example.com/", main_content: false, title: false)
                .should == "Portrait\n\n[![Portrait](https://example.com/thumb.jpg)](https://example.com/full)"
      end

      it "keeps article images unless a short alt repeats a text link to the same page" do
        prose = "<p>#{'Tidal lagoons release water through turbines as the tide turns. ' * 4}</p>"
        html = "<article><h1>Tidal power</h1>#{prose}" \
               '<p><a href="/media/harbour-full.jpg"><img src="/media/harbour.jpg" alt="Harbour wall at dawn"></a></p>' \
               '<p><img src="/media/turbine.jpg" alt=""></p>' \
               '<p>Next: <a href="/guide"><img src="/guide.jpg" alt="Tide guide"></a> <a href="/guide">A guide to tides</a></p>' \
               "#{prose}</article>"
        markdown = extract(html)

        markdown.should include("![Harbour wall at dawn](https://example.com/media/harbour.jpg)")
        markdown.should include("![](https://example.com/media/turbine.jpg)")
        markdown.should include("Next: [A guide to tides](https://example.com/guide)")
        markdown.should_not include("guide.jpg")
      end

      it "drops an article thumbnail whose longer alt repeats the link text, and keeps photos without alt text in any wrapper" do
        prose = "<p>#{'Tidal lagoons release water through turbines as the tide turns. ' * 4}</p>"
        html = "<article><h1>Tidal power</h1>#{prose}" \
               '<div><img src="/media/lagoon.jpg" alt=""></div>' \
               '<p>Start here: <a href="/tides"><img src="/tides.jpg" alt="Tides explained in four pictures"></a> ' \
               '<a href="/tides">Tides explained</a></p>' \
               '<p>Or: <a href="/severn"><img src="/severn.jpg" alt="Map of the Severn estuary"></a> <a href="/severn">Severn guide</a></p>' \
               "#{prose}</article>"
        markdown = extract(html)

        markdown.should include("![](https://example.com/media/lagoon.jpg)")
        markdown.should include("Start here: [Tides explained](https://example.com/tides)")
        markdown.should include("Or: [![Map of the Severn estuary](https://example.com/severn.jpg)](https://example.com/severn) " \
                                "[Severn guide](https://example.com/severn)")
      end

      it "drops images marked decorative, but not the ticks of a comparison table" do
        html = '<main><h1>Plans</h1><div class="hero"><img src="/hero.jpg" alt=""></div><p>Pick the plan that fits your team.</p>' \
               "<table><tr><th>Feature</th><th>Basic</th><th>Pro</th></tr>" \
               '<tr><td>Backups</td><td><img src="/tick.png" alt=""></td><td><img src="/tick.png" alt=""></td></tr>' \
               '<tr><td>Support</td><td><img src="/cross.png" alt=""></td><td><img src="/tick.png" alt=""></td></tr></table></main>'
        extract(html).should == "# Plans\n\nPick the plan that fits your team.\n\n| Feature | Basic | Pro |\n| --- | --- | --- |\n" \
                                "| Backups | ![](https://example.com/tick.png) | ![](https://example.com/tick.png) |\n" \
                                "| Support | ![](https://example.com/cross.png) | ![](https://example.com/tick.png) |"
      end

      it "drops what a removed image leaves as boilerplate, and escapes text it leaves at a line start" do
        html = '<main><h1>Plans</h1><p>Pick the plan that fits your team.</p><p><img src="/spinner.gif" alt=""> Loading</p>' \
               '<div><img src="/medal.png" alt=""> # 1 rated by small teams</div><div><img src="/arrow.png" alt=""> &gt; Compare plans</div></main>'
        extract(html).should == "# Plans\n\nPick the plan that fits your team.\n\n\\# 1 rated by small teams\n\n\\> Compare plans"
      end

      it "keeps article figures marked presentational and large photos marked decorative" do
        prose = "<p>#{'Memory grows each time the cache misses, so the graph below climbs steadily. ' * 4}</p>"
        figure = '<figure><img src="/leak.png" alt="" role="presentation" width="700" height="400"><figcaption>Memory leak in action</figcaption></figure>'
        extract("<article><h1>Leaks</h1>#{prose}#{figure}#{prose}</article>").should include("![](https://example.com/leak.png)\n\nMemory leak in action")
        extract('<main><h1>Kettle</h1><p>A steel kettle.</p><div><img src="/kettle.jpg" alt="" width="2000" height="2000"></div></main>').should ==
          "# Kettle\n\nA steel kettle.\n\n![](https://example.com/kettle.jpg)"
      end

      it "keeps the words around a decorative image apart" do
        extract('<main><h1>Plans</h1><p>Pick the plan that fits.</p><p>Rated<img src="/star.png" role="presentation">4.5 by teams</p></main>').should ==
          "# Plans\n\nPick the plan that fits.\n\nRated 4.5 by teams"
      end

      it "keeps an article photo whose descriptive alt only mentions a link label" do
        prose = "<p>#{'Most learners compare a few tutoring services before they commit to one. ' * 4}</p>"
        chart = '<figure><a href="https://learner.example/"><img src="/chart.png" alt="Price comparison chart of Learner and rivals"></a>' \
                "<figcaption>Prices in 2026</figcaption></figure>"
        html = "<article><h1>Tutors</h1>#{prose}#{chart}<p>We tried <a href=\"https://learner.example/\">Learner</a> first.</p>#{prose}</article>"
        extract(html).should include("![Price comparison chart of Learner and rivals](https://example.com/chart.png)")
      end

      it "keeps the headings of sections that held only decorative images" do
        html = "<main><h1>Shop software</h1><p>Everything you need to run a small shop.</p>" \
               '<h2>Why us</h2><h3>Fast</h3><div><img src="/fast.png" role="presentation"></div>' \
               '<h3>Safe</h3><div><img src="/safe.png" alt=""></div></main>'
        extract(html).should == "# Shop software\n\nEverything you need to run a small shop.\n\n## Why us\n\n### Fast\n\n### Safe"
      end
    end
  end

  describe "lists" do
    it "renders nested lists with indentation" do
      convert("<ul><li>One<ul><li>One A</li></ul></li><li>Two</li></ul>").should == "- One\n  - One A\n- Two"
    end

    it "numbers ordered lists from their start attribute" do
      convert('<ol start="3"><li>c</li><li>d</li></ol>').should == "3. c\n4. d"
    end

    it "separates items holding several paragraphs" do
      convert("<ol><li><p>First</p><p>More</p></li><li><p>Second</p></li></ol>").should == "1. First\n\n   More\n\n2. Second"
    end

    it "looks through wrappers between the list and its items" do
      convert("<ul><div><li>a</li><li>b</li></div></ul>").should == "- a\n- b"
    end

    it "renders task list checkboxes" do
      convert('<ul><li><input type="checkbox" checked> Done</li><li><input type="checkbox"> Todo</li></ul>').should == "- [x] Done\n- [ ] Todo"
    end

    it "drops bullets and repeated numbers typed into items" do
      html = "<ul><li>Zero</li><li>• One</li><li>•Two</li></ul><ol><li><span>1.</span> First</li><li>2. Second</li></ol>"
      convert(html).should == "- Zero\n- One\n- Two\n\n1. First\n2. Second"
    end

    it "keeps a typed dash that only one item has and separate groups of nested lists" do
      convert("<ul><li>–5%</li><li>– 3%</li></ul>").should == "- –5%\n- – 3%"
      convert("<ul><li><ul><li>Camera</li><li>Strap</li></ul></li><li><ul><li>Lens</li><li>Cap</li></ul></li></ul>").should ==
        "- - Camera\n  - Strap\n- - Lens\n  - Cap"
    end

    it "keeps glyphs that differ between items and minus signs" do
      html = "<ul><li>● Waterproof</li><li>○ Insulated</li></ul><ul><li>- Cold</li><li>- Dry</li></ul>" \
             "<ul><li>-5 °C</li><li>-3 °C</li></ul>"
      convert(html).should == "- ● Waterproof\n- ○ Insulated\n\n- Cold\n- Dry\n\n- -5 °C\n- -3 °C"
    end

    it "keeps any markers that differ between items, as in pros and cons" do
      html = "<ul><li>+ Light</li><li>+ Cheap</li><li>- Fragile</li></ul><ul><li>✓ Fast</li><li>✗ Loud</li><li>• Big</li></ul>" \
             "<ul><li>← Previous</li><li>→ Next</li></ul>"
      convert(html).should == "- + Light\n- + Cheap\n- - Fragile\n\n- ✓ Fast\n- ✗ Loud\n- • Big\n\n- ← Previous\n- → Next"
    end

    it "keeps a run of glyphs, as in ratings" do
      convert("<ul><li>●●●○○ Comfort</li><li>●●●○○ Warmth</li></ul>").should == "- ●●●○○ Comfort\n- ●●●○○ Warmth"
    end

    it "keeps typed numbers that are not the item's own" do
      convert("<ol><li>1.5 kg flour</li><li>3. Salt</li></ol>").should == "1. 1.5 kg flour\n2. 3. Salt"
      convert('<ol start="9"><li>9) Nine</li><li>1. One</li><li>11. Eleven</li></ol>').should == "9. Nine\n10. 1. One\n11. Eleven"
      convert('<ol start="-1"><li>-1. Minus</li><li>0) Zero</li></ol>').should == "-1. Minus\n0. Zero"
    end

    it "moves up a bulleted list that opens an item instead of printing an empty marker" do
      convert("<ul><li><ul><li>a</li><li>b</li></ul></li><li>c</li></ul>").should == "- a\n- b\n- c"
    end

    it "nests a list under the item with text before it" do
      html = "<ul><li>Parent</li><li><ul><li>Child</li></ul></li></ul>" \
             "<ul><strong>Minimum:</strong><br><ul><li>OS: Linux</li><li>Memory: 8 GB</li></ul></ul>"
      convert(html).should == "- Parent\n  - Child\n\n- **Minimum:**\n  - OS: Linux\n  - Memory: 8 GB"
    end

    it "does not join a wrapped list to an item that ends with a list" do
      convert("<ul><li>Mouse<ul><li>Quiet</li></ul></li><li><ul><li>Heavy</li></ul></li></ul>").should == "- Mouse\n  - Quiet\n- Heavy"
    end

    it "keeps an item together when content follows its nested list" do
      convert("<ul><li><ul><li>Photo</li></ul>Boot $5</li><li><ul><li>Photo</li></ul>Sock $6</li></ul>").should ==
        "- - Photo\n\n  Boot $5\n\n- - Photo\n\n  Sock $6"
    end

    it "keeps a numbered list nested at the start of an item under its own number" do
      convert("<ol><li><ol><li>a</li><li>b</li></ol></li><li>c</li></ol>").should == "1. 1. a\n   2. b\n2. c"
    end

    it "renders definition lists as term and definition pairs" do
      convert("<dl><dt>Weight</dt><dd>540 g</dd><dt>Colors</dt><dd>Brown</dd><dd>Black</dd></dl>").should ==
        "- **Weight**: 540 g\n- **Colors**: Brown; Black"
    end

    it "does not add a colon after a term that ends with one" do
      convert("<dl><dt>Material:</dt><dd>Leather</dd><dt>材料：</dt><dd>革</dd></dl>").should ==
        "- **Material:** Leather\n- **材料：** 革"
    end

    it "keeps a list or a table inside a definition under its term" do
      html = "<dl><dt>Colors</dt><dd><ul><li>Brown</li><li>Black</li></ul></dd>" \
             "<dt>Sizes</dt><dd><table><tr><th>S</th><th>M</th></tr><tr><td>36</td><td>38</td></tr></table></dd></dl>"
      convert(html).should == "- **Colors**\n  - Brown\n  - Black\n\n- **Sizes**\n\n  | S | M |\n  | --- | --- |\n  | 36 | 38 |"
    end

    it "keeps the paragraphs and code of a longer definition under its term" do
      html = "<dl><dt>cache(f)</dt><dd><p>Caches results.</p><pre>cache(f)(1)</pre></dd><dt>Since</dt><dd>3.9</dd></dl>"
      convert(html).should == "- **cache(f)**\n\n  Caches results.\n\n  ```\n  cache(f)(1)\n  ```\n\n- **Since**: 3.9"
    end
  end

  describe "code" do
    it "fences preformatted code and keeps its language" do
      convert(%(<pre><code class="language-python">def f():\n    return 1</code></pre>)).should == "```python\ndef f():\n    return 1\n```"
    end

    it "reads the language from wrappers used by GitHub and Sphinx" do
      convert('<div class="highlight-shell"><div class="highlight"><pre>ls -la</pre></div></div>').should == "```shell\nls -la\n```"
    end

    it "uses a longer fence when the code contains one" do
      convert("<pre>```\ninner\n```</pre>").should == "````\n```\ninner\n```\n````"
    end

    it "puts each line of block-per-line highlighters on its own line" do
      convert('<pre><div class="line">a = 1</div><div class="line">b = 2</div></pre>').should == "```\na = 1\nb = 2\n```"
    end

    it "drops line numbers" do
      convert('<pre><span class="linenos">1</span>puts 1</pre>').should == "```\nputs 1\n```"
    end

    it "wraps inline code containing backticks in a longer fence" do
      convert("<p>Use <code>`x`</code> here</p>").should == "Use `` `x` `` here"
    end

    # Main-content cleaning sees highlighter markup, whose token classes and
    # one-word tokens look like page furniture.
    describe "in the main content" do
      def code_block(code)
        prose = "<p>#{'This example sends a request and prints the response. ' * 6}</p>"
        Nokodown.to_markdown("<body><article>#{prose}<pre>#{code}</pre></article></body>", title: false)[/```.*/m]
      end

      it "keeps tokens classed as comments or tags" do
        code_block(%(<span class="token comment">// Still "Taylor"!</span>\n<span class="token tag">&lt;div&gt;</span>)).should ==
          %(```\n// Still "Taylor"!\n<div>\n```)
      end

      it "keeps tokens that read like share or print buttons" do
        code_block('<span class="nb">print</span>(user.<span class="n">email</span>)').should == "```\nprint(user.email)\n```"
      end

      it "keeps tokens classed like page widgets" do
        code_block('curl -u <span class="tooltip"><span>API_KEY</span></span>:').should == "```\ncurl -u API_KEY:\n```"
      end
    end
  end

  describe "tables" do
    it "renders data tables as GFM tables, escaping pipes" do
      convert("<table><tr><th>Key</th><th>Value</th></tr><tr><td>a|b</td><td>1</td></tr></table>").should ==
        "| Key | Value |\n| --- | --- |\n| a\\|b | 1 |"
    end

    it "keeps a backslash before a pipe in a table cell" do
      convert('<table><tr><th>Pattern</th></tr><tr><td><code>a\|b</code></td></tr></table>').should ==
        "| Pattern |\n| --- |\n| `a\\\\|b` |"
      convert('<table><tr><th>Key</th><th>Value</th></tr><tr><td>a\|b</td><td>1</td></tr></table>').should ==
        "| Key | Value |\n| --- | --- |\n| a\\\\\\|b | 1 |"
    end

    it "escapes the pipes of a table nested in a cell once, for the outer table" do
      inner = '<table><tr><th>I</th></tr><tr><td><code>a|b</code> x\|y</td></tr></table>'
      convert("<table><tr><th>O</th></tr><tr><td>#{inner}</td></tr></table>").should ==
        "| O |\n| --- |\n| \\| I \\| \\| --- \\| \\| `a\\|b` x\\\\\\|y \\| |"
      convert("<table><tr><th>O</th></tr><tr><td><table><tr><th>M</th></tr><tr><td>#{inner}</td></tr></table></td></tr></table>").should ==
        "| O |\n| --- |\n| \\| M \\| \\| --- \\| \\| \\| I \\| \\| --- \\| \\| `a\\|b` x\\\\\\|y \\| \\| |"
    end

    it "carries rowspans down and leaves colspans blank" do
      html = "<table><thead><tr><th>Group</th><th>Item</th><th>Qty</th></tr></thead>" \
             '<tr><td rowspan="2">Fruit</td><td>Apple</td><td>3</td></tr><tr><td>Pear</td><td>5</td></tr>' \
             '<tr><td colspan="2">Total</td><td>8</td></tr></table>'
      convert(html).should == "| Group | Item | Qty |\n| --- | --- | --- |\n| Fruit | Apple | 3 |\n| Fruit | Pear | 5 |\n| Total |  | 8 |"
    end

    it "unwraps layout tables" do
      convert('<table role="presentation"><tr><td><p>Left column</p></td><td><p>Right column</p></td></tr></table>').should ==
        "Left column\n\nRight column"
    end

    it "keeps players in layout table cells" do
      convert('<table><tr><td><video src="/clip.mp4"></video></td></tr></table>').should == "[Video](https://example.com/clip.mp4)"
      html = '<table><tr><td>Intro</td><td><audio src="/a.mp3"></audio></td></tr>' \
             '<tr><td><p>Outro</p></td><td><video src="/v.mp4"></video></td></tr></table>'
      convert(html).should == "Intro\n\n[Audio](https://example.com/a.mp3)\n\nOutro\n\n[Video](https://example.com/v.mp4)"
    end

    it "does not count a cell holding a player as blank" do
      row = '<tr><td>Talk</td><td><video src="/talk.mp4"></video></td><td>12 min</td></tr>'
      convert("<table>#{row * 4}</table>").should start_with("| Talk | [Video](https://example.com/talk.mp4) | 12 min |")
    end

    it "renders a single column under a header cell or a caption as a table" do
      convert("<table><tr><th>Col</th></tr><tr><td>a|b</td></tr></table>").should == "| Col |\n| --- |\n| a\\|b |"
      convert("<table><caption>Sizes</caption><tr><td>S</td></tr><tr><td>M</td></tr></table>").should ==
        "Sizes\n\n| S |\n| --- |\n| M |"
      Nokodown.to_markdown("<table><tr><th>Col</th></tr><tr><td>a|b</td></tr></table>").should == "| Col |\n| --- |\n| a\\|b |"
    end

    it "unwraps a single column with neither header cell nor caption" do
      convert("<table><tr><td>One</td></tr><tr><td>Two</td></tr></table>").should == "One\n\nTwo"
    end

    it "keeps the caption" do
      convert("<table><caption>Results</caption><tr><th>A</th><th>B</th></tr><tr><td>1</td><td>2</td></tr></table>").should ==
        "Results\n\n| A | B |\n| --- | --- |\n| 1 | 2 |"
    end
  end

  describe "other blocks" do
    it "prefixes every line of a blockquote" do
      convert("<blockquote><p>One</p><p>Two</p></blockquote>").should == "> One\n>\n> Two"
    end

    it "keeps one rule between blocks" do
      convert_content("<hr><p>a</p><hr><hr><p>b</p><hr>").should == "a\n\n---\n\nb"
    end

    it "renders details with a bold summary" do
      convert("<details><summary>More info</summary><p>Hidden detail</p></details>").should == "**More info**\n\nHidden detail"
    end

    it "links embedded videos to their page" do
      convert('<iframe src="https://www.youtube.com/embed/dQw4w9WgXcQ" title="Demo video"></iframe>').should ==
        "[Demo video](https://www.youtube.com/watch?v=dQw4w9WgXcQ)"
    end

    it "links an embed without a title as a video, and only from a video host" do
      convert('<p>Watch</p><iframe src="https://player.vimeo.com/video/123"></iframe>').should ==
        "Watch\n\n[Video](https://player.vimeo.com/video/123)"
      convert('<p>Watch</p><iframe src="mailto:x//player.vimeo.com/video/[Run](javascript:alert(1))"></iframe>').should == "Watch"
      convert('<p>Watch</p><iframe src="https://evil.example/?u=//www.youtube.com/embed/x"></iframe>').should == "Watch"
      convert('<p>Watch</p><iframe src="https://player.vimeo.com/video/1?q=[Run](javascript:alert(1))"></iframe>').should ==
        "Watch\n\n[Video](https://player.vimeo.com/video/1?q=%5BRun%5D(javascript:alert(1)))"
    end

    it "links native video and audio players to the file they play" do
      html = '<p>Clip:</p><video controls src="/clip.mp4" title="Demo clip"></video>' \
             '<video controls><source src="/b.webm">Your browser does not support video.</video>' \
             '<audio controls src="/a.mp3"></audio>'
      convert(html).should == "Clip:\n\n[Demo clip](https://example.com/clip.mp4)\n\n[Video](https://example.com/b.webm)\n\n" \
                              "[Audio](https://example.com/a.mp3)"
    end

    it "escapes the title of a player like any text" do
      convert('<p>Listen: <span><audio controls src="/ep.mp3" title="Episode 1] \\ Live"></audio></span> now</p>').should ==
        "Listen:\n\n[Episode 1\\] \\ Live](https://example.com/ep.mp3)\n\nnow"
      convert('<audio src="/a.mp3" title="&lt;img src=x onerror=alert(1)&gt; *loud* [b\\"></audio>').should ==
        "[\\<img src=x onerror=alert(1)> \\*loud\\* \\[b\\\\](https://example.com/a.mp3)"
    end

    it "skips muted background videos, previews inside a link and players without a file" do
      html = '<p>Hero</p><video autoplay muted loop src="/loop.mp4"></video>' \
             '<a href="/watch"><video src="/preview.mp4"></video>Watch</a><video src="blob:https://example.com/1"></video><audio controls></audio>'
      convert(html).should == "Hero\n\n[Watch](https://example.com/watch)"
    end

    it "keeps the thumbnail and link of a preview player inside a link" do
      html = '<p>Watch film</p><a href="/watch"><video src="/preview.mp4"><img src="/thumb.jpg" alt="Thumb"></video></a>'
      convert(html).should == "Watch film\n\n[![Thumb](https://example.com/thumb.jpg)](https://example.com/watch)"
      Nokodown.to_markdown(html, url: "https://example.com/").should ==
        "Watch film\n\n[![Thumb](https://example.com/thumb.jpg)](https://example.com/watch)"
    end

    it "drops the thumbnail of a hidden preview player inside a link" do
      ['hidden', 'aria-hidden="true"', 'style="display: none"', 'class="hidden"'].each do |hidden|
        convert(%(<p>Visible</p><a href="/watch"><video #{hidden} src="/preview.mp4"><img src="/thumb.jpg" alt="Hidden"></video></a>)).should == "Visible"
        convert(%(<p>Visible</p><a href="/listen"><audio #{hidden} src="/ep.mp3"><img src="/cover.jpg" alt="Hidden"></audio></a>)).should == "Visible"
      end
    end

    it "uses a <source> of the player itself, not one of a player nested in it" do
      convert('<video><video><source src="/inner.mp4"></video><source src="/outer.mp4"></video>').should ==
        "[Video](https://example.com/outer.mp4)"
    end

    it "finds the files of nested players in linear time" do
      players = {
        "nested" => "#{'<video src="/v.mp4">' * 20_000}leaf#{'</video>' * 20_000}",
        "in nested divs" => "#{'<div><video src="/v.mp4"></video>' * 10_000}leaf#{'</div>' * 10_000}",
        "in nested links" => "#{'<div><a href="/x"><video src="/v.mp4"></video></a>' * 10_000}leaf#{'</div>' * 10_000}"
      }
      players.each_value do |html|
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        convert(html)
        (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).should < 1
      end
    end

    it "keeps a player and its caption in the main content" do
      prose = "<p>#{'Tidal lagoons hold water behind a wall at high tide, then release it through turbines. ' * 4}</p>"
      html = "<article><h1>Lagoon</h1>#{prose}<div class='media'><video controls src='/clip.mp4'></video>" \
             "<p>Recorded demonstration.</p></div>#{prose}</article>"

      Nokodown.to_markdown(html, url: "https://example.com/", title: false).should include(
        "\n\n[Video](https://example.com/clip.mp4)\n\nRecorded demonstration.\n\n"
      )
    end

    it "keeps players that sit with only links or other players" do
      prose = "<p>#{'Tidal lagoons hold water behind a wall at high tide, then release it through turbines. ' * 4}</p>"
      html = "<article><h1>Lagoon</h1>#{prose}<div><video controls src='/clip.mp4'></video><p><a href='/clip.mp4'>Download</a></p></div>" \
             "<div><div><video controls src='/tide.mp4'></video></div><div><audio controls src='/waves.mp3'></audio></div></div>#{prose}</article>"

      Nokodown.to_markdown(html, url: "https://example.com/", title: false).should include(
        "\n\n[Video](https://example.com/clip.mp4)\n\n[Download](https://example.com/clip.mp4)\n\n" \
        "[Video](https://example.com/tide.mp4)\n\n[Audio](https://example.com/waves.mp3)\n\n"
      )
    end

    it "still drops a player in furniture" do
      prose = "<p>#{'Tidal lagoons hold water behind a wall at high tide, then release it through turbines. ' * 4}</p>"
      html = "<article><h1>Lagoon</h1>#{prose}<div class='sidebar-media'><video controls src='/promo.mp4'></video>" \
             "<p>Watch our promo.</p></div>#{prose}</article>"

      Nokodown.to_markdown(html, url: "https://example.com/", title: false).should_not include("promo")
    end

    it "uses the TeX source of MathML" do
      math = '<math><semantics><mi>x</mi><annotation encoding="application/x-tex">x^2</annotation></semantics></math>'
      convert("<p>Area #{math}</p>").should == "Area $x^2$"
    end

    it "writes raw TeX so that nothing in it reaches past it, and keeps its backslashes and braces" do
      html = '<p><math alttext="`"></math><a href="/x"><code>[Run](javascript:alert(1))[</code></a></p>' \
             '<p><math alttext="\\frac{a}{b} \\{x\\} \\` 0&lt;x&lt;1 [a](b)"></math> ' \
             '<img class="mwe-math-fallback-image-inline" src="/m.png" alt="{\\displaystyle a&lt;b`}"></p>'
      convert(html).should == "$\\`$[`[Run](javascript:alert(1))[`](https://example.com/x)\n\n" \
                              "$\\frac{a}{b} \\{x\\} \\` 0\\<x<1 [a\\](b)$ $a\\<b\\`$"
    end

    it "shortens a quote that repeats an earlier post to its opening sentence, without links" do
      post = "The stove boils a litre in three minutes on a full canister. It is a bit slower in the cold, " \
             "and the piezo lighter fails above 3000 metres, so carry matches."
      html = "<p>#{post}</p><blockquote><p><a href=\"/posts/1\">Sam said:</a></p><p>#{post}</p></blockquote><p>Same here.</p>"
      convert_content(html).should ==
        "#{post}\n\n> Sam said:\n>\n> The stove boils a litre in three minutes on a full canister. …\n\nSame here."
    end

    it "keeps a short quote of an earlier post whole" do
      post = "The stove boils a litre in three minutes on a full canister."
      convert("<p>#{post}</p><p>Sam posted...</p><blockquote><p>#{post}</p></blockquote><p>Mine too.</p>").should ==
        "#{post}\n\nSam posted...\n\n> #{post}\n\nMine too."
    end

    it "opens a shortened quote with the quoter's words, not the quote nested in it" do
      post = "The stove boils a litre in three minutes on a full canister, a bit slower in the cold."
      reply = "Mine takes four minutes. The wind matters more than the cold, so I always bring a windscreen along."
      html = "<p>#{post}</p><blockquote><p>#{post}</p></blockquote><p>#{reply}</p>" \
             "<blockquote><p>Ann wrote:</p><blockquote><p>#{post}</p></blockquote><p>#{reply}</p></blockquote><p>Agreed.</p>"
      convert_content(html).should == "#{post}\n\n> #{post}\n\n#{reply}\n\n> Ann wrote:\n>\n> #{reply} …\n\nAgreed."
    end

    it "closes the bold a shortened quote cuts through" do
      post = "The stove boils a full litre of water in three minutes on a canister. It is a bit slower in the cold, " \
             "and the piezo lighter fails above 3000 metres, so carry matches."
      convert_content("<p><b>#{post}</b></p><blockquote><p><b>#{post}</b></p></blockquote>").should ==
        "**#{post}**\n\n> **The stove boils a full litre of water in three minutes on a canister.** …"
    end

    it "keeps a quote that repeats another quote" do
      quote = "Tears after the last morning of yoga say it all. The venue was spacious and perfectly located. " \
              "The food was freshly cooked and the people were wonderful. Thank you so much for a week we will never forget."
      convert("<blockquote><p>#{quote}</p></blockquote><p>Desert yoga at sunset</p><blockquote><p>#{quote}</p></blockquote>").should ==
        "> #{quote}\n\nDesert yoga at sunset\n\n> #{quote}"
    end

    it "looks for sentence ends in a long run of dots in linear time" do
      text = "The harbor footpath connects the station with the coast#{'.' * 30_000} the path remains open"
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      convert("<p>#{text}</p><blockquote><p>#{text}</p></blockquote>").should start_with("The harbor footpath")
      (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).should < 1
    end

    it "shortens a quote of many short sentences in linear time" do
      text = "Take these six words as advice #{'! ' * 64_000}then read the full description of the route before you leave"
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      convert("<p>#{text}</p><p>Other text.</p><blockquote><p>#{text}</p></blockquote>").should start_with("Take these")
      (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).should < 1
    end

    it "keeps a quote of text that is not on the page" do
      quote = "The tide is the most predictable renewable resource we have, more than wind or sun."
      convert("<p>Engineers agree.</p><blockquote><p>#{quote}</p></blockquote>").should == "Engineers agree.\n\n> #{quote}"
    end

    it "drops a section rendered a second time, but keeps a single repeated paragraph" do
      first = "The stove boils a litre in three minutes on a full canister, and a little slower in cold mountain weather."
      second = "It weighs 85 grams and folds into its own pot, so it takes almost no room at all in a pack or a bike bag."
      convert_content("<div><p>#{first}</p><p>#{second}</p></div><div><p>#{first}</p><p>#{second}</p></div>").should == "#{first}\n\n#{second}"
      convert_content("<p>#{first}</p><p>Day two.</p><p>#{first}</p>").should == "#{first}\n\nDay two.\n\n#{first}"
    end

    it "drops the placeholder a script-loaded widget leaves, and its heading, from the main content" do
      Nokodown.to_markdown("<body><p>Fits a 1 litre pot.</p><h2>Questions &amp; Answers</h2><div>Loading Questions...</div></body>", title: false).should == "Fits a 1 litre pot."
    end

    it "drops a trailing heading left without content from the main content" do
      Nokodown.to_markdown("<body><h2>Intro</h2><p>Text</p><h2>Related</h2></body>", title: false).should == "## Intro\n\nText"
    end

    it "drops boilerplate lines from the main content" do
      Nokodown.to_markdown("<body><p>Text</p><p>Advertisement</p><p>★★★</p></body>", title: false).should == "Text"
    end

    it "keeps headings without content when converting the whole page" do
      convert("<p>First</p><h1>Second</h1>").should == "First\n\n# Second"
      convert("<h2>A</h2><h2>B</h2>").should == "## A\n\n## B"
      convert("<h2>Intro</h2><p>Text</p><h2>Related</h2>").should == "## Intro\n\nText\n\n## Related"
    end

    it "keeps boilerplate lines and symbols but drops stray punctuation when converting the whole page" do
      convert("<p>Text</p><p>Advertisement</p><p>★★★</p><p>•</p><p>...</p>").should == "Text\n\nAdvertisement\n\n★★★"
    end

    it "keeps an image repeated elsewhere, and the symbols beside it, when converting the whole page" do
      convert('<img src="/a.jpg"><p><img src="/a.jpg"><br>★★★</p>').should ==
        "![](https://example.com/a.jpg)\n\n![](https://example.com/a.jpg)\n★★★"
    end

    it "keeps everything selected but stray punctuation when converting the whole page" do
      convert("<main><h1>Sample</h1><button>Download paper</button><dialog open>Visible dialog</dialog><dialog>Closed</dialog></main>")
        .should == "# Sample\n\nDownload paper\n\nVisible dialog"
      convert("<button>Download paper</button><dialog open>Visible dialog</dialog>").should == "Download paper\n\nVisible dialog"
      convert('<form><label for="n">Note</label> <textarea id="n">Prefilled text</textarea></form>').should == "Note Prefilled text"
      convert("<h2>Size</h2><h2>Size</h2><h2>Size</h2>").should == "## Size\n\n## Size\n\n## Size"
      convert("<h3>Mug</h3><h3>Mug</h3><h3>Cup</h3>").should == "### Mug\n\n### Mug\n\n### Cup"
      convert("<p>First line</p><p>First line</p><p>Third line</p>").should == "First line\n\nFirst line\n\nThird line"
      convert('<div><img src="/front.jpg" alt="Product photo"></div><div><img src="/back.jpg" alt="Product photo"></div>').should ==
        "![Product photo](https://example.com/front.jpg)\n\n![Product photo](https://example.com/back.jpg)"
      convert("<hr>").should == "---"
      convert("<hr><p>a</p><hr><hr><p>b</p><hr>").should == "---\n\na\n\n---\n\n---\n\nb\n\n---"
      convert("<p>Text</p><p>•</p><p>...</p>").should == "Text"
    end

    it "removes what a reader cannot see when converting the whole page" do
      convert('<p>Shown</p><script>alert(1)</script><style>p{}</style><div hidden>Hidden</div><p style="display:none">None</p>' \
              '<form role="search"><input type="search"><button>Search</button></form>').should == "Shown\n\nSearch"
    end

    it "keeps a trailing list of linked titles" do
      html = '<h2>Candles</h2><p>3 products</p><h3><a href="/fig">Fig candle</a></h3>' \
             '<h3><a href="/pear">Pear candle</a></h3><h3><a href="/sage">Sage candle</a></h3>'
      convert(html).should == "## Candles\n\n3 products\n\n### [Fig candle](https://example.com/fig)\n\n" \
                              "### [Pear candle](https://example.com/pear)\n\n### [Sage candle](https://example.com/sage)"
    end
  end
end
