# frozen_string_literal: true

module Nokodown
  # What a forum post or a listing's card says again or counts once the
  # content is chosen: a post's like count in schema.org markup
  # (Discourse), and a link laid over a card so that all of it opens the
  # story, which the card's linked heading labels (dev.to).
  module CardFurniture
    COUNTERS = "[itemprop~=interactionStatistic]"
    LIKES = "data-nokodown-likes"
    LIKE_ACTION = %r{\A(?:https?:)?//schema\.org/LikeAction\z}i.freeze
    # The count, maybe with a word or two for it ("1 Like", "1,204 Likes").
    LIKE_COUNT = /\A(\d[\d.,]*)(?:\s\p{L}+){0,2}\z/.freeze
    COUNTER_PARTS = Set.new(%w[meta span]).freeze
    OVERLAYS = "a[aria-labelledby]"
    COMBINED_SELECTOR = ":is([#{LIKES}], #{OVERLAYS})"
    MEDIA = Set.new(%w[img picture video audio iframe]).freeze
    WORD = /[\p{L}\p{N}]/.freeze
    # How many nodes before one are read for its nearest content.
    LOOKBACK = 200

    module_function

    # Before <meta> elements go with the other junk.
    def mark(body)
      marked = false
      body.css_impl(COUNTERS).each do |counter|
        if like_counter?(counter)
          counter[LIKES] = ""
          marked = true
        end
      end
      marked
    end

    def remove(nodes)
      mutated = false
      overlays = nil
      nodes.each do |root|
        hits = root.css_impl(COMBINED_SELECTOR)
        next if hits.empty?

        likes = nil
        hits.each do |node|
          if node.key?(LIKES)
            (likes ||= []) << node
          else
            (overlays ||= []) << [node, root]
          end
        end
        likes&.each do |counter|
          if after_text?(counter, root)
            counter.remove
            mutated = true
          end
        end
      end
      if overlays
        mutated = true if remove_overlays(overlays, nodes)
      end
      mutated
    end

    # The counter's type and count are in <meta> elements beside the count
    # it shows. Only a counter of a few bare spans is read, so nested ones
    # are not read again for each of their ancestors, and only one on a
    # line of its own: in a sentence the count is part of it.
    def like_counter?(counter)
      children = counter.element_children
      return false unless %w[div span].include?(counter.name) && children.size <= 4
      return false unless children.all? { |child| COUNTER_PARTS.include?(child.name) && child.first_element_child.nil? }

      count = Dom.text(counter)[LIKE_COUNT, 1]&.delete(".,")
      return false unless count && children.any? { |child| like_action?(child) }

      children.any? { |child| meta?(child, "userInteractionCount", count) } && own_line?(counter)
    end

    # Whether the nearest content before the node is text outside a
    # heading. What is removed then leaves the end of a line of text, not
    # a heading without a section or two rows of images that read as one
    # shown twice. Content too far back to read counts as none.
    def after_text?(node, root)
      budget = [LOOKBACK]
      until node.nil? || node == root
        sibling = node.previous_sibling
        while sibling
          found = last_content(sibling, budget)
          return found unless found.nil?

          sibling = sibling.previous_sibling
        end
        node = node.parent
        return false if node && Dom.heading?(node) || (budget[0] -= 1).negative?
      end
      false
    end

    # True for text, false for media, a heading or too much to read, nil
    # for nothing.
    def last_content(node, budget)
      return nil if node.type == Stats::COMMENT_NODE

      return false if (budget[0] -= 1).negative?
      return node.content.match?(WORD) || nil if node.text?
      return nil unless node.element?
      return false if MEDIA.include?(node.name) || node.name == "hr"
      return Dom.text(node).match?(WORD) || node.at_css(MEDIA.to_a.join(",")) ? false : nil if Dom.heading?(node)

      Dom.children(node).reverse_each do |child|
        found = last_content(child, budget)
        return found unless found.nil?
      end
      nil
    end

    def own_line?(node)
      until node.nil? || Dom::BLOCK.include?(node.name)
        neighbors = [neighbor(node, :previous_sibling), neighbor(node, :next_sibling)].compact
        return neighbors.all? { |other| line_break?(other) } if neighbors.any?

        node = node.parent
      end
      true
    end

    def line_break?(node)
      node.element? && (Dom::BLOCK.include?(node.name) || node.name == "br")
    end

    def neighbor(node, step)
      node = node.send(step)
      node = node.send(step) while node && !node.element? && (node.type == Stats::COMMENT_NODE || Dom.text(node).empty?)
      node
    end

    def like_action?(node)
      node.name == "meta" && node["itemprop"].to_s.split.include?("interactionType") &&
        node["content"].to_s.strip.match?(LIKE_ACTION)
    end

    def meta?(node, property, content)
      node.name == "meta" && node["itemprop"].to_s.split.include?(property) && node["content"].to_s.strip == content
    end

    # Only an overlay of bare text on a line of its own goes. The heading is
    # looked for in the chosen content only, so one left out of it leaves
    # the overlay as the card's title.
    def remove_overlays(overlays, nodes)
      mutated = false
      titles = {}
      nodes.each { |root| root.css_impl("a[id]").each { |link| titles[link["id"]] ||= link } }
      texts = {}
      overlays.each do |overlay, root|
        title = titles[overlay["aria-labelledby"].strip]
        next if title.nil? || title == overlay || overlay.first_element_child || !same_target?(title, overlay)

        text = texts[title["id"]] ||= Dom.text(title)
        next unless !text.empty? && Dom.text(overlay) == text && own_line?(overlay)

        if card_title?(title, overlay.parent) && after_text?(overlay, root)
          overlay.remove
          mutated = true
        end
      end
      mutated
    end

    def same_target?(link, other)
      target = UrlResolver.normalize(link["href"])
      !target.empty? && target == UrlResolver.normalize(other["href"])
    end

    # A heading in the card, which words after it in the card, other than
    # an overlay, keep from being the content's last block, a heading
    # without a section.
    def card_title?(title, card)
      heading = nil
      node = title
      until node.nil? || node == card
        heading ||= node if Dom.heading?(node)
        return !heading.nil? && text_after?(heading, card) if node.parent == card

        node = node.parent
      end
      false
    end

    def text_after?(node, card)
      until node == card
        sibling = node.next_sibling
        while sibling
          return true if sibling.type != Stats::COMMENT_NODE && !overlay?(sibling) && Dom.text(sibling).match?(WORD)

          sibling = sibling.next_sibling
        end
        node = node.parent
      end
      false
    end

    def overlay?(node)
      node.element? && node.name == "a" && node.key?("aria-labelledby")
    end
  end
end
