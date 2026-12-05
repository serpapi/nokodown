# frozen_string_literal: true

module Nokodown
  # Final cleanup inside the selected content.
  class Pruner
    CLUSTER_CONTAINERS = "ul, ol, menu, dl, div, section, p, td, li, span, table, header, footer"
    TEXT_BLOCKS = "p, div, span, li, h1, h2, h3, h4, h5, h6, small, section, aside, figcaption, b, strong, em, i"
    BYLINE = /byline|author|dateline|writtenby|p-author/.freeze
    SHARE = /(?<![a-z])(?:share|sharedaddy)(?![a-z])/.freeze
    # A class names a button when that is its last word, before a modifier,
    # a size or a rank: "btn", "c-button", "hero-cta", "btn--ghost",
    # "btn_medium", "button-primary". "button-text" and
    # "btn-view-author-options" name something else, and Bootstrap's
    # "btn-link" is a button that looks like a link.
    BUTTON_CLASS = /
      (?:\A|[-_])(?:btn|btns|button|buttons|cta|ctas)\d*
      (?:--[\w-]+|[-_](?:primary|secondary|tertiary|default|small|medium|large|sm|md|lg))?\z
    /x.freeze
    # Matched case-insensitively against the class and the id; no Unicode
    # letter folds to these, so it answers as downcasing first would.
    BUTTON_WORD = /btn|button|cta/i.freeze
    LINK_STYLED_BUTTON = /\A(?:btn|button)-link\z/.freeze
    # XPath finds a list of tags faster than CSS.
    CALL_TO_ACTION_HOLDERS = ".//a|.//span|.//div|.//p"
    # Tables not inside another table. Listing what is under every table
    # takes time that grows with the square of the number of tables.
    OUTER_TABLES = "descendant::table[not(ancestor::table)]"
    CARD_KEYS = 8
    CardLinks = Struct.new(:links, :keys, :read)
    CALL_TO_ACTION_PARTS = "img, picture, h1, h2, h3, h4, h5, h6, table, ul, ol, p"
    # Inside these a button is a title, a term or a footnote marker.
    LABEL_HOLDERS = %w[h1 h2 h3 h4 h5 h6 dt th sup label summary].freeze
    MIN_INDEX_LENGTH = 80
    RESTORED = "data-nokodown-restored"
    DOWNLOAD = /\.(?:pdf|zip|docx?|xlsx?|pptx?|csv|epub|mp3|mp4|dmg|exe|msi|apk|tar|gz)\z/i.freeze

    def initialize(nodes, mode, conditional: true, keep: Set.new)
      @nodes = nodes
      @mode = mode
      @conditional = conditional
      @keep = keep
      @conditional_seen = 0
      @conditional_kept = 0
      @conditional_removed_links = 0
      @cleaned = Set.new
      @cleaned_under = Set.new
      @cleaned_texts = []
      @undo = []
      @recording = false
      @holders = Set.new
      @restored = false
      @verdicts = {}
      @cleanings = []
    end

    # Keys of the containers conditional cleaning removed, and of those
    # and every element above them.
    attr_reader :cleaned, :cleaned_under

    def call
      @nodes.each do |root|
        @mode == :article ? prune_article(root) : remove_link_clusters(root)
        remove_boilerplate_text(root)
        remove_calls_to_action(root)
      end
      self
    end

    # Puts back what cleaning and the steps after it removed, cleans again
    # leaving the containers with keys alone, and runs the steps after it.
    # The verdicts cleaning gave stand outside tables, as nothing kept
    # changes them. Nothing the first cleaning left is removed, nor are the
    # items and the elements around them (holders).
    def keep(keys, holders)
      @recording = false
      @keep = keys
      @holders = holders
      @restored = true
      @undo.each { |node, _, _| node[RESTORED] = "" }
      @undo.reverse_each do |node, parent, following|
        following ? following.add_previous_sibling(node) : parent.add_child(node)
      end
      @undo = []
      @cleanings.each do |root, content_length, paragraph_keys|
        remove_suspicious_containers(root, content_length, paragraph_keys)
        remove_negative_headings(root)
        remove_boilerplate_text(root)
        remove_calls_to_action(root)
      end
      self
    end

    # Share of the text conditional cleaning was given that it kept.
    def conditional_share
      @conditional_seen.zero? ? 1.0 : @conditional_kept.fdiv(@conditional_seen)
    end

    # Whether conditional cleaning removed at least length of text, not
    # counting lines the steps after it would take anyway.
    def removed_beyond?(length)
      @cleaned_texts.any? do |node, text|
        (length -= text.length) <= 0 unless Pruner.taken_again?(text, node)
      end
    end

    # Share of the text conditional cleaning removed that was link text.
    def removed_link_share
      removed = @conditional_seen - @conditional_kept
      removed.zero? ? 0.0 : @conditional_removed_links.fdiv(removed)
    end

    private

    def prune_article(root)
      @recording = false
      content_length = Dom.text(root).length
      remove_secondary(root, content_length)
      remove_bylines(root)
      remove_article_furniture(root, content_length)
      remove_related_links(root)
      remove_stray_lines(root)
      clean_conditionally(root, content_length)
      remove_negative_headings(root)
    end

    def remove_negative_headings(root)
      root.css("h1, h2").each { |heading| remove(heading) if Scorer.cleaning_weight(heading).negative? }
    end

    # Boxes of links to other stories placed inside the body: "READ MORE:
    # <link>", a "More:" label over a list of headlines, a paragraph of links.
    def remove_related_links(root)
      root.css("p, li, h2, h3, h4, h5, h6, strong, b").to_a.each do |node|
        text = Dom.text(node)
        if related_label?(text)
          remove_with_link_box(node)
        elsif related_box?(node, text)
          remove(node)
        end
      end
    end

    # "More:" or "DON'T MISS" on its own.
    def related_label?(text)
      text.length <= 30 && text.match?(Patterns::RELATED_LABEL) && text.sub(Patterns::RELATED_LABEL, "").empty?
    end

    # The label may sit in a wrapper of its own (Wikipedia's div.mw-heading),
    # so the box of links follows the wrapper.
    def remove_with_link_box(label)
      text = Dom.text(label)
      holder = label
      holder = holder.parent while holder.next_element.nil? && holder.parent&.element? && Dom.text(holder.parent) == text
      following = holder.next_element
      remove(following) if following && link_density(following) >= 0.6
      remove(holder)
    end

    # "READ MORE: <headline>", or a paragraph made of several headlines. A
    # paragraph with no element in it holds no link, so it is not searched.
    def related_box?(node, text)
      return link_density(node) >= 0.5 if text.match?(Patterns::RELATED_LABEL)

      node.name == "p" && !node.first_element_child.nil? && node.css("a[href]").size >= 2 && link_density(node) >= 0.8
    end

    # Datelines and "follow us" lines; lines in a table stay. A block's text
    # is read only once it is known to be outside a table, or nested blocks
    # in a table would each read the same long text. Asking every block for
    # its table takes longer, so only blocks whose key is found in a table
    # are asked: misnested formatting copies a key elsewhere.
    def remove_stray_lines(root)
      nodes = root.css("p, div, span, li, small, time").to_a
      return if root.name == "table" || Dom.ancestors_named(root, "table").any?

      tabled = root.xpath(OUTER_TABLES).to_a.flat_map { |table| Dom.elements(table).map { |node| Dom.key(node) } }.to_set
      nodes.each do |node|
        next if tabled.include?(Dom.key(node)) && Dom.ancestors_named(node, "table").any?

        content = node.content
        next if Dom.squishes_longer?(content, 120)

        text = Dom.squish(content)
        remove(node) if text.length <= 120 && text.match?(Patterns::STRAY_LINE)
      end
    end

    def link_density(node)
      text_length = Dom.text(node).length
      return 0.0 if text_length.zero?

      link_text_length(node).fdiv(text_length)
    end

    def link_text_length(node)
      node.css("a[href]").to_a.sum { |link| Dom.text(link).length }
    end

    # Readability drops footers, asides and share widgets inside the article;
    # asides holding real prose (side notes) stay.
    def remove_article_furniture(root, content_length)
      root.css("footer").each { |node| remove(node) if Dom.text(node).length <= content_length * 0.5 }
      root.css("aside").each do |node|
        remove(node) if Dom.text(node).length < 200 || ContainerCheck.new(node, content_length, Set.new).remove?
      end
      Dom.elements(root).each do |node|
        next unless node.key?("class") || node.key?("id")

        remove(node) if Dom.signature(node).match?(SHARE) && Dom.text(node).length < 500
      end
    end

    # Turned off, it still drops unlabeled navigation, as page pruning does.
    def clean_conditionally(root, content_length)
      return remove_link_clusters(root) unless @conditional

      text_before = Dom.text(root).length
      links_before = link_text_length(root)
      paragraph_keys = Dom.paragraph_keys(root)
      @cleanings << [root, content_length, paragraph_keys]
      @recording = true
      remove_suspicious_containers(root, content_length, paragraph_keys)
      @conditional_seen += text_before
      @conditional_kept += Dom.text(root).length
      @conditional_removed_links += links_before - link_text_length(root)
    end

    # Innermost containers first, so an outer one is judged on what is left.
    def remove_suspicious_containers(root, content_length, paragraph_keys)
      memo = { root: root }
      ["form, fieldset", "table", "ul", "div"].each do |selector|
        root.css(selector).to_a.reverse_each do |node|
          key = Dom.key(node)
          next if paragraph_keys.include?(key) || @keep.include?(key)
          check = nil
          next unless verdict(node, key) do
            (check = ContainerCheck.new(node, content_length, paragraph_keys, memo)).remove?
          end

          ContainerCheck.forget(memo, node)
          note_cleaned(node, key, check)
          remove(node)
        end
      end
    end

    # A table's verdict can change with what is kept in it, so on a second
    # cleaning what lies in one is judged again.
    def verdict(node, key)
      return yield if key.nil? || (!@keep.empty? && Dom.ancestors_named(node, "table").any?)

      @verdicts.fetch(key) { @verdicts[key] = yield }
    end

    def note_cleaned(node, key, check)
      @cleaned << key if key
      @cleaned_texts << [node, check.text] if check
      while node&.element?
        key = Dom.key(node)
        break if key && !@cleaned_under.add?(key)

        node = node.parent
      end
    end

    # A forum's thread is content.
    # Removing a node leaves its siblings in place, so the walk reads the next
    # one first.
    def remove_secondary(root, total)
      node = root.first_element_child
      while node
        following = node.next_element
        unless Dom.thread?(node)
          if Dom.secondary?(node) && Dom.text(node).length <= total * 0.5
            remove(node)
          else
            remove_secondary(node, total)
          end
        end
        node = following
      end
    end

    # The author line is returned as metadata, like Readability does. Many of
    # them mean a thread or a list of posts, where the authors are content.
    def remove_bylines(root)
      bylines = Dom.elements(root).select do |node|
        byline = node["rel"] == "author" || node["itemprop"].to_s.include?("author") || Dom.signature(node).match?(BYLINE)
        byline && Dom.text(node).length.between?(1, 99)
      end
      bylines.each { |node| remove(node) } if bylines.size <= 2
    end

    # Navigation that survived as unlabeled markup: several links, almost no
    # other text, and no link long enough to be a headline.
    def remove_link_clusters(root)
      clusters = root.css(CLUSTER_CONTAINERS).select { |node| link_cluster?(node) && !in_data_table?(node) }
      # Removal can only start at one of these, so none means nothing to remove.
      return if clusters.empty? || clusters_dominate?(root, clusters)

      root.css(CLUSTER_CONTAINERS).reverse_each do |node|
        remove(node) if link_cluster?(node) && !in_data_table?(node)
      end
    end

    # On an index page (an A-Z list, a category grid) the clusters are the
    # content, not navigation around it. A footer sitemap, or a few skip and
    # account links left in a root that missed the content, is no index.
    def clusters_dominate?(root, clusters)
      index = outermost(clusters).reject do |node|
        %w[header footer].include?(node.name) || Dom.ancestors_named(node, "header", "footer").any?
      end
      length = index.sum { |node| Dom.text(node).length }
      length >= MIN_INDEX_LENGTH && length >= Dom.text(root).length * 0.5
    end

    def outermost(nodes)
      keys = nodes.map { |node| Dom.key(node) }.to_set
      nodes.reject do |node|
        node.ancestors.any? { |ancestor| ancestor.element? && keys.include?(Dom.key(ancestor)) }
      end
    end

    def link_cluster?(node)
      links = node.css("a[href]")
      return false if links.size < 3

      text_length = Dom.text(node).length
      lengths = links.map { |link| Dom.text(link).length }
      text_length.positive? && lengths.max < 30 && lengths.sum.fdiv(text_length) >= 0.7
    end

    def in_data_table?(node)
      tables = node.name == "table" ? [node] : []
      (tables + Dom.ancestors_named(node, "table")).any? { |table| Tables.data_table?(table) }
    end

    def remove_boilerplate_text(root)
      root.css(TEXT_BLOCKS).to_a.each do |node|
        content = node.content
        next if Dom.squishes_longer?(content, 200)

        text = Dom.squish(content)
        remove(node) if Pruner.boilerplate?(text, node)
      end
    end

    # A line remove_boilerplate_text takes: an ad label, a share or a
    # "read more" button, a copyright notice.
    def self.boilerplate?(text, node)
      return false if text.empty? || text.length > 200
      return true if text.length <= 80 && text.match?(Patterns::BOILERPLATE_TEXT)

      Patterns.copyright?(text) && node.at_css("img").nil?
    end

    # A line the steps after cleaning take anyway, so cleaning does not
    # thin a listing by taking it: boilerplate, or a lone button.
    def self.taken_again?(text, node)
      return true if boilerplate?(text, node)
      return false if text.empty? || text.length > 40 || text.split.size > 6 || text.match?(/\d/)

      controls = [node, *node.xpath(CALL_TO_ACTION_HOLDERS)]
      controls.any? { |control| styled_button?(control) && Dom.text(control) == text }
    end

    # Links and boxes styled as buttons ("Add to cart", "Book a demo") are
    # controls, not content. Cards (an image, a heading, a list) are content.
    # All are judged before any is removed, so the order XPath returns them in
    # does not matter.
    def remove_calls_to_action(root)
      @running_text = {}
      @text_lengths = {}
      @card_links = {}
      root.xpath(CALL_TO_ACTION_HOLDERS).to_a.select { |node| call_to_action?(node) }.each { |node| remove(node) }
    end

    def destination(link)
      href = UrlResolver.normalize(link["href"])
      href unless href.empty? || href.start_with?("#") || UrlResolver.script?(href)
    end

    def links_of(node)
      (node.name == "a" ? [node] : node.css("a[href]").to_a).select { |link| destination(link) }
    end

    def download?(node)
      links_of(node).any? { |link| destination(link).sub(/[?#].*/m, "").match?(DOWNLOAD) }
    end

    def only_link_in_card?(node, card)
      own = links_of(node).map { |link| Dom.key(link) }
      return false if own.empty? || card.nil?

      card = card_links(card)
      return false unless card.keys.all? { |key| own.include?(key) }

      links = card.links
      while card.read < links.size && card.keys.size <= CARD_KEYS
        link = links[card.read]
        card.read += 1
        next unless destination(link)

        key = Dom.key(link)
        next if card.keys.include?(key)

        card.keys << key
        return false unless own.include?(key)
      end
      return true if card.keys.size <= CARD_KEYS

      (card.read...links.size).none? { |index| destination(links[index]) && !own.include?(Dom.key(links[index])) }
    end

    # A card's links, kept as the node set the query returns so nested cards
    # hold no node objects, and the distinct keys of those that lead
    # elsewhere, read in order only as far as some control has needed and no
    # further than CARD_KEYS + 1 keys. A control lacking one of these keys is
    # not the card's only link; one holding them all goes on from where the
    # reading stopped, as a direct scan would, without reading a link twice.
    def card_links(card)
      known(@card_links, card) { CardLinks.new(card.css("a[href]"), [], 0) }
    end

    def call_to_action?(node)
      return false unless button?(node)

      text = Dom.text(node)
      return false if text.length > 40 || text.split.size > 6 || text.match?(/\d/) || node.at_css(CALL_TO_ACTION_PARTS)
      return false if Dom.ancestors_named(node, *LABEL_HOLDERS).any?

      # FAQ questions and section titles that open a disclosure; the toggle
      # may be a wrapper around the styled label.
      wrappers = wrappers(node, text)
      return false if text.end_with?("?") || wrappers.any? { |wrapper| toggle?(wrapper) }
      return false if download?(node) || only_link_in_card?(node, wrappers.last.parent)

      # In a data table the button is a cell value, like a plan's "Order" column.
      !inside_sentence?(wrappers) && !in_data_table?(node)
    end

    def button?(node)
      Pruner.styled_button?(node)
    end

    def self.styled_button?(node)
      return true if node["role"] == "button"
      return false unless node["class"]&.match?(BUTTON_WORD) || node["id"]&.match?(BUTTON_WORD)

      tokens = Dom.signature(node).split
      tokens.any? { |token| token.match?(BUTTON_CLASS) } && tokens.none? { |token| token.match?(LINK_STYLED_BUTTON) }
    end

    # The node and the elements around it that hold nothing else, such as the
    # link of an accordion title around a styled label.
    def wrappers(node, text)
      chain = [node]
      parent = node.parent
      while parent&.element? && text_length(parent) == text.length && Dom.text(parent) == text
        chain << parent
        parent = parent.parent
      end
      chain
    end

    def text_length(node)
      known(@text_lengths, node) { Dom.text(node).length }
    end

    # Buttons are judged before any is removed, so what is read about the
    # elements around them holds for all of them: a page can put thousands
    # of buttons in one element. Kept by key and checked by node, as copies
    # of a misnested element share a key.
    def known(store, node)
      key = Dom.key(node)
      return yield unless key

      entry = store[key]
      return entry[1] if entry && entry[0] == node

      yield.tap { |value| store[key] = [node, value] }
    end

    def toggle?(node)
      node.key?("aria-expanded") || node.key?("aria-controls") || Dom.signature(node).match?(Patterns::DISCLOSURE)
    end

    # A button-styled link in running text ("<a class=btn>Download</a> the
    # installer") is part of the sentence. Blocks and other buttons beside it
    # are not running text, so a button after a heading or in a group is not.
    def inside_sentence?(wrappers)
      control = wrappers.last
      return false if control.parent.nil? || wrappers.any? { |wrapper| Dom.block?(wrapper) }

      running_text(control.parent) - running_text_length(control) >= 20
    end

    def running_text(parent)
      @running_text[Dom.key(parent)] ||= parent.children.sum { |child| running_text_length(child) }
    end

    def running_text_length(child)
      return Dom.text(child).length if child.text?
      return 0 if !child.element? || Dom.block?(child) || button?(child)

      Dom.text(child).length
    end

    # Whether the node is or lies in one that was put back. Copies of a
    # misnested element share a key, so the node itself is marked.
    def restored?(node)
      return true unless @restored

      while node&.element?
        return true if node.key?(RESTORED)

        node = node.parent
      end
      false
    end

    # Every rule removes through here: nothing inside code is furniture.
    # From cleaning on, where a removed node was is noted so it can be put
    # back.
    def remove(node)
      return if Dom.in_code?(node) || @holders.include?(Dom.key(node)) || !restored?(node)

      @undo << [node, node.parent, node.next_sibling] if @recording && node.parent
      node.remove
    end
  end
end
