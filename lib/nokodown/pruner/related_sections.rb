# frozen_string_literal: true

module Nokodown
  class Pruner
    module RelatedSections
      LABEL_LEVELS = { "h2" => 2, "h3" => 3, "h4" => 4, "h5" => 5, "h6" => 6 }.freeze
      AD = /\A#{Patterns::AD_LABEL}\z/.freeze
      MAX_LABEL = 80
      MIN_CARDS_TEXT = 40
      LONG_WORDS = 25
      EXCERPT_WORDS = 50
      MIN_TITLES = 2
      ARTICLE_LEFT = 500
      MAX_SHARE = 0.5
      LINKED_SHARE = 0.5
      MAX_TEXT_AFTER = 200
      MAX_STEPS_AFTER = 200
      MAX_CARDS = 400
      CARD_WRAPPERS = 3
      LINKING = %w[a img picture].freeze
      LINKS_AND_PICTURES = "a[href], img, picture"
      SKIPPED = %w[script style template].freeze
      CONTENT = %w[pre blockquote textarea].freeze
      WORDED = /[\p{L}\p{N}]/.freeze
      HEADINGS = "h1, h2, h3, h4, h5, h6"
      MEDIA = "img, picture, video, audio, figure, iframe, svg, canvas"
      BLOCKS = "div, p, li, h2, h3, h4, h5, h6, ul, ol, article, section, figure, table, blockquote, pre"
      MEDIA_NAMES = MEDIA.split(", ").freeze
      Section = Struct.new(:idxs, :chars)

      private

      def remove_related_sections
        return unless @page_type == :product || (@page_type == :article && @mode == :article)

        stats = @stats
        return if stats.shared_cb_group || stats.has_keyless || stats.outer_ancestor_keys

        sections = related_sections
        return if sections.empty?

        total = stats.chars_arr[@root_idx] || 0
        cut = sections.sum(&:chars)
        return if @page_type == :article && (cut > total * MAX_SHARE || total - cut < ARTICLE_LEFT)
        return if total - cut < MIN_LEFT

        nodes = stats.nodes
        sections.each do |section|
          section.idxs.each do |idx|
            next unless live_at?(idx, @root_idx)

            length = Dom.text(nodes[idx]).length
            @related_cut += length if remove_at(idx, nodes[idx])
          end
        end
      end

      def related_sections
        subtree_end = @stats.subtree_end
        nodes = @stats.nodes
        sections = []
        covered = -1
        each_label_candidate do |idx, level|
          next if idx <= covered

          kind = related_label(nodes[idx])
          next unless kind && live_at?(idx, @root_idx) && !in_code_at?(idx)

          section = related_section(idx, level, kind)
          next unless section

          sections << section
          covered = section.idxs.map { |taken| subtree_end[taken] }.max
        end
        @page_type == :article ? at_the_end(sections) : sections
      end

      def at_the_end(sections)
        kept = []
        taken = []
        sections.reverse_each do |section|
          next if text_after(section.idxs.last, taken) > MAX_TEXT_AFTER

          kept.unshift(section)
          taken.unshift(*section.idxs)
        end
        kept
      end

      def each_label_candidate
        stats = @stats
        nodes = stats.nodes
        names = (stats.names_arr ||= Array.new(nodes.size))
        root_idx = @root_idx
        root_end = @root_end
        if (headings = stats.heading_indices)
          pos = headings.bsearch_index { |idx| idx > root_idx }
          return unless pos

          while pos < headings.size && (idx = headings[pos]) <= root_end
            level = LABEL_LEVELS[names[idx] || (names[idx] = nodes[idx].name)]
            yield idx, level if level
            pos += 1
          end
          return
        end

        subtree_end = stats.subtree_end
        i = root_idx + 1
        while i <= root_end
          removed = stats.removed_arr
          if removed && removed[i]
            i = subtree_end[i] + 1
            next
          end
          level = LABEL_LEVELS[names[i] || (names[i] = nodes[i].name)]
          yield i, level if level
          i += 1
        end
      end

      def related_label(node)
        content = node.content
        return nil if content.bytesize > MAX_LABEL * 4

        text = Dom.squish!(content)
        return nil if text.empty? || text.length > MAX_LABEL

        text = text.downcase(:fold)
        if @page_type == :product
          :cross_sell if text.match?(Patterns::CROSS_SELL_HEADING)
        elsif text.match?(Patterns::RECIRCULATION_HEADING)
          :recirculation
        end
      end

      def related_section(label_idx, level, kind)
        stats = @stats
        parent_idx = stats.parent_idx
        chars = stats.chars_arr
        nodes = stats.nodes
        label_chars = chars[label_idx] || 0
        needed = [label_chars * 2, MIN_CARDS_TEXT].max
        limit = (chars[@root_idx] || 0) * MAX_SHARE
        holder = label_idx
        loop do
          parent = parent_idx[holder]
          break if parent.nil? || parent <= @root_idx || content_beside?(nodes[holder], :previous_sibling)

          held = chars[parent] || 0
          break if held > limit

          counts = nil
          if held - label_chars >= needed
            cards, shape = cards_beside(nodes[parent], nodes[holder])
            return nil if shape && card_among_cards?(holder, label_idx, shape, shape["class"])

            counts = cards && teaser_counts(cards, kind)
            break if counts.nil?
          end
          break if section_boundary?(parent, level, label_idx)

          if counts && teasers?(counts, kind)
            return Section.new([parent], held) if each_a_card?(cards)

            break
          end
          break if content_beside?(nodes[holder], :next_sibling)

          holder = parent
        end
        sibling_section(holder, label_idx, level, kind)
      end

      def cards_beside(container, holder)
        cards = []
        shape = nil
        child = container.child
        while child
          if child != holder && !(child.element? && SKIPPED.include?(child.name))
            held = child.element? || child.text? || child.cdata? ? Dom.char_count(child.content) : 0
            if held > MIN_CARDS_TEXT
              return nil unless child.element?

              shape ||= child
              return nil if shape.name != child.name || shape["class"] != child["class"]
            elsif held.positive? && child.element? && (Dom.heading?(child) || child.at_css(HEADINGS))
              return nil
            end
            cards << child
          end
          child = child.next_sibling
        end
        [cards, shape]
      end

      def content_beside?(node, direction)
        sibling = node.public_send(direction)
        while sibling
          unless sibling.element? && SKIPPED.include?(sibling.name)
            return true if sibling.element? && (MEDIA_NAMES.include?(sibling.name) || sibling.at_css(MEDIA))
            return true if worded?(sibling) && (direction == :previous_sibling || !label_companion?(sibling))
          end
          sibling = sibling.public_send(direction)
        end
        false
      end

      def label_companion?(node)
        text = Dom.text(node)
        return true if text.match?(AD)
        return false unless @page_type == :product && node.element?

        if text.casecmp?("See all")
          links = node.css_impl("a[href]")
          return false unless links.size == 1 && Dom.text(links.first) == text

          return Dom.signature(links.first).match?(/\b(?:recs|recommendations?)\b/)
        end
        node.name == "div" && text.match?(Dom::UUID) && split_ad_label?(node)
      end

      def split_ad_label?(node)
        parts = Dom.children(node)
        parts = Dom.children(parts.first) while parts.one? && parts.first.name == "div"
        labels = Hash.new { |hash, key| hash[key] = +"" }
        parts.each do |part|
          return false unless part.name == "span" && !part.first_element_child

          text = Dom.text(part)
          next if text.empty? || text.match?(/\A#{Dom::UUID}\z/)
          return false if text.length > 1

          labels[Dom.signature(part)] << text
        end
        labels.values.any? { |label| label.match?(AD) }
      end

      def text_after(idx, taken)
        stats = @stats
        subtree_end = stats.subtree_end
        parent_idx = stats.parent_idx
        chars = stats.chars_arr
        lchars = stats.lchars_arr
        total = 0
        steps = 0
        current = idx
        while current > @root_idx
          parent = parent_idx[current]
          last = subtree_end[parent]
          j = subtree_end[current] + 1
          while j <= last
            removed = stats.removed_arr
            total += own_text(j, subtree_end[j], taken, chars, lchars) unless removed && removed[j]
            return total if total > MAX_TEXT_AFTER
            return MAX_TEXT_AFTER + 1 if (steps += 1) > MAX_STEPS_AFTER

            j = subtree_end[j] + 1
          end
          total += loose_text_after(stats.nodes[current])
          return total if total > MAX_TEXT_AFTER

          current = parent
        end
        total
      end

      def loose_text_after(node)
        chars = 0
        steps = 0
        sibling = node.next_sibling
        while sibling && chars <= MAX_TEXT_AFTER && (steps += 1) <= MAX_STEPS_AFTER
          chars += Dom.char_count(sibling.content) if sibling.text? || sibling.cdata?
          sibling = sibling.next_sibling
        end
        sibling ? MAX_TEXT_AFTER + 1 : chars
      end

      def own_text(first, last, taken, chars, lchars)
        text = (chars[first] || 0) - (lchars[first] || 0)
        at = taken.bsearch_index { |idx| idx >= first }
        while at && (idx = taken[at]) && idx <= last
          text -= (chars[idx] || 0) - (lchars[idx] || 0)
          at += 1
        end
        text
      end

      def card_among_cards?(holder, label_idx, card, classes)
        return false if holder == label_idx

        node = @stats.nodes[holder]
        return false unless node.name == card.name && node["class"] == classes

        chars = @stats.chars_arr
        return true if (chars[holder] || 0) > (chars[label_idx] || 0) || linked_title?(@stats.nodes[label_idx])

        elements_beside_label?(holder, label_idx)
      end

      def elements_beside_label?(holder, label_idx)
        parent_idx = @stats.parent_idx
        subtree_end = @stats.subtree_end
        wrappers = 0
        idx = parent_idx[label_idx]
        while idx && idx > holder
          wrappers += 1
          idx = parent_idx[idx]
        end
        subtree_end[holder] - holder > wrappers + 1 + subtree_end[label_idx] - label_idx
      end

      def sibling_section(holder, label_idx, level, kind)
        stats = @stats
        nodes = stats.nodes
        subtree_end = stats.subtree_end
        chars = stats.chars_arr
        lchars = stats.lchars_arr
        parent = stats.parent_idx[holder]
        return nil if parent.nil? || parent < @root_idx

        limit = (chars[@root_idx] || 0) * MAX_SHARE
        total = chars[holder] || 0
        parent_end = subtree_end[parent]
        idxs = [holder]
        cards = []
        first = nil
        linked = 0.0
        j = subtree_end[holder] + 1
        while j <= parent_end
          removed = stats.removed_arr
          if removed && removed[j]
            j = subtree_end[j] + 1
            next
          end
          node = nodes[j]
          held = chars[j] || 0
          if held.positive?
            classes = node["class"]
            share = (lchars[j] || 0).fdiv(held)
            if first.nil?
              return nil if card_among_cards?(holder, label_idx, node, classes)

              linked = share
            elsif node.name != first.name || classes != first["class"] || share.positive? != linked.positive? || share < linked * LINKED_SHARE
              break
            end
            break if (classes.nil? || classes.strip.empty?) && share < LINKED_SHARE
          elsif first
            break
          end
          return nil if total + held > limit || cards.size >= MAX_CARDS
          break if text_between?(node) || teaser_counts([node], nil).nil? || section_boundary?(j, level)

          total += held
          first ||= node if held.positive?
          idxs << j
          cards << node
          j = subtree_end[j] + 1
        end
        return nil if first.nil?

        counts = teaser_counts(cards, kind)
        Section.new(idxs, total) if counts && teasers?(counts, kind) && each_a_card?(cards)
      end

      def text_between?(node)
        sibling = node.previous_sibling
        while sibling && !sibling.element?
          return true if (sibling.text? || sibling.cdata?) && sibling.content.match?(WORDED)

          sibling = sibling.previous_sibling
        end
        false
      end

      def section_boundary?(idx, level, label_idx = nil)
        stats = @stats
        nodes = stats.nodes
        names = stats.names_arr
        subtree_end = stats.subtree_end
        last = subtree_end[idx]
        j = idx
        while j <= last
          removed = stats.removed_arr
          if removed && removed[j]
            j = subtree_end[j] + 1
            next
          end
          name = names[j] || (names[j] = nodes[j].name)
          return true if name == "h1"
          return true if name == "li" && worded?(nodes[j]) && !nodes[j].at_css(LINKS_AND_PICTURES)

          found = LABEL_LEVELS[name]
          return true if j != label_idx && found && found <= level && (!linked_title?(nodes[j]) || related_label(nodes[j]))

          j += 1
        end
        false
      end

      def linked_title?(heading)
        text = Dom.text(heading)
        return true if text.empty?

        parent = heading.parent
        link = heading.at_css("a[href]")
        link ||= parent if parent&.element? && parent.name == "a" && parent.key?("href")
        !link.nil? && Dom.text(link).length >= text.length
      end

      def teaser_counts(cards, kind)
        titles = 0
        excerpts = 0
        links = 0
        images = 0
        after_excerpt = false
        stack = cards.reverse
        until stack.empty?
          node = stack.pop
          holder = node.element?
          if holder
            name = node.name
            next if SKIPPED.include?(name)
            return nil if CONTENT.include?(name) || (name == "table" && Tables.data_table?(node))

            links += 1 if name == "a" && node.key?("href")
            images += 1 if name == "img"
            if block_children?(node)
              stack.concat(Dom.children(node).reverse)
              next
            end
            holder = name != "a" && name != "img" && !node.first_element_child.nil?
          elsif !node.text? && !node.cdata?
            next
          end
          words = word_count(node.content)
          if words > EXCERPT_WORDS
            return nil unless node.element? && node.at_css(BLOCKS)

            stack.concat(Dom.children(node).reverse)
            next
          end
          if holder
            if kind == :recirculation
              links += node.css_impl("a[href]").size
            elsif kind == :cross_sell && links + images < MIN_TITLES
              links += node.css_impl("a[href]").size
              images += node.css_impl("img").size
            end
          end
          next if words.zero?

          if words >= LONG_WORDS
            return nil if after_excerpt

            excerpts += 1
            after_excerpt = true
          else
            titles += 1
            after_excerpt = false
          end
        end
        [titles, excerpts, links, images]
      end

      def teasers?(counts, kind)
        titles, excerpts, links, images = counts
        return false if titles < MIN_TITLES || titles < excerpts
        return links + images >= MIN_TITLES if kind == :cross_sell

        links >= MIN_TITLES && links >= excerpts
      end

      def each_a_card?(cards)
        items = cards.select { |card| worded?(card) }
        CARD_WRAPPERS.times do
          wrapper = items.first
          break unless items.size == 1 && wrapper.element?

          items = Dom.children(wrapper).select { |child| worded?(child) }
        end
        items.all? { |item| item.element? && (LINKING.include?(item.name) || !item.at_css(LINKS_AND_PICTURES).nil?) }
      end

      def worded?(node)
        (node.element? || node.text? || node.cdata?) && node.content.match?(WORDED)
      end

      def block_children?(node)
        child = node.first_element_child
        while child
          return true if Dom.block?(child)

          child = child.next_element
        end
        false
      end

      def word_count(content)
        return 0 unless content.match?(WORDED)

        text = Dom.squish!(content)
        words = text.count(" ") + 1
        text.ascii_only? ? words : words + text.scan(WIDE).size
      end
    end
    include RelatedSections
  end
end
