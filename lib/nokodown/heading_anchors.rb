# frozen_string_literal: true

module Nokodown
  # Sites give headings ids made from their text so tables of contents can
  # link to them ("h-what-is-social-media", "related-coverage-2"), and
  # documentation generators put the same id on the section the heading
  # opens. Such an id says what the section is about, not what kind of
  # section it is: "social" in it does not make a share bar. Marked once, so
  # every class/id rule can leave it out.
  module HeadingAnchors
    PREFIX = /\A[a-z][-_]/i.freeze
    COUNTER = /[-_]\d+\z/.freeze
    # XPath, because Lexbor's CSS engine takes longer to match a list of tag names.
    HEADINGS = ".//h1|.//h2|.//h3|.//h4|.//h5|.//h6"

    ASCII_JUNK_FROM = "A-Z\x00-/:-@[-`{-\x7F"
    UNICODE_WORDS = /[\p{L}\p{N}]+/.freeze
    NON_UNICODE_ALNUM = /[^\p{L}\p{N}]/.freeze
    WIDGET_FULL_FURNITURE = /\A#{Patterns::PAGE_FURNITURE}\z/.freeze
    WIDGET_FULL_SECONDARY = /\A#{Patterns::SECONDARY}\z/.freeze
    HEADING_SET = {
      "h1" => true, "h2" => true, "h3" => true, "h4" => true, "h5" => true, "h6" => true
    }.freeze

    module_function

    # Reading the elements around a heading costs about as much as checking
    # eight elements for an id, so a page this dense in headings has its
    # elements checked instead.
    DENSE_HEADINGS = 8
    # Telling whether a heading opens its parent's section takes a step or
    # more. Past one step per heading and this share of the page's elements,
    # headings are taking turns between sections that open with many empty
    # elements, and every element with an id is checked instead.
    STEP_SHARE = 16

    # Only a heading, an element in one or the section one opens has a
    # label, so only the elements around headings are read, each of them
    # once: a label can be the text of a whole section, and a section can
    # hold thousands of headings. Where headings are most of the page, or
    # telling which sections they open takes long, every element with an id
    # is read instead, which marks the same elements.
    def mark(root, elements = nil, headings: nil, el_count: nil, removed_arr: nil, subtree_end: nil, shared_stats: nil)
      if headings.nil?
        heading_set = root.xpath(HEADINGS)
        return false if heading_set.empty?

        headings = heading_set.to_a
      elsif headings.empty?
        return false
      end

      if el_count
        count = el_count
      else
        el_set = elements || root.xpath(Dom::ELEMENTS_XPATH)
        count = el_set.size
      end
      if headings.size * DENSE_HEADINGS <= count
        sections = sections(headings, root, [headings.size + count / STEP_SHARE])
        if sections
          marked = [false]
          return marked[0] if mark_around_headings(headings, sections, marked, shared_stats)
        end
      end

      marked = false
      if elements
        i = elements.first == root ? 1 : 0
        len = elements.size
        while i < len
          if removed_arr && removed_arr[i]
            i = subtree_end[i] + 1
            next
          end
          node = elements[i]
          marked = true if node.key?("id") && mark_anchor(node, shared_stats, i)
          i += 1
        end
      else
        (el_set || root.xpath(Dom::ELEMENTS_XPATH)).to_a.each do |node|
          marked = true if node.key?("id") && mark_anchor(node, shared_stats)
        end
      end
      marked
    end

    # Same marking as #mark, walking the element index recorded by Stats.
    def mark_indexed(root, stats)
      live_h = stats.heading_indices
      return false if live_h.nil? || live_h.empty?

      nodes = stats.nodes
      names_arr = stats.names_arr
      parent_idx = stats.parent_idx
      subtree_end = stats.subtree_end
      removed_arr = stats.removed_arr
      chars_arr = stats.chars_arr
      count = stats.surviving_el_count || (nodes.size - 1)

      if live_h.size * DENSE_HEADINGS <= count
        found_idx = []
        found_kind = []
        last_p = 0
        left = live_h.size + count / STEP_SHARE
        aborted = false
        i = 0
        hlen = live_h.size
        while i < hlen
          hi = live_h[i]
          if nodes[hi].key?("id")
            found_idx << hi
            found_kind << 0
          end
          hse = subtree_end[hi]
          if hse > hi
            c = hi + 1
            while c <= hse
              if removed_arr && removed_arr[c]
                c = subtree_end[c] + 1
                next
              end
              if !HEADING_SET[names_arr[c]] && nodes[c].key?("id")
                found_idx << c
                found_kind << 0
              end
              c = subtree_end[c] + 1
            end
          end

          pidx = parent_idx[hi]
          if pidx != last_p
            last_p = pidx
            if pidx > 0 && !HEADING_SET[names_arr[pidx]]
              gp = parent_idx[pidx]
              unless gp > 0 && HEADING_SET[names_arr[gp]]
                open_state = opening_at?(pidx, hi, names_arr, subtree_end, removed_arr, left)
                if open_state.nil?
                  aborted = true
                  break
                end
                left = open_state[1]

                if open_state[0] && nodes[pidx].key?("id")
                  found_idx << pidx
                  found_kind << hi
                end
              end
            end
          end
          i += 1
        end

        unless aborted
          return false if found_idx.empty?

          if (sg = stats.shared_groups)
            gid_map = stats.shared_member_gid_map
            has_shared = if gid_map
                           found_idx.any? { |c| gid_map[c] }
                         else
                           shared_set = {}
                           sg.each_value { |members| members.each { |c| shared_set[c] = true } }
                           found_idx.any? { |c| shared_set[c] }
                         end
            if has_shared
              return mark(root, nodes, headings: live_h.map { |h| nodes[h] }, el_count: count,
                          removed_arr: removed_arr, subtree_end: subtree_end, shared_stats: stats)
            end
          end

          marked = false
          j = 0
          flen = found_idx.size
          while j < flen
            idx = found_idx[j]
            kind = found_kind[j]
            if kind == 0
              marked = true if mark_candidate(nodes[idx], nodes[idx], chars_arr[idx])
            elsif empty_before?(idx, kind, nodes, chars_arr, subtree_end, removed_arr)
              marked = true if mark_candidate(nodes[idx], nodes[kind], chars_arr[kind])
            end
            j += 1
          end
          return marked
        end
      end

      mark(root, nodes, headings: live_h.map { |h| nodes[h] }, el_count: count,
           removed_arr: removed_arr, subtree_end: subtree_end,
           shared_stats: stats.shared_groups ? stats : nil)
    end

    def opening_at?(pidx, hi, names_arr, subtree_end, removed_arr, left)
      c = pidx + 1
      while c < hi
        if removed_arr && removed_arr[c]
          c = subtree_end[c] + 1
          next
        end
        return nil if (left -= 1) < 0
        return [false, left] if HEADING_SET[names_arr[c]]

        cse = subtree_end[c]
        return [false, left] if cse > c && has_live_child?(c, cse, subtree_end, removed_arr)

        c = cse + 1
      end
      [true, left]
    end

    def has_live_child?(idx, se, subtree_end, removed_arr)
      return true unless removed_arr

      d = idx + 1
      while d <= se
        return true unless removed_arr[d]

        d = subtree_end[d] + 1
      end
      false
    end

    def empty_before?(idx, heading_idx, nodes, chars_arr, subtree_end, removed_arr)
      c = idx + 1
      while c < heading_idx
        if removed_arr && removed_arr[c]
          c = subtree_end[c] + 1
          next
        end
        return false if chars_arr[c] != 0 || !nodes[c].content.strip.empty?

        c = subtree_end[c] + 1
      end
      true
    end

    def mark_candidate(target, label_node, label_chars)
      return false if label_chars == 0

      lbl = Dom.text(label_node)
      txt = compact(lbl)
      return false if txt.empty? || !id_matches?(target["id"], txt) || junk?(lbl)

      target[Dom::ANCHOR] = "1"
      true
    end

    # A heading's parent has a label only when the heading opens its section,
    # so it is read from that heading alone, unless it is read as a heading
    # or as a heading's child already. Headings in one section mostly follow
    # each other, and one that shares the last one's parent does not open it.
    # The sections headings open are listed first, with the index of their
    # heading, so nothing is read when the steps in +left+ run out: nil then.
    # Their ids are not looked at here: a parent that headings take turns
    # with another would have its id looked up once per turn.
    def sections(headings, root, left)
      sections = []
      last = root
      index = 0
      len = headings.size
      while index < len
        heading = headings[index]
        parent = heading.parent
        if parent != last
          last = parent
          if parent != root && labelled_apart?(parent, root)
            opening = opening?(heading, parent, left)
            return if opening.nil?

            sections << [index, parent] if opening
          end
        end
        index += 1
      end
      sections
    end

    # Lists the elements with an id around the headings, each section after
    # its heading, then marks those that are anchors. The parser repeats an
    # element left open or closed out of order, and its copies share one
    # list of attributes: a mark added through one copy can be lost when
    # another gains an attribute, so copies have to be marked in document
    # order. An attribute names as its element the first copy it is asked
    # for through, so two listed copies cannot both be named by their id.
    # Where a listed element is not, which takes no reading of the id,
    # nothing is read and false is returned, so every element with an id is
    # read instead. A copy listed alone is marked as in document order.
    def mark_around_headings(headings, sections, marked = nil, shared_stats = nil)
      sections << [headings.size]
      at = 0
      found = []
      index = 0
      len = headings.size
      next_section = sections[0][0]
      while index < len
        heading = headings[index]
        mark_around(heading, found)
        if next_section == index
          parent = sections[at][1]
          at += 1
          next_section = sections[at][0]
          found << parent if parent.key?("id")
        end
        index += 1
      end
      return true if found.empty?
      return false if found.any? { |node| node.attribute("id").parent != node }

      idx = 0
      flen = found.size
      while idx < flen
        marked[0] = true if mark_anchor(found[idx], shared_stats) && marked
        idx += 1
      end
      true
    end

    def mark_around(heading, found)
      found << heading if heading.key?("id")
      child = heading.first_element_child
      while child
        found << child if child.key?("id") && !Dom.heading?(child)
        child = child.next_element
      end
    end

    def mark_anchor(node, shared_stats = nil, node_idx = nil)
      return false unless anchor?(node)

      if shared_stats && (sg = shared_stats.shared_groups) && Dom::FORMATTING.include?(node.name)
        nodes = shared_stats.nodes
        gid_map = shared_stats.shared_member_gid_map
        gid = nil
        if gid_map
          if node_idx
            gid = gid_map[node_idx]
          else
            probe_key = shared_stats.lazy_keys ? Dom::FUSED_KEY : Dom::KEY
            kv = node[probe_key]
            if kv
              ki = kv.to_i
              gid = gid_map[ki] if ki > 0 && kv == (Dom::KEY_STRINGS[ki] || ki.to_s)
            end
          end
        end
        if gid && (members = sg[gid])
          first_live = members.find { |c| shared_stats.live_index?(c) }
          # Only an anchor written on the first live copy survives Dom.assign_keys.
          nodes[gid][Dom::ANCHOR] = "1" if first_live && (node_idx ? node_idx == first_live : nodes[first_live] == node)
        elsif !gid_map
          matched = false
          sg.each do |g, members|
            idx = members.find { |c| nodes[c] == node }
            next unless idx

            matched = true
            first_live = members.find { |c| shared_stats.live_index?(c) }
            nodes[g][Dom::ANCHOR] = "1" if idx == first_live
            break
          end
          node[Dom::ANCHOR] = "1" unless matched
        else
          node[Dom::ANCHOR] = "1"
        end
      else
        node[Dom::ANCHOR] = "1"
      end
      true
    end

    def labelled_apart?(section, root)
      holder = section.parent
      !Dom.heading?(section) && !(holder != root && Dom.heading?(holder))
    end

    # Whether the heading may open its parent's section: only elements
    # without child elements come before it. Whether they are empty takes
    # reading their text, so #label tells that, and only for a section with
    # an id. Stepping back from the heading passes each element once over
    # all headings. Stepping on from the first child, over text and elements
    # without any content, stops as soon as one is a heading or holds an
    # element, so a section that does not open with the heading is told at
    # once. It steps over text one node at a time, as stepping to the next
    # element would pass all of it again for every heading. Each step is
    # taken from +left+: nil when they run out.
    def opening?(heading, parent, left)
      back = heading.previous_element
      ahead = parent.child
      loop do
        ahead = ahead.next while ahead && ahead.type == Stats::COMMENT_NODE
        return nil if (left[0] -= 1).negative?

        if ahead
          return true if ahead == heading
          return false if Dom.heading?(ahead)

          inner = ahead.element? ? ahead.child : nil
          inner = inner.next while inner && inner.type == Stats::COMMENT_NODE
          inner_next = inner&.next
          inner_next = inner_next.next while inner_next && inner_next.type == Stats::COMMENT_NODE
          return false if inner && (inner.element? || inner_next&.element?)

          ahead = inner ? nil : ahead.next
        end
        return true if back.nil?
        return false if Dom.heading?(back) || back.first_element_child

        back = back.previous_element
      end
    end

    def anchor?(node)
      label = label(node)
      return false if label.nil? || junk?(label)

      text = compact(label)
      !text.empty? && id_matches?(node["id"], text)
    end

    def id_matches?(id, text)
      return true if compact(id) == text

      if id.match?(COUNTER)
        no_counter = id.sub(COUNTER, "")
        return true if compact(no_counter) == text
      end
      return false unless id.match?(PREFIX)

      no_prefix = id.sub(PREFIX, "")
      return true if compact(no_prefix) == text

      if no_prefix.match?(COUNTER)
        no_both = no_prefix.sub(COUNTER, "")
        return compact(no_both) == text
      end
      false
    end

    # A junk label's anchor names the widget under it, which goes too; keeping
    # the heading would leave it without a section. Only its words count: the
    # permalink the anchor markup adds ("¶", "#", a zero-width space) would
    # keep the anchored patterns from matching.
    def junk?(label)
      if label.ascii_only?
        phrase = label.tr(ASCII_JUNK_FROM, "a-z ")
        phrase.squeeze!(" ")
        phrase.strip!
      else
        phrase = label.downcase.scan(UNICODE_WORDS).join(" ")
      end
      return true if phrase.match?(Patterns::NOISE_HEADING) || phrase.match?(Patterns::BOILERPLATE_TEXT)

      slug = phrase.tr(" ", "-")
      return true if Patterns.furniture?(slug) && slug.match?(WIDGET_FULL_FURNITURE)
      return true if Patterns.secondary?(slug) && slug.match?(WIDGET_FULL_SECONDARY)

      slug.match?(Patterns::REVIEWS)
    end

    # The heading itself, a wiki's headline span inside it, or the heading
    # that opens a section (after any empty anchor targets).
    def label(node)
      return Dom.text(node) if Dom.heading?(node) || Dom.heading?(node.parent)

      heading = opening_heading(node)
      heading && Dom.text(heading)
    end

    def opening_heading(node)
      child = node.first_element_child
      child = child.next_element while child && !Dom.heading?(child) && empty?(child)
      child if child && Dom.heading?(child)
    end

    def empty?(node)
      node.first_element_child.nil? && node.content.strip.empty?
    end

    # Slugifiers differ in how they treat case, accents, apostrophes and spaces.
    def compact(string)
      if string.ascii_only?
        out = string.downcase
        out.delete!("^a-z0-9")
        return out
      end

      string.unicode_normalize(:nfkd).downcase.gsub(NON_UNICODE_ALNUM, "")
    end
  end
end
