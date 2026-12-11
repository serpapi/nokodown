# frozen_string_literal: true

require "uri"

module Nokodown
  # Finds blocks of teaser cards for pages like this one ("Similar threads",
  # "You may also like"): runs of same-shaped items, most linking to a page
  # with this page's path but for its last segment. Found once the content
  # is located, dropped from it once it is cleaned.
  class Teasers
    Run = Struct.new(:parent, :items, :targets, :chars)
    Block = Struct.new(:nodes, :title, :alike, :below, :chars, :pictured, :all_alike, :items)
    Card = Struct.new(:node, :headings, :title_links, :link)
    Walk = Struct.new(:node, :passed, :stack, :title)
    # The node around a block's cards, dropped once nothing but its title is left in it.
    Wrapper = Struct.new(:title)

    MIN_ITEMS = 3
    MAX_ITEMS = 24
    MAX_ITEM_CHARS = 400
    DISTINCT_SHARE = 0.8
    RICH_SHARE = 0.5
    RICH_TEXT = 10
    SIBLING_SHARE = 0.6
    COMMON_SHARE = 0.8
    MIN_COMMON = 10
    SLACK = 40
    SEPARATOR = 2
    MAX_TITLE = 60
    MAX_HEADING = 100
    MIN_TEXT_BEFORE = 60
    MIN_PROSE = 20
    PROSE = %w[p blockquote].freeze
    NOT_PROSE = "h1, h2, h3, h4, h5, h6, [role=heading], ul, ol, dl, table, form, nav"
    # A post's own body: WordPress, Squarespace, Forem, GitHub and others.
    BODY_CLASS = /
      (?:\A|\s)(?:(?:entry|post|page|article|story|blog-post)[-_]?(?:content|body|text)|article__(?:content|body)|
      e-content|wp-block-post-content|crayons-article__body|markdown-body|gh-content|post-full-content)(?:\s|\z)
    /x.freeze
    # A forum post's own body: XenForo, Discourse, phpBB, vBulletin, Invision, MyBB, Flarum, Vanilla, SMF.
    POST_CLASS = /
      (?:\A|\s)(?:message-(?:body|content|userContent)|bbWrapper|cooked|post_?body|postcontent|post-message|
      Post-body|ipsType_richText|ipsComment_content|userContent|js-post__content-text|inner|messageContent)(?:\s|\z)
    /x.freeze
    POST_PROPS = %w[articleBody text].freeze
    POST_ROLES = %w[post/content commentContent].freeze
    INDEX = /\Aindex\.\w+\z/i.freeze
    LATER_PAGE = /\A(?:page|post)[-_]?\d+\z/i.freeze
    # Titles that say the cards lead to other pages: "Similar threads", "You may also like".
    TEASER_TITLE = /
      \A(?:(?:other\s)?(?:similar|related)\s(?:threads?|topics?|posts?|articles?|stories|products?|items?|reading|news)|
      you\s(?:may|might)\s(?:also\s)?like|read\snext|more\slike\sthis)[\s.:!…]*\z
    /xi.freeze
    TEASER_PHRASE = /
      (?:similar|related)\p{Space}+(?:threads?|topics?|posts?|articles?|stories|products?|items?|reading|news)|
      you\p{Space}+m(?:ay|ight)\p{Space}+(?:also\p{Space}+)?like|read\p{Space}+next|more\p{Space}+like\p{Space}+this
    /xi.freeze
    PICTURES = %w[img picture].freeze
    PICTURE = "img, picture, [role=img]"
    TRAILING_MARKS = /[\s.:!…»›→>]+\z/.freeze
    DATA_COLUMNS = 4
    CONTROLS = "select, input"
    CONTROL_TAGS = %w[form select option button].freeze
    CONTROL_LABEL = /[:：]\z/.freeze
    MIN_SECTIONS = 3
    MIN_WORDS_LEFT = 120
    PROTECTED = "h1, main, [role=main], [itemprop~=articleBody]"
    COPIES = :copies
    HEADING = "h1, h2, h3, h4, h5, h6, [role=heading]"
    MEDIA = "img, picture, time"
    MARKS = "#{MEDIA}, #{HEADING}"
    KEPT = "h1, img, picture, video, audio, iframe, object, embed, table, pre, math"
    STRUCTURE = "ul, ol, dl, table, li, p + p"
    # Not a run of an ISBN ("978-0-14-301867-4").
    DATE = %r{(?<![\d./-])\d{1,4}[./-]\d{1,2}[./-]\d{1,4}(?![\d/-]|\.\d)}.freeze
    SENTENCE = /[^.][.!?]\z|[。！？؟।]\z/.freeze
    WORD = /[\p{Han}\p{Hiragana}\p{Katakana}]|[[\p{L}\p{N}]&&[^\p{Han}\p{Hiragana}\p{Katakana}]]+/.freeze
    ID_VALUE = /\d/.freeze
    DIGITS = /\A\d+\z/.freeze
    HOME = %r{\A/*(?:[a-z]{2}(?:[-_][a-z]{2})?/*)?(?:index\.\w+)?\z}i.freeze
    FILE = /\.(?:jpe?g|png|gif|webp|avif|svg|pdf|zip|docx?|xlsx?|pptx?|mp[34])\z/i.freeze
    PAGE_NUMBER = /\A\d{1,4}\z/.freeze
    MIN_PAGES = 2

    # blocks: the key of each node to drop, with the key of the title over
    # it, which goes only with a node it heads.
    def self.strip(nodes, blocks)
      return nodes if blocks.empty?

      found, titles = find(nodes, blocks)
      wrappers, found = found.partition { |node| blocks[Dom.key(node)].is_a?(Wrapper) }
      return nodes if found.empty? && wrappers.empty?

      headed = found.map { |node| blocks[Dom.key(node)] }.compact.to_set
      found.concat(titles.select { |title| headed.include?(Dom.key(title)) })
      keys = found.map { |node| Dom.key(node) }.to_set
      found.reject! { |node| node.ancestors.any? { |ancestor| ancestor.element? && keys.include?(Dom.key(ancestor)) } }
      parents = found.map(&:parent)
      found.each(&:remove)
      roots = nodes.map { |root| Dom.key(root) }
      worded = {}
      (parents + wrappers).each { |parent| remove_emptied(parent, roots, worded) }
      nodes
    end

    def self.find(nodes, blocks)
      titles = blocks.values.map { |title| title.is_a?(Wrapper) ? title.title : title }.compact.to_set
      found = []
      headings = []
      nodes.each do |root|
        [root, *Dom.elements(root)].each do |node|
          key = Dom.key(node)
          if blocks.key?(key)
            found << node
          elsif titles.include?(key)
            headings << node
          end
        end
      end
      [found, headings]
    end
    private_class_method :find

    def self.remove_emptied(node, roots, worded)
      while node&.element? && !roots.include?(Dom.key(node)) && !worded?(node, worded) && !node.at_css(KEPT)
        parent = node.parent
        node.remove
        node = parent
      end
    end
    private_class_method :remove_emptied

    # Misnested formatting copies share a key: the first one found stands for it.
    def self.worded?(node, worded)
      key = Dom.key(node)
      return true if worded[key] == node
      return false unless any_words?(node)

      worded[key] ||= node
      true
    end
    private_class_method :worded?

    # A link counts, whatever its text ("⬇", "SI"), and a heading counts when it links somewhere: the page's
    # own download, and its heading over its data, stay.
    def self.any_words?(node)
      return node.content.match?(WORD) if node.text?
      return false unless node.element?
      return true if node.name == "a" && link_out?(node) && !Dom.squish(node.content).empty?
      return heading_link?(node) if Dom.heading?(node) || node["role"] == "heading"

      child = node.child
      while child
        return true if any_words?(child)

        child = child.next_sibling
      end
      false
    end
    private_class_method :any_words?

    def self.heading_link?(node)
      node.css("a[href]").any? { |link| link_out?(link) && !Dom.squish(link.content).empty? }
    end
    private_class_method :heading_link?

    def self.link_out?(link)
      href = link["href"].to_s.strip
      !href.empty? && !href.start_with?("#")
    end
    private_class_method :link_out?

    # Words outside headings, counted up to limit.
    def self.words(nodes, limit = Float::INFINITY)
      count = 0
      stack = nodes.dup
      until stack.empty? || count >= limit
        node = stack.pop
        if node.text?
          count += node.content.scan(WORD).size
        elsif node.element? && !Dom.heading?(node) && node["role"] != "heading"
          stack.concat(Dom.children(node))
        end
      end
      count
    end

    # stats: the counts of body as it is, if already made.
    def initialize(body, url, urls, stats = nil)
      @body = body
      @urls = urls
      @stats = stats
      @page = parse(urls.resolve(url)) if url
    end

    # Whether #call could possibly find teasers in content, before cleaning.
    def possible?(content = [@body])
      !(@page.nil? || home? || index? || later_page? || !titled_after_text?(content))
    end

    # content: the nodes the blocks are found in; kept: those they are
    # dropped from, a cleaned copy of content that can already lack them.
    # Returns the key of each node to drop, with the key of its block's title.
    def call(content = [@body], kept = content)
      return {} if @page.nil? || home? || index? || later_page? || !titled_after_text?(content) || !alike_links?(kept)

      @stats ||= Stats.new(@body)
      @content = content
      @kept = kept
      found = content.flat_map { |root| runs(root) }
      alike = found.select { |run| alike?(run) }
      return {} if alike.none? { |run| pictured?(run) } || common?(content, alike)

      @blocks = blocks(found)
      hub = sections
      dropped = @blocks.reject { |block| hub.include?(Dom.key(block.nodes.first)) || !removable?(block) }
      return {} if too_few_left?(dropped)

      dropped.each_with_object({}) do |block, keys|
        title = Dom.key(block.title) if block.title && !Dom.in_code?(block.title)
        block.nodes.each { |node| keys[Dom.key(node)] = Wrapper.new(title) unless Dom.in_code?(node) }
        block.items.each { |node| keys[Dom.key(node)] = title unless Dom.in_code?(node) }
      end
    end

    private

    # On a wiki most pages the content links to are like this one, teasers
    # or not: being alike then tells nothing. The runs' own links are left out.
    def common?(content, runs)
      teased = runs.flat_map { |run| run.targets.compact.map { |uri| uri.path.chomp("/") } }.to_set
      linked = {}
      content.each do |root|
        root.css("a[href]").each do |link|
          uri = target(link["href"])
          next if uri.nil? || teased.include?(path = uri.path.chomp("/")) || linked[path]

          linked[path] = alike_path?(link["href"]) && sibling?(uri)
        end
      end
      linked.size >= MIN_COMMON && linked.count { |_, alike| alike } > linked.size * COMMON_SHARE
    end

    def home?
      @page.path.to_s.match?(HOME) && !@page.query.to_s.include?("=")
    end

    # A folder's index lists its pages.
    def index?
      segments(@page).last.to_s.match?(INDEX)
    end

    # A later page of a thread ("page-34"), or a post on it ("post-24392280"): the pages beside it are the
    # thread's own pages and posts.
    def later_page?
      segments(@page).last.to_s.match?(LATER_PAGE)
    end

    # The forum's other threads follow the thread: nothing is looked for unless a teaser title comes after
    # MIN_WORDS_LEFT words outside headings, as many as too_few_left? asks to be left once they are dropped.
    def titled_after_text?(content)
      count = 0
      content.any? do |root|
        text = root.content
        at = text.rindex(TEASER_PHRASE)
        count = words_before(root, at || text.length, count)
        at && count >= MIN_WORDS_LEFT
      end
    end

    # count plus the words outside headings in the first limit characters of root's text, up to MIN_WORDS_LEFT.
    def words_before(root, limit, count)
      offset = 0
      stack = [[root, false]]
      until stack.empty? || count >= MIN_WORDS_LEFT || offset >= limit
        node, heading = stack.pop
        if node.text? || node.cdata?
          text = node.content
          count += text[0, limit - offset].scan(WORD).size unless heading
          offset += text.length
        elsif node.element?
          heading ||= Dom.heading?(node) || node["role"] == "heading"
          Dom.children(node).reverse_each { |child| stack << [child, heading] }
        end
      end
      count
    end

    # Fewer than MIN_WORDS_LEFT words of what the blocks are dropped from would be left without them.
    def too_few_left?(blocks)
      items = blocks.flat_map(&:items).reject { |node| Dom.in_code?(node) }
      keys = items.map { |node| Dom.key(node) }.to_set
      items.reject! { |node| node.ancestors.any? { |ancestor| ancestor.element? && keys.include?(Dom.key(ancestor)) } }
      removed = Teasers.words(items)
      Teasers.words(@kept, removed + MIN_WORDS_LEFT) - removed < MIN_WORDS_LEFT
    end

    def blocks(runs)
      found = runs.map { |run| block(run) }.group_by { |block| block.nodes.map { |node| Dom.key(node) } }
      found.values.map do |same|
        first = same.first
        alike = same.all?(&:alike)
        pictured = same.all?(&:pictured)
        all_alike = same.all?(&:all_alike)
        block = Block.new(first.nodes, first.title, alike, same.any?(&:below), same.sum(&:chars), pictured, all_alike)
        block.items = same.flat_map(&:items)
        block
      end
    end

    # Titled blocks built alike are the sections of a hub.
    def sections
      groups = @blocks.select(&:title).group_by { |block| shape_of(block.nodes.first) }.values
      groups.select { |group| group.size >= MIN_SECTIONS }.flatten.map { |block| Dom.key(block.nodes.first) }.to_set
    end

    def teaser_title?(block)
      Dom.text(block.title).match?(TEASER_TITLE)
    end

    def own_list?(block)
      block.title.nil? || block.title.name == "h1" || !block.title.at_css("h1").nil?
    end

    def removable?(block)
      return false if !block.alike || !block.pictured || block.below || block.nodes.any? { |node| protected?(node) }
      return false unless block.all_alike
      return false if pager?(block)
      return false if own_list?(block) || !teaser_title?(block)

      before = text_before(block)
      before >= MIN_TEXT_BEFORE && !heads?(block, before) && !own_content?(block)
    end

    # In a post's body, or after the page's h1 or a paragraph of the content
    # in one of its wrappers: the page's own list, not one beside it.
    def own_content?(block)
      @roots ||= @content.map { |root| Dom.key(root) }.to_set
      node = block.items.first
      prose = true
      until node.nil? || !node.element? || node.name == "body"
        prose &&= !@roots.include?(Dom.key(node))
        return true if post_body?(node) || h1_before?(node) || (prose && prose_before?(node))

        node = node.parent
      end
      false
    end

    def post_body?(node)
      return true if node["itemprop"].to_s.split.any? { |prop| POST_PROPS.include?(prop) }
      return true if POST_ROLES.include?(node["component"].to_s) || POST_ROLES.include?(node["data-role"].to_s)

      classes = node["class"].to_s
      classes.match?(BODY_CLASS) || classes.match?(POST_CLASS)
    end

    # The first h1 of each parent, by key.
    def h1_before?(node)
      @h1s ||= @body.css("h1").each_with_object({}) { |h1, firsts| firsts[Dom.key(h1.parent)] ||= [h1.parent, h1] }
      parent, h1 = @h1s[Dom.key(node.parent)]
      parent == node.parent && Dom.key(h1).to_i < Dom.key(node).to_i
    end

    # Whether a paragraph comes before node among its siblings, once per parent.
    def prose_before?(node)
      found = prose_list(node.parent)
      return found[Dom.key(node)] if found&.key?(Dom.key(node))

      sibling = node
      while (sibling = sibling.previous_sibling)
        return true if prose?(sibling)
      end
      false
    end

    # None when misnested copies share a key.
    def prose_list(parent)
      cached = (@proses ||= {})[Dom.key(parent)]
      return cached.last if cached&.first == parent

      found = {}
      seen = false
      Dom.children(parent).each do |child|
        if child.element?
          if found.key?(Dom.key(child))
            found = nil
            break
          end
          found[Dom.key(child)] = seen
        end
        seen ||= prose?(child)
      end
      @proses[Dom.key(parent)] = [parent, found]
      found
    end

    # A paragraph, or a box of them without headings or lists, such as a callout or an intro's wrapper.
    def prose?(node)
      return Dom.char_count(node.content) >= MIN_PROSE if node.text?
      return false unless node.element? && node.name != "a" && !Dom.heading?(node)
      return paragraph?(node) if PROSE.include?(node.name)
      return false if @stats.text_chars(node) < MIN_PROSE || node.at_css(NOT_PROSE)

      node.css(PROSE.join(", ")).any? { |found| paragraph?(found) }
    end

    # Not a block's title.
    def paragraph?(node)
      @titles ||= @blocks.filter_map { |block| Dom.key(block.title) if block.title }.to_set
      @stats.text_chars(node) >= MIN_PROSE && !@titles.include?(Dom.key(node))
    end

    # A block outweighing the text before it, with more of the content after
    # it, heads the content, as sub-forums do a forum's threads.
    def heads?(block, before)
      return false if before >= block.chars

      @text ||= @content.sum { |root| @stats.text_chars(root) }
      @text - before - earlier_text(Dom.key(block.nodes.first).to_i) - text_of(block) > before
    end

    # Links in a post's body do not count: a block there is the post's own, never dropped.
    def alike_links?(content)
      found = 0
      content.each do |root|
        root.css("a[href]").each do |link|
          next unless alike_path?(link["href"])

          uri = target(link["href"])
          found += 1 if uri && sibling?(uri) && !in_post?(link)
          return true if found >= 2
        end
      end
      false
    end

    # By key, whether each element walked is in a post's body or is one.
    def in_post?(node)
      walked = []
      found = false
      node = node.parent
      while node&.element? && node.name != "body"
        key = Dom.key(node)
        known = (@in_post ||= {})[key] unless key.nil?
        unless known.nil?
          found = known
          break
        end
        if post_body?(node)
          found = true
          break
        end
        walked << key unless key.nil?
        node = node.parent
      end
      walked.each { |key| @in_post[key] = found }
      found
    end

    # The folders sibling? asks for, read before the link is parsed.
    def alike_path?(href)
      path = @urls.resolve(href.to_s.strip).to_s[%r{\A[a-z][a-z\d+.-]*://[^/?#]*([^?#]*)}i, 1]
      return true if path.nil?

      @own ||= segments(@page)
      other = path.split("/").reject(&:empty?)
      other.size == @own.size && (@own.size < 2 || folders(other) == folders(@own))
    end

    # A block holding this page's own pager is the listing itself.
    def pager?(block)
      pages = 0
      block.nodes.each do |node|
        node.css("a[href]").each do |link|
          number = Dom.text(link)
          next unless number.match?(PAGE_NUMBER)

          uri = target(link["href"])
          pages += 1 if uri && page_of_this?(uri, number)
          return true if pages >= MIN_PAGES
        end
      end
      false
    end

    def page_of_this?(uri, number)
      own = address(@page)
      other = address(uri)
      if own.gsub(/\d+/, "0") == other.gsub(/\d+/, "0")
        changed = own.scan(/\d+/).zip(other.scan(/\d+/)).reject { |mine, theirs| mine == theirs }
        return changed.size == 1 && changed.first.last.to_i == number.to_i
      end
      added = params(uri) - params(@page)
      uri.path == @page.path && params(@page).all? { |pair| params(uri).include?(pair) } &&
        added.size == 1 && added.first.last == number
    end

    def address(uri)
      "#{uri.path}?#{params(uri).sort.map { |pair| pair.join("=") }.join("&")}"
    end

    # Not matches?, which Nokolexbor runs over the whole document.
    def protected?(node)
      main = %w[h1 main].include?(node.name) || node["role"] == "main"
      main || node["itemprop"].to_s.split.include?("articleBody") || holds_protected?(node)
    end

    def holds_protected?(node)
      @holders ||= protected_holders
      holder = @holders[Dom.key(node)]
      COPIES == holder ? !node.at_css(PROTECTED).nil? : holder == node
    end

    # Ancestors of protected elements by key; COPIES once misnested copies share one.
    def protected_holders
      @body.css(PROTECTED).each_with_object({}) do |found, holders|
        node = found
        while (node = node.parent)&.element?
          holder = holders[Dom.key(node)]
          break if holder == node

          holders[Dom.key(node)] = holder.nil? ? node : COPIES
        end
      end
    end

    def text_before(block)
      first = block.nodes.first
      text = 0
      node = first
      while node&.element? && node.name != "body"
        text += preceding_text(node)
        node = node.parent
      end
      text - earlier_text(Dom.key(first).to_i)
    end

    def preceding_text(node)
      sums = prefix_sums(node.parent)
      return sums[Dom.key(node)] if sums&.key?(Dom.key(node))

      text = 0
      sibling = node.previous_element
      while sibling
        text += @stats.text_chars(sibling)
        sibling = sibling.previous_element
      end
      text
    end

    # Text before each child, once per parent; none when misnested copies share a key.
    def prefix_sums(parent)
      cached = (@prefixes ||= {})[Dom.key(parent)]
      return cached.last if cached&.first == parent

      sums = {}
      text = 0
      Dom.element_children(parent).each do |child|
        key = Dom.key(child)
        if sums.key?(key)
          sums = nil
          break
        end
        sums[key] = text
        text += @stats.text_chars(child)
      end
      @prefixes[Dom.key(parent)] = [parent, sums]
      sums
    end

    def earlier_text(key)
      @ends ||= begin
        ends = @blocks.map { |other| [Dom.key(other.nodes.last).to_i, text_of(other)] }.sort_by(&:first)
        total = 0
        [ends.map(&:first), [0] + ends.map { |_, chars| total += chars }]
      end
      keys, totals = @ends
      totals[keys.bsearch_index { |other| other >= key } || keys.size]
    end

    def text_of(block)
      block.nodes.sum { |node| @stats.text_chars(node) }
    end

    # A run holding another one is the layout around it. Walks the elements
    # children first, each entry its node, next child, children, whether it
    # holds a run and how many children hold a link: a run needs three.
    def runs(root)
      found = []
      stack = [[root, root.first_element_child, [], false, 0]]
      until stack.empty?
        entry = stack.last
        child = entry[1]
        if child
          entry[1] = child.next_element
          entry[2] << child
          stack << [child, child.first_element_child, [], false, 0]
          next
        end

        stack.pop
        node, _, children, holding, linked = entry
        parent = stack.last
        parent[4] += 1 if parent && (linked.positive? || (node.name == "a" && node["href"]))
        next if node.name == "body"

        unless holding
          next if linked < MIN_ITEMS

          here = shapes(node, children).filter_map { |items| run(node, items) }
          next if here.empty?

          found.concat(here)
        end
        parent[3] = true if parent
      end
      found
    end

    # Same tag and first class, in unbroken runs: text between items ends a run.
    def shapes(parent, children)
      names = children.map { |child| shape_of(child) }
      counts = names.tally
      names = names.each_with_index.map { |shape, at| counts[shape] == 1 ? "#{children[at].name}." : shape }
      return [] if names.tally.values.max < MIN_ITEMS

      open = {}
      done = []
      texts = headings = index = 0
      Dom.children(parent).each do |child|
        if child.element?
          shape = names[index]
          index += 1
          text = @stats.chars(child) > SEPARATOR
          items, seen_texts, seen_headings = open[shape]
          if items.nil? || seen_texts < texts || (seen_headings < headings && !text)
            done << items if items
            items = []
          end
          items << child
          if text && heading_line?(child)
            headings += 1
          elsif text
            texts += 1
          end
          open[shape] = [items, texts, headings]
        elsif child.text? && Dom.char_count(child.content) > SEPARATOR
          texts += 1
        end
      end
      done + open.values.map(&:first)
    end

    def heading_line?(node)
      return true if Dom.heading?(node) || node["role"] == "heading"

      inner = node.first_element_child
      !inner.nil? && inner.next_element.nil? && Dom.heading?(inner)
    end

    def shape_of(node)
      "#{node.name}.#{node["class"].to_s[/\S+/].to_s.delete("0-9")}"
    end

    def run(parent, items)
      return if items.size < MIN_ITEMS || data_rows?(items.first)
      # Too many for teasers: a run all the same, so its wrappers are layout and its title a section's.
      return Run.new(parent, items, [], items.sum { |item| @stats.chars(item) }) if items.size > MAX_ITEMS

      chars = items.sum { |item| @stats.chars(item) }
      return if chars > MAX_ITEM_CHARS * items.size

      return if plain?(parent, items)

      cards = cards(items)
      return if cards.nil? || !rich?(cards)

      targets = cards.map { |card| card.link && target(card.link["href"]) }
      return unless distinct_targets?(targets.compact, items.size)

      # Items under headings of their own are sections: a run all the same, never removed.
      Run.new(parent, items, titled_apart?(parent, items) ? [] : targets, chars)
    end

    def titled_apart?(parent, items)
      at, counts = heading_counts(parent)
      first = at[Dom.key(items.first)]
      last = at[Dom.key(items.last)]
      !first.nil? && !last.nil? && counts[last] > counts[first + 1]
    end

    # Each element child's index, and how many headings come before each, once per parent.
    def heading_counts(parent)
      cached = (@headings ||= {})[Dom.key(parent)]
      return cached.last if cached&.first == parent

      at = {}
      counts = [0]
      Dom.element_children(parent).each_with_index do |child, index|
        at[Dom.key(child)] = index
        apart = heading_line?(child) && (@stats.chars(child).positive? || !child.at_css(MEDIA).nil?)
        counts << counts.last + (apart ? 1 : 0)
      end
      @headings[Dom.key(parent)] = [parent, [at, counts]]
      [at, counts]
    end

    # Rows under a header row, or of four or more columns, are records.
    def data_rows?(item)
      return false unless item.name == "tr"

      table = nearest(item, "table")
      item.css("td, th").size >= DATA_COLUMNS || !table&.at_css("thead, th").nil?
    end

    # Too few items with a thumbnail, a heading or a date to be cards.
    def plain?(parent, items)
      return false if marked?(parent)

      dated = items.count { |item| item.content.match?(DATE) }
      items.size - dated > items.size * (1 - RICH_SHARE)
    end

    def marked?(parent)
      @marked = [parent, !parent.at_css(MARKS).nil?] unless @marked&.first == parent
      @marked.last
    end

    # Nil when too many of the items link nowhere.
    def cards(items)
      allowed = items.size * (1 - DISTINCT_SHARE)
      missing = 0
      links = items.map do |item|
        found = item.name == "a" ? [item] : item.css("a[href]").to_a
        missing += 1 if found.empty?
        return nil if missing > allowed

        found
      end
      items.zip(links).map { |item, found| card(item, found) }
    end

    def card(item, links)
      return Card.new(item, [], Set.new, nil) if links.empty?

      headings = item.css(HEADING)
      title_links = headings.flat_map { |heading| heading.css("a[href]").map { |link| Dom.key(link) } }.to_set
      card = Card.new(item, headings, title_links, item)
      card.link = primary_link(card, links) unless item.name == "a"
      card
    end

    def rich?(cards)
      allowed = cards.size * (1 - RICH_SHARE)
      misses = 0
      cards.each do |card|
        misses += 1 unless teaser?(card)
        return false if misses > allowed
      end
      true
    end

    def distinct_targets?(targets, size)
      targets.size >= size * DISTINCT_SHARE && targets.map(&:to_s).uniq.size >= targets.size * DISTINCT_SHARE
    end

    def primary_link(card, links)
      title = links.find { |link| title_link?(link, card) } unless card.headings.empty?
      title || links.find { |link| @stats.chars(link) > 1 } || links.first
    end

    def title_link?(link, card)
      card.title_links.include?(Dom.key(link)) || !link.at_css(HEADING).nil?
    end

    # A link in a line of text is prose; a heading that is not the link is a call to action.
    def teaser?(card)
      item = card.node
      link = card.link
      return false if link.nil? || (!card.headings.empty? && !title_link?(link, card))
      return true if thumbnail?(item, link)

      whole = Dom.key(link) == Dom.key(item)
      return false unless whole || !card.headings.empty? || Dom.text(item).match?(DATE)

      beside_title(card, whole) >= RICH_TEXT
    end

    # An image that leads where the card does: a wiki figure opens its file.
    def thumbnail?(item, link)
      return true if item.at_css("time")

      item.css("img, picture").any? do |media|
        around = nearest(media, "a")
        around.nil? || Dom.key(around) == Dom.key(link) || same_page?(around, link)
      end
    end

    def same_page?(one, other)
      first = target(one["href"])
      second = target(other["href"])
      !first.nil? && !second.nil? && first.path.chomp("/") == second.path.chomp("/") && first.query == second.query
    end

    def beside_title(card, whole)
      return @stats.text_chars(card.node) unless whole
      return 0 if card.headings.empty?

      @stats.chars(card.node) - card.headings.sum { |heading| @stats.chars(heading) }
    end

    # Another page of this site, not a file nor a post further down this one.
    def target(href)
      href = href.to_s.strip
      @targets ||= {}
      return @targets[href] if @targets.key?(href)

      @targets[href] = target_of(href)
    end

    def target_of(href)
      return if href.empty? || href.start_with?("#")

      uri = parse(@urls.resolve(href))
      return unless uri && host(uri) == host(@page) && !uri.path.match?(FILE)
      return if uri.path.chomp("/") == @page.path.chomp("/") && (uri.query == @page.query || anchor?(uri.fragment))

      uri.fragment = nil
      uri
    end

    def anchor?(fragment)
      return false unless fragment.to_s.match?(/\d/)

      @anchors ||= @body.css("[id], a[name]").flat_map { |node| [node["id"], node["name"]] }.compact.to_set
      @anchors.include?(fragment)
    end

    def block(run)
      title = title_in(run.parent, run) unless holds_more?(run.parent, run, MAX_HEADING)
      nodes, title = holds_more?(run.parent, run, length(title)) ? [run.items, nil] : widen(run, title)
      title ||= title_before(nodes.first)
      all_alike = run.targets.all? { |uri| uri && sibling?(uri) }
      block = Block.new(nodes, title, alike?(run), share?(run) { |uri| child?(uri) }, run.chars, pictured?(run))
      block.all_alike = all_alike
      block.items = run.items
      block
    end

    def widen(run, title)
      node = run.parent
      loop do
        up = node.parent
        break if up.nil? || !up.element? || up.name == "body"
        break if holds_more?(up, run, MAX_HEADING) || protected?(up)

        up_title = title || (title_in(up, run) if @stats.chars(up) > run.chars)
        break if holds_more?(up, run, length(up_title))

        node = up
        title = up_title
      end
      [[node], title]
    end

    def holds_more?(node, run, title_length)
      @stats.chars(node) - run.chars - title_length > SLACK
    end

    def holds?(node, other)
      other = other.parent while other && other != node
      !other.nil?
    end

    def length(title)
      title ? @stats.chars(title) : 0
    end

    # The walk of a wrapper is kept and resumed across runs side by side.
    def title_in(node, run)
      items = run.items.map { |item| Dom.key(item) }.to_set
      walk = walk_of(node)
      return nil if items.any? { |key| walk.passed.include?(key) }
      return walk.title if walk.title

      until walk.stack.empty?
        descendant = walk.stack.last
        return nil if items.include?(Dom.key(descendant))

        walk.stack.pop
        walk.passed << Dom.key(descendant)
        walk.stack.concat(Dom.element_children(descendant).reverse)
        return walk.title = descendant if title?(descendant)
      end
      nil
    end

    # Misnested formatting copies share a key: walked afresh when they differ.
    def walk_of(node)
      walk = (@walks ||= {})[Dom.key(node)] ||= new_walk(node)
      walk.node == node ? walk : new_walk(node)
    end

    def new_walk(node)
      Walk.new(node, Set.new, Dom.element_children(node).reverse, nil)
    end

    def title_before(node)
      previous = node.previous_sibling
      previous = previous.previous_sibling while previous && blank?(previous)
      previous if previous&.element? && title?(previous)
    end

    def blank?(node)
      return true if node.type == Stats::COMMENT_NODE

      node.element? ? @stats.chars(node).zero? && !node.at_css(MEDIA) : Dom.squish(node.content).empty?
    end

    def title?(node)
      return false if @stats.chars(node).zero? || @stats.chars(node) > MAX_HEADING

      text = Dom.text(node)
      return false if text.match?(/\d/) || !text.match?(/\p{L}/)
      return false if node.name == "a" || nearest(node, "a")

      (heading?(node) ? text.length <= MAX_HEADING : label?(node, text)) && !in_data_table?(node)
    end

    def label?(node, text)
      return false if text.length > MAX_TITLE || text.match?(SENTENCE) || node.at_css(STRUCTURE) || control?(node)

      links = node.css("a[href]")
      links.empty? || (links.size == 1 && Dom.text(links.first) == text)
    end

    def control?(node)
      return true if CONTROL_TAGS.include?(node.name) || node.at_css(CONTROLS)
      return true if nearest(node, *CONTROL_TAGS)

      Dom.text(node).match?(CONTROL_LABEL) && !node.parent&.at_css(CONTROLS).nil?
    end

    def nearest(node, *names)
      ancestor = node.parent
      ancestor = ancestor.parent while ancestor && !(ancestor.element? && names.include?(ancestor.name))
      ancestor
    end

    def in_data_table?(node)
      Dom.ancestors_named(node, "table").any? { |table| Tables.data_table?(table) }
    end

    def heading?(node)
      return true if Dom.heading?(node) || node["role"] == "heading"

      node.css(HEADING).any? { |heading| Dom.text(heading) == Dom.text(node) }
    end

    # Teasers show a picture of the page they lead to and its title as a link: a list of links without
    # pictures, or figures that link only their images, are the page's own.
    def pictured?(run)
      return false if run.targets.empty? || !run.items.all? { |item| worded_link?(item) }

      run.items.count { |item| picture?(item) } >= run.items.size * RICH_SHARE
    end

    # A letter standing in for a member's missing avatar (XenForo's role=img) is a picture too.
    def picture?(item)
      PICTURES.include?(item.name) || item["role"] == "img" || !item.at_css(PICTURE).nil?
    end

    # A link with words to another page that stands alone as a title: in a heading, or all the text of its line.
    def worded_link?(item)
      links = item.name == "a" ? [item] : item.css("a[href]")
      links.any? { |link| Dom.text(link).match?(WORD) && !target(link["href"]).nil? && alone?(link, item) }
    end

    def alone?(link, item)
      return true if link == item || Dom.heading?(link) || link.ancestors.any? { |node| Dom.heading?(node) }

      line = link.parent
      line = line.parent while line != item && !Dom.block?(line)
      Dom.text(line).sub(TRAILING_MARKS, "") == Dom.text(link).sub(TRAILING_MARKS, "")
    end

    def alike?(run)
      share?(run) { |uri| sibling?(uri) }
    end

    def share?(run, &test)
      run.targets.compact.count(&test) >= run.items.size * SIBLING_SHARE
    end

    def child?(uri)
      page = segments(@page)
      other = segments(uri)
      other.size > page.size && other.first(page.size) == page
    end

    # Same script with other ids, or same path but for the last segment.
    def sibling?(uri)
      page = segments(@page)
      other = segments(uri)
      return false unless page.size == other.size && query_keys(uri) == query_keys(@page)
      return same_kind?(uri) if page == other
      return folders(page) == folders(other) if page.size > 1

      page.size == 1 && skeleton(page.first) == skeleton(other.first)
    end

    def folders(segments)
      segments[0..-2].map { |segment| segment.match?(DIGITS) ? "0" : segment }
    end

    def same_kind?(uri)
      own = params(@page).to_h
      other = params(uri)
      !other.empty? && other.all? { |key, value| value == own[key] || (id?(value) && id?(own[key])) }
    end

    def id?(value)
      value.to_s.match?(ID_VALUE)
    end

    def segments(uri)
      uri.path.to_s.split("/").reject(&:empty?)
    end

    def query_keys(uri)
      params(uri).map(&:first).sort
    end

    def params(uri)
      pairs = uri.query.to_s.split("&").map do |pair|
        key, value = pair.split("=", 2)
        [key.to_s, value.to_s]
      end
      pairs.reject { |key, _| key.empty? }
    end

    def skeleton(segment)
      [segment[/\A[^-_.\d]*/], segment.gsub(/\d+/, "0").gsub(/[^\W\d_]+/, "a")]
    end

    def host(uri)
      uri.host.to_s.downcase.sub(/\A(?:www\d?|m)\./, "")
    end

    def parse(url)
      uri = URI.parse(url.to_s)
      uri if uri.is_a?(URI::HTTP) && uri.host
    rescue URI::Error, ArgumentError
      nil
    end
  end
end
