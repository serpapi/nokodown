# frozen_string_literal: true

RSpec.describe Nokodown::Pruner do
  def content(html)
    root = Nokolexbor::HTML("<body><div class='story'>#{html}</div></body>").at_css("div.story")
    Nokodown::Dom.assign_keys(root)
    root
  end

  # The node objects an object holds, counted without the garbage
  # collector, which keeps short-lived ones for longer on some Rubies.
  def held_nodes(object)
    require "objspace"
    seen = {}.compare_by_identity
    stack = [object]
    nodes = 0
    until stack.empty?
      held = stack.pop
      next if seen[held] || held.is_a?(Module)

      seen[held] = true
      next nodes += 1 if held.is_a?(Nokolexbor::Node)

      ObjectSpace.reachable_objects_from(held).each do |child|
        stack << child unless child.is_a?(ObjectSpace::InternalObjectWrapper)
      end
    end
    nodes
  end

  let(:story) do
    "<p>The harbor bridge reopened to traffic on Tuesday, three weeks after inspectors found cracked bearings.</p>" \
      "<p>Crews replaced six bearings and resurfaced both ramps, finishing four days early in the dry weather.</p>"
  end
  let(:teasers) do
    headlines = ["School board approves a new budget for next year", "Fishing season opens two weeks earlier than planned"]
    headlines.map do |headline|
      "<div class='card'><img src='/img/story.jpg' alt=''><h3><a href='/news/story'>#{headline}</a></h3></div>"
    end.join
  end
  let(:cards) do
    ["Cirrus Trail 3", "Scree Runner"].map do |name|
      "<div class='card'><img src='/img/shoe.jpg' alt=''><h3><a href='/products/shoe'>#{name}</a></h3>" \
        "<span>$129.00</span> <span>In stock, ships tomorrow</span></div>"
    end.join
  end

  describe "#conditional_share and #removed_link_share" do
    it "measure how much text conditional cleaning kept and how much of what it removed was links" do
      root = content(story + teasers)
      seen = Nokodown::Dom.text(root).length
      pruner = described_class.new([root], :article).call

      Nokodown::Dom.text(root).should_not include("School board")
      pruner.conditional_share.should == Nokodown::Dom.text(root).length.fdiv(seen)
      pruner.removed_link_share.should == 1.0
    end

    it "report that everything was kept when conditional cleaning did not run" do
      pruner = described_class.new([content(story + teasers)], :page).call

      pruner.conditional_share.should == 1.0
      pruner.removed_link_share.should == 0.0
    end
  end

  describe "page pruning" do
    let(:urls) { Nokodown::UrlResolver.new("https://example.com/page") }

    it "keeps a line of names that links to the page itself among names without links" do
      authors = "<p>By <a href='/page'>Ana Ruiz</a>, Ben Ode, <a href='/people/cole'>Cy Cole</a>, Dee Fox and " \
                "<a href='/people/lin'>Eve Lin</a></p>"
      root = content(story * 2 + authors)

      described_class.new([root], :page, urls: urls).call

      Nokodown::Dom.text(root).should include("Ben Ode, Cy Cole, Dee Fox")
    end

    it "keeps links that a sentence names" do
      plans = "<span><a href='/plans/standard'>Standard</a>, <a href='/plans/premium'>Premium</a> or " \
              "<a href='/plans/gold'>Gold</a></span>"
      root = content(story + "<div>Want a discount? Become a member by purchasing #{plans}!</div>")

      described_class.new([root], :page, urls: urls).call

      Nokodown::Dom.text(root).should include("purchasing Standard, Premium or Gold!")
    end

    it "keeps links that a sentence names when one of them leads to the page itself" do
      allergens = "<em><a href='/page'>peanuts</a>, <a href='/milk'>milk</a>, <a href='/egg'>eggs</a></em>"
      root = content(story + "<p>This product contains the following allergens: #{allergens}.</p>")

      described_class.new([root], :page, urls: urls).call

      Nokodown::Dom.text(root).should include("allergens: peanuts, milk, eggs.")
    end

    it "drops the whole box of links around a menu that links to the page itself" do
      tags = "Tagged: <a href='/tags/tide'>Tide</a>, <a href='/page'>Energy</a>, <a href='/tags/sea'>Sea</a>"
      meta = "<div><a href='/c/coast'>Coastal engineering</a> <a href='/c/power'>Renewable power</a> " \
             "<span>#{tags}</span></div>"
      root = content((story + meta) * 3)

      described_class.new([root], :page, urls: urls).call

      Nokodown::Dom.text(root).should include("The harbor bridge reopened")
      ["Coastal engineering", "Tide", "Sea"].each { |noise| Nokodown::Dom.text(root).should_not include(noise) }
    end

    it "drops the tags of a post's meta line that link to the page itself" do
      tags = "<span>Tagged <a href='/tags/arizona'>Arizona</a>, <a href='/tags/art'>art</a>, " \
             "<a href='/page'>Jeep</a>, <a href='/tags/navajo'>Navajo</a></span>"
      meta = "<footer><span>Posted in <a href='/c/days'>Days in My Life</a>, " \
             "<a href='/c/travels'>Travels with Maria</a></span> | #{tags} | " \
             "<a href='/post#comments'>6 Comments</a></footer>"
      root = content("<article><h2>A rug from Arizona</h2>#{story}#{meta}</article>" * 3)

      described_class.new([root], :page, urls: urls).call

      Nokodown::Dom.text(root).should include("The harbor bridge reopened")
      ["Jeep", "Navajo"].each { |noise| Nokodown::Dom.text(root).should_not include(noise) }
    end

    it "keeps a run of cards whose category lines link to the page itself" do
      terms = "<span><a href='/page'>2024</a>, <a href='/c/budget'>Commission on planning, budget and finance</a>, " \
              "<a href='/c/minutes'>Minutes</a></span>"
      cards = (1..5).map do |number|
        "<article><div><header><p>#{terms}</p><h2><a href='/minutes/#{number}'>Minutes #{number}</a></h2>" \
          "<ul><li>07.01.2025</li><li><a href='/author/admin'>Admin</a></li></ul></header>" \
          "<p><a href='/minutes/#{number}'>Continue reading</a></p></div></article>"
      end
      root = content("<h1>2024</h1>#{story}#{cards.join}")

      described_class.new([root], :page, urls: urls).call

      ["Minutes 1", "Minutes 5", "Admin"].each { |kept| Nokodown::Dom.text(root).should include(kept) }
      Nokodown::Dom.text(root).should_not include("Commission on planning")
    end

    it "keeps a row of cards that each link around their blocks, one of them to the page itself" do
      cards = { "/page" => ["26%", "This item exactly", "£675"], "/hss" => ["7%", "Player II HSS", "£699"],
                "/mn" => ["5%", "Player II MN", "£695"] }.map do |href, (share, name, price)|
        "<div><a href='#{href}'><div>#{share}</div><div>bought</div><div>#{name}</div><div>#{price}</div></a></div>"
      end
      root = content("#{story}<h2>Alternatives</h2><div>#{cards.join}</div>")

      described_class.new([root], :page, urls: urls).call

      ["This item exactly", "Player II HSS", "£695"].each { |kept| Nokodown::Dom.text(root).should include(kept) }
    end

    it "keeps type signatures that name the page itself" do
      interfaces = "<dl><dt>All Implemented Interfaces:</dt><dd><a href='/io/Serializable'>Serializable</a>, " \
                   "<a href='/lang/Comparable'>Comparable</a>&lt;<a href='/page'>UUID</a>&gt;</dd></dl>"
      output = "<h4>type <a href='/ops/Add#Output'>Output</a> = <a href='/page'>Complex</a>&lt;" \
               "<a href='/f32'>f32</a>&gt;</h4>"
      root = content("#{story}#{interfaces}#{output}")

      described_class.new([root], :page, urls: urls).call

      ["Serializable, Comparable<UUID>", "Output = Complex<f32>"].each do |kept|
        Nokodown::Dom.text(root).should include(kept)
      end
    end

    it "keeps a task list and a paragraph of links that link to the page itself" do
      tasks = %w[page two three].map do |slug|
        "<li><input type='checkbox'> <a href='/#{slug}'>Confirm that release step #{slug} is complete</a></li>"
      end
      items = "<p><b>Includes 3 items:</b> <a href='/page'>Game</a>, <a href='/dlc1'>Expansion one</a>, " \
              "<a href='/dlc2'>Expansion two</a></p>"
      root = content("#{story}<ul>#{tasks.join}</ul>#{items}")

      described_class.new([root], :page, urls: urls).call

      ["release step two", "Expansion one"].each { |kept| Nokodown::Dom.text(root).should include(kept) }
    end

    it "keeps a sitemap's list of pages under its heading or paragraph when it lists the page itself" do
      pages = { "/about" => "About", "/office" => "Commercial: Manhattan, NY – Executive Office",
                "/page" => "Sitemap" }.map do |href, name|
        "<li class='page_item'><a href='#{href}'>#{name}</a></li>"
      end
      ["<h2>Pages</h2>", "<p>Find every page of the site below.</p>"].each do |lead|
        root = content("#{story}#{lead}<ul class='wsp-pages-list'>#{pages.join}</ul>")

        described_class.new([root], :page, urls: urls).call

        ["About", "Executive Office"].each { |kept| Nokodown::Dom.text(root).should include(kept) }
      end
    end

    it "keeps a wiki's list of all its pages, the page itself among them" do
      topics = (1..30).map { |number| "<li><a href='/topic#{number}'>WebTopic#{number}</a></li>" }
      topics[20] = "<li><a href='/page'>WebTopicList</a></li>"
      root = content("<ul>#{topics.join}</ul>#{story}")

      described_class.new([root], :page, urls: urls).call

      Nokodown::Dom.text(root).should include("WebTopic30")
    end

    it "counts the text of a sentence once for all the groups of links it names" do
      group = "<span><a href='/one'>One</a>, <a href='/two'>Two</a>, <a href='/three'>Three</a></span>"
      root = content("#{story}<p>Choose among these options: #{([group] * 2000).join(" ")}</p>")
      started = Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID)

      described_class.new([root], :page, urls: urls).call

      (Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID) - started).should < 1
      Nokodown::Dom.text(root).should include("Choose among these options: One, Two, Three")
    end

    it "judges a list once however many of its links lead to the page itself" do
      entries = (1..500).map { |number| "<li><a href='/page'>Item #{number}</a> (#{number})</li>" }.join
      root = content("#{story}<div><ul>#{entries}</ul></div>")
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      described_class.new([root], :page, urls: urls).call

      (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).should < 1
    end

    it "judges a table once however many of its rows link to the page itself" do
      row = "<tr><td><a href='/page'>X</a></td><td><a href='/a'>A</a></td><td><a href='/b'>B</a></td></tr>"
      root = content("#{story}<table>#{row * 500}</table>")
      started = Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID)

      described_class.new([root], :page, urls: urls).call

      (Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID) - started).should < 1
    end
  end

  describe "secondary regions" do
    it "removes adjacent ones and those nested in kept elements" do
      root = content("#{story}<div class='comments'><p>First!</p></div><div class='tags'><a href='/t/bridges'>bridges</a></div>" \
                     "<div class='wrap'><p>Crews worked nights to finish early.</p><div class='popular'><p>Most read today</p></div></div>")
      described_class.new([root], :article, conditional: false).call
      text = Nokodown::Dom.text(root)

      ["First!", "bridges", "Most read today"].each { |noise| text.should_not include(noise) }
      text.should include("Crews worked nights")
    end
  end

  describe "stray lines and boilerplate text" do
    it "measures them after squishing, so indentation does not hide them" do
      pad = "\n#{' ' * 150}\t\n"
      root = content("#{story}<div>#{pad}Published on March 3, 2024#{pad}</div><span>#{pad}Advertisement#{pad}</span>" \
                     "<p>#{pad}Follow us on Twitter and Facebook for updates.#{pad}</p>" \
                     "<table><tr><td><div>Updated 4 March 2024</div></td></tr></table>")
      described_class.new([root], :article, conditional: false).call
      text = Nokodown::Dom.text(root)

      ["Published on", "Advertisement", "Follow us"].each { |noise| text.should_not include(noise) }
      text.should include("Updated 4 March 2024")
      text.should include("Crews replaced six bearings")
    end

    it "drops the date of a short reply, and not the reply in a block of its own beside it" do
      root = content("#{story}<div class='note'><div class='when'>Posted March 3, 2024</div><div class='words'>Did you oil the pan first?</div></div>" \
                     "<div class='note'><span class='when'>posted 2 years ago</span><p>Thank you!</p></div>" \
                     "<div class='note'><p>Follow us on Twitter</p>\n<p>We post a new recipe there each Friday.</p></div>")
      described_class.new([root], :article, conditional: false).call
      text = Nokodown::Dom.text(root)

      ["Did you oil the pan first?", "Thank you!", "We post a new recipe there each Friday."].each { |reply| text.should include(reply) }
      ["Posted March 3", "posted 2 years ago", "Follow us"].each { |stamp| text.should_not include(stamp) }
    end

    it "counts a sentence in a list item, a quote or a definition, with its closing quote or bracket" do
      root = content("#{story}<ul><li>Posted March 3, 2024 <ul><li>Did you oil the pan first?</li></ul></li></ul>" \
                     "<div class='note'><span>Posted March 4, 2024</span><blockquote>It worked for me too (twice!)</blockquote></div>" \
                     "<div class='note'><span>Posted March 5, 2024</span><dl><dd>We said: “wait a day.”</dd></dl></div>")
      described_class.new([root], :article, conditional: false).call
      text = Nokodown::Dom.text(root)

      ["Did you oil the pan first?", "It worked for me too (twice!)", "We said: “wait a day.”"].each { |reply| text.should include(reply) }
    end

    it "takes a date line with what is no block or no sentence of two words" do
      root = content("#{story}<div class='note'><span>Posted March 3, 2024</span> <span>Did you oil the pan first?</span></div>" \
                     "<div class='note'><div>Posted March 4, 2024</div><div>A b c d.</div></div>")
      described_class.new([root], :article, conditional: false).call
      text = Nokodown::Dom.text(root)

      ["Did you oil", "A b c d", "Posted March"].each { |part| text.should_not include(part) }
    end

    it "reads a date line over thousands of empty blocks in time linear in their number" do
      blocks = "<div></div>" * 30_000
      nested = "<div class='note'>" * 40 + "<span>Posted March 3, 2024</span>#{blocks}<div>Did you oil the pan first?</div>" + "</div>" * 40
      root = content("#{story}#{nested}")
      pruner = described_class.new([root], :article, conditional: false)
      started = Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID)
      pruner.send(:remove_stray_lines, root)

      (Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID) - started).should < 3
      Nokodown::Dom.text(root).should include("Did you oil the pan first?")
    end

    it "keeps the reply when the lines are read tag by tag" do
      root = content("#{story}<div class='note'><div class='when'>Posted March 3, 2024</div><div class='words'>Did you oil the pan first?</div></div>" \
                     "<div class='note'><div>Published on March 3, 2024</div><div>8 min read</div></div>")
      described_class.new([root], :article).send(:remove_stray_lines, root)
      text = Nokodown::Dom.text(root)

      text.should include("Did you oil the pan first?")
      ["Posted March 3", "Published on", "8 min read"].each { |part| text.should_not include(part) }
    end

    it "keeps the reply when a whole page is converted" do
      replies = "<div class='note'><div><span>posted 2 years ago</span></div><div>What causes pitting in cast iron?</div></div>" \
                "<div class='note'><p>Follow us on Twitter</p>\n<p>We post a new recipe there each Friday.</p></div>"
      html = "<html><head><title>Bridge</title></head><body><main><h1>Bridge</h1>#{story}#{replies}#{story.sub('Crews', 'Then crews')}</main></body></html>"
      markdown = Nokodown.to_markdown(html, url: "https://example.com/bridge")

      markdown.should include("What causes pitting in cast iron?")
      markdown.should include("We post a new recipe there each Friday.")
      markdown.should_not include("posted 2 years ago")
      markdown.should_not include("Follow us")
    end

    it "drops a date line written over several blocks, with what is not a sentence of its own" do
      root = content("#{story}<div class='note'><div>Published on March 3, 2024</div><div>8 min read</div><div>Kitchen news</div></div>" \
                     "<div class='note'><div>Updated on March 5, 2024.</div> By the desk</div>" \
                     "<div class='note'><div>Posted March 7, 2024</div><div>9 p.m.</div></div><p>Posted on March 9, 2024 by the news desk.</p>")
      described_class.new([root], :article, conditional: false).call
      text = Nokodown::Dom.text(root)

      ["8 min read", "Kitchen news", "By the desk", "9 p.m.", "news desk", "March"].each { |part| text.should_not include(part) }
      text.should include("Crews replaced six bearings")
    end

    it "reads the text and links of an element holding many buttons once" do
      buttons = "<p>Useful prose of a section, with details.</p><a class='btn' href='/buy'>Buy now</a>" * 50
      root = content("#{story}#{buttons}")
      reads = Hash.new(0)
      Nokodown::Dom.stub(:text).and_wrap_original do |original, node|
        reads[:root] += 1 if node == root
        original.call(node)
      end
      Nokolexbor::Node.any_instance.stub(:css).and_wrap_original do |original, *args|
        reads[:links] += 1 if original.receiver == root && args == ["a[href]"]
        original.call(*args)
      end
      described_class.new([root], :article, conditional: false).send(:remove_calls_to_action, root)
      reads.should == { root: 1, links: 1 }
      root.css("a").size.should == 0
    end

    it "keeps no node objects for the links of each card it has read" do
      button = "<a class='btn' href='/buy'>Buy now</a>"
      groups = (1..5).map { |g| "<div>#{button}" * 20 + (1..100).map { |i| "<a href='/g#{g}/#{i}'>l#{i}</a> " }.join + "</div>" * 20 }
      root = content("#{story}#{groups.join}")
      pruner = described_class.new([root], :article, conditional: false)
      before = held_nodes(pruner)
      pruner.send(:remove_calls_to_action, root)
      (held_nodes(pruner) - before).should < 1000
      root.css("a.btn").size.should == 5
    end

    it "tells that a button is not a card's only link from the first few links that lead elsewhere" do
      contents = (1..100).map { |i| "<a href='#part#{i}'>Part #{i}</a> " }.join
      buttons = (1..50).map { |i| "<p>Useful prose of a section, with details.</p><a class='btn' href='/buy#{i}'>Buy now</a>" }.join
      root = content("#{story}<div>#{contents}#{buttons}</div>")
      pruner = described_class.new([root], :article, conditional: false)
      reads = 0
      pruner.stub(:destination).and_wrap_original { |original, link| reads += 1; original.call(link) }
      pruner.send(:remove_calls_to_action, root)
      reads.should < 500
      root.css("a.btn").size.should == 50
      root.css("a[href^='#']").size.should == 100
    end

    it "stops reading a card's links at the first one that leads elsewhere than the button" do
      fragments = "<a href='#s#{'x' * 1000}'></a>" * 10
      root = content("#{story}<div><a href='/other'>Other</a>#{fragments}<a class='btn' href='/buy'>Buy now</a></div>")
      pruner = described_class.new([root], :article, conditional: false)
      long = 0
      pruner.stub(:destination).and_wrap_original { |original, link| long += 1 if link["href"].size > 1000; original.call(link) }
      pruner.send(:remove_calls_to_action, root)
      long.should == 0
      root.css("a.btn").size.should == 0
    end

    it "reads no text in a table when looking for stray lines" do
      root = content("#{story}<table><tr><td><span><span>Updated 4 March 2024</span></span></td></tr></table><div>Published on March 3, 2024</div>")
      read = []
      Nokodown::Dom.stub(:squishes_longer?).and_wrap_original { |original, text, limit| read << text; original.call(text, limit) }
      described_class.new([root], :article, conditional: false).send(:remove_stray_lines, root)

      read.grep(/Updated/).should be_empty
      Nokodown::Dom.text(root).should include("Updated 4 March 2024")
      Nokodown::Dom.text(root).should_not include("Published on")
    end
    it "finds the blocks in thousands of tables in linear time" do
      rows = "<tr><td><span>cell</span></td><td>Updated 4 March 2024</td></tr>" * 10
      root = content("#{story}#{"<table>#{rows}</table>" * 2000}")
      pruner = described_class.new([root], :article, conditional: false)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      pruner.send(:remove_stray_lines, root)
      (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).should < 1
      root.css("table").size.should == 2000
    end
  end

  describe "related links" do
    it "removes a paragraph of headlines, and searches only paragraphs with an element for links" do
      root = content("#{story}<p><a href='/a'>First story</a> | <a href='/b'>Second story</a></p>" \
                     "<p>Plain text with no element in it at all.</p>")
      searched = []
      Nokolexbor::Node.any_instance.stub(:css).and_wrap_original do |original, selector|
        searched << Nokodown::Dom.text(original.receiver) if selector == "a[href]"
        original.call(selector)
      end
      described_class.new([root], :article, conditional: false).send(:remove_related_links, root)
      searched.uniq.should == ["First story | Second story"]
      text = Nokodown::Dom.text(root)

      text.should_not include("First story")
      text.should include("Plain text with no element")
      text.should include("Crews replaced six bearings")
    end
  end

  describe "calls to action" do
    it "removes buttons of each holder tag, nested ones too, finding them with one XPath query" do
      root = content("#{story}<div class='btn-primary'><a class='button' href='/buy'>Buy now</a></div>" \
                     "<p><span class='cta'>Sign up</span></p><p class='btn'>Book a demo</p>" \
                     "<p>Read the <a class='btn-link' href='/report'>full report</a> online.</p>")
      root.should_not_receive(:css)
      described_class.new([root], :article, conditional: false).send(:remove_calls_to_action, root)
      text = Nokodown::Dom.text(root)

      ["Buy now", "Sign up", "Book a demo"].each { |noise| text.should_not include(noise) }
      text.should include("Read the full report online.")
      text.should include("Crews replaced six bearings")
    end
  end

  describe "#button?" do
    it "reads the button words in the class or id in any case, without downcasing them" do
      root = content("<a class='Hero BTN-Primary'>a</a><span id='mainCTA' class='Btn'>b</span><a class='lead'>c</a>" \
                     "<span id='notes'>d</span><p class='bt' id='n'>e</p><a class='button-link'>f</a><b role='button'>g</b>")
      pruner = described_class.new([root], :article, conditional: false)
      downcased = 0
      trace = TracePoint.new(:c_call) { |point| downcased += 1 if point.method_id == :downcase }
      quiet = trace.enable { root.css("a.lead, span#notes, p.bt").map { |node| pruner.send(:button?, node) } }

      quiet.should == [false, false, false]
      downcased.should == 0
      root.element_children.map { |node| pruner.send(:button?, node) }.should == [true, true, false, false, false, false, true]
    end
  end

  describe "copyright lines" do
    def pruned(html)
      root = content(html)
      described_class.new([root], :page).call
      Nokodown::Dom.text(root)
    end

    it "keeps clauses numbered (c)" do
      clause = "<p>(c) to allow the landlord access to the flat for repairs</p>"
      pruned(story + clause).should end_with(Nokodown::Dom.text(content(clause)))
      pruned("#{story}<p>(c) 2024 Acme Inc.</p>").should_not include("Acme")
    end

    it "keeps a notice's words that a sentence names" do
      line = "<p>Since 2000 a publisher need not print <i>all rights reserved</i> in a book for the copyright to hold, " \
             "because every country that signed the Buenos Aires Convention has also joined the Berne Convention, " \
             "which needs no notice at all.</p>"
      pruned(story + line).should end_with(Nokodown::Dom.text(content(line)))
      credit = "<p>Photo by Jo Pine for the Harbor Herald. <span>© 2024 Acme</span></p>"
      pruned(story + credit).should_not include("Acme")
    end
  end

  describe "article pruning with conditional cleaning off" do
    let(:html) do
      "<p class='byline'>By Jo Pine</p>#{story}#{cards}" \
        "<h2>Related reading</h2><ul><li><a href='/guides/fit'>How to choose trail running shoes that fit</a></li>" \
        "<li><a href='/guides/plates'>Do you need a rock plate in your trail shoes?</a></li></ul>" \
        "<div><a href='/men'>Men</a> <a href='/women'>Women</a> <a href='/sale'>Sale</a></div>"
    end

    it "keeps the linky cards that conditional cleaning removes" do
      cleaned = content(html)
      described_class.new([cleaned], :article).call
      Nokodown::Dom.text(cleaned).should_not include("Cirrus Trail 3")

      root = content(html)
      described_class.new([root], :article, conditional: false).call
      Nokodown::Dom.text(root).should include("Cirrus Trail 3")
      Nokodown::Dom.text(root).should include("$129.00 In stock, ships tomorrow")
    end

    it "still drops the byline, the box of related links and the navigation" do
      root = content(html)
      described_class.new([root], :article, conditional: false).call
      text = Nokodown::Dom.text(root)

      ["Jo Pine", "Related reading", "How to choose", "Women"].each { |noise| text.should_not include(noise) }
    end
  end
end
