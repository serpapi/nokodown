# frozen_string_literal: true

module Nokodown
  class Pruner
    module CallsToAction
      private

      def destination(link)
        href = UrlResolver.normalize(link["href"])
        href unless href.empty? || href.start_with?("#") || UrlResolver.script?(href)
      end

      def links_of(node)
        (node.name == "a" ? [node] : node.css_impl("a[href]").to_a).select { |link| destination(link) }
      end

      def download?(node, links = links_of(node))
        links.any? { |link| destination(link).sub(/[?#].*/m, "").match?(DOWNLOAD) }
      end

      def only_link_in_card?(node, card, links = links_of(node))
        key_attr = (@stats && @stats.lazy_keys) ? Dom::FUSED_KEY : Dom::KEY
        if @stats && @stats.lazy_keys
          own = links.map do |link|
            link[key_attr] || (Dom::FORMATTING.include?(link.name) ? nil : (link[key_attr] = "L#{@lazy_seq += 1}"))
          end
        else
          own = links.map { |link| link[key_attr] }
        end
        return false if own.empty? || card.nil?

        card = card_links(card)
        return false unless card.keys.all? { |key| own.include?(key) }

        links = card.links
        while card.read < links.size && card.keys.size <= CARD_KEYS
          link = links[card.read]
          card.read += 1
          next unless destination(link)

          key = if @stats && @stats.lazy_keys
                  link[key_attr] || (Dom::FORMATTING.include?(link.name) ? nil : (link[key_attr] = "L#{@lazy_seq += 1}"))
                else
                  link[key_attr]
                end
          next if card.keys.include?(key)

          card.keys << key
          return false unless own.include?(key)
        end
        return true if card.keys.size <= CARD_KEYS

        (card.read...links.size).none? do |index|
          link = links[index]
          next false unless destination(link)

          key = if @stats && @stats.lazy_keys
                  link[key_attr] || (Dom::FORMATTING.include?(link.name) ? nil : (link[key_attr] = "L#{@lazy_seq += 1}"))
                else
                  link[key_attr]
                end
          !own.include?(key)
        end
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

      def call_to_action?(node, node_idx, role_btn = false)
        return false unless role_btn || button?(node)
        if @strict_ws
          c = @stats.chars_arr[node_idx] || -1
          return false if c > 40
        end

        text = Dom.text(node)
        return false if text.length > 40 || text.split.size > 6 || text.match?(/\d/)
        return false if has_cta_parts?(node, node_idx)
        return false if in_label_holder?(node, node_idx)

        # FAQ questions and section titles that open a disclosure; the toggle
        # may be a wrapper around the styled label.
        wrappers = wrappers(node, text, node_idx)
        return false if text.end_with?("?") || wrappers.any? { |wrapper| toggle?(wrapper) }

        links = links_of(node)
        return false if download?(node, links) || only_link_in_card?(node, wrappers.last.parent, links)

        # In a data table the button is a cell value, like a plan's "Order" column.
        return false if inside_sentence?(wrappers)
        return true if @tree_has_table == false

        !in_data_table_at?(node_idx)
      end

      def has_cta_parts?(node, node_idx)
        se_arr = @stats.subtree_end
        end_j = se_arr[node_idx]
        return false if end_j == node_idx

        if end_j - node_idx <= 32
          names = @stats.names_arr
          rem = @stats.removed_arr
          parts = CALL_TO_ACTION_PART_NAMES
          nodes = @stats.nodes
          j = node_idx + 1
          while j <= end_j
            if rem && rem[j]
              j = se_arr[j] + 1
              next
            end
            nm = names[j] || (names[j] = nodes[j].name)
            return true if parts.include?(nm)

            j += 1
          end
          return false
        end
        !node.at_css_impl(CALL_TO_ACTION_PARTS).nil?
      end

      def in_label_holder?(node, node_idx)
        holders = LABEL_HOLDER_NAMES
        pidx_arr = @stats.parent_idx
        names = @stats.names_arr
        nodes = @stats.nodes
        cur = pidx_arr[node_idx]
        root_idx = @root_idx
        while cur >= root_idx
          nm = names[cur] || (names[cur] = nodes[cur].name)
          return true if holders.include?(nm)

          cur = pidx_arr[cur]
        end
        anc = nodes[root_idx].parent
        while anc
          return true if anc.element? && holders.include?(anc.name)

          anc = anc.parent
        end
        false
      end

      def in_data_table_at?(node_idx, verdicts = {})
        nodes = @stats.nodes
        names = @stats.names_arr
        pidx_arr = @stats.parent_idx
        root_idx = @root_idx
        cur = node_idx
        while cur >= root_idx
          nm = names[cur] || (names[cur] = nodes[cur].name)
          if nm == "table"
            table = nodes[cur]
            return true if known(verdicts, table) { Tables.data_table?(table) }
          end
          break if cur == root_idx

          cur = pidx_arr[cur]
        end
        anc = nodes[root_idx].parent
        while anc
          if anc.element? && anc.name == "table"
            return true if known(verdicts, anc) { Tables.data_table?(anc) }
          end
          anc = anc.parent
        end
        false
      end

      def button?(node)
        return true if node["role"] == "button"
        return false unless node["class"]&.match?(BUTTON_WORD) || node["id"]&.match?(BUTTON_WORD)

        tokens = Dom.signature(node).split
        tokens.any? { |token| token.match?(BUTTON_CLASS) } && tokens.none? { |token| token.match?(LINK_STYLED_BUTTON) }
      end

      # The node and the elements around it that hold nothing else, such as the
      # link of an accordion title around a styled label.
      def wrappers(node, text, node_idx)
        chain = [node]
        tlen = text.length
        if node_idx >= 0 && @strict_ws &&
           @stats.shared_cb_group.nil? && @stats.keyless_idxs.nil?
          chars_arr = @stats.chars_arr
          cn = chars_arr[node_idx] || -1
          if cn >= 0
            pidx_arr = @stats.parent_idx
            nodes = @stats.nodes
            root_idx = @root_idx
            cur = pidx_arr[node_idx]
            while cur >= root_idx
              return chain if (chars_arr[cur] || -1) != cn

              pnode = nodes[cur]
              return chain unless text_length(pnode) == tlen && Dom.text(pnode) == text

              chain << pnode
              cur = pidx_arr[cur]
            end
            parent = nodes[root_idx].parent
            while parent&.element? && text_length(parent) == tlen && Dom.text(parent) == text
              chain << parent
              parent = parent.parent
            end
            return chain
          end
        end
        parent = node.parent
        while parent&.element? && text_length(parent) == tlen && Dom.text(parent) == text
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
        lazy = @stats && @stats.lazy_keys
        key_attr = lazy ? Dom::FUSED_KEY : Dom::KEY
        key = node[key_attr]
        if key.nil? && lazy && !Dom::FORMATTING.include?(node.name)
          key = node[key_attr] = "L#{@lazy_seq += 1}"
        end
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
        if @stats && (@stats.shared_keys || @stats.has_keyless)
          @stats.ensure_all_keys! if @stats.lazy_keys
          return @running_text[Dom.key(parent)] ||= parent.children.sum { |child| running_text_length(child) }
        end
        known(@running_text, parent) { parent.children.sum { |child| running_text_length(child) } }
      end

      def running_text_length(child)
        return Dom.text(child).length if child.text?
        return 0 if !child.element? || Dom.block?(child) || button?(child)

        Dom.text(child).length
      end


      def classify_button_class_bits(cl)
        return 16 unless cl.ascii_only? ? cl.match?(BUTTON_WORD_ASCII) : cl.match?(BUTTON_WORD_UTF8)

        tokens = Dom.class_signature(cl).split
        if tokens.any? { |t| t.match?(LINK_STYLED_BUTTON) }
          48
        elsif tokens.any? { |t| t.match?(BUTTON_CLASS) }
          24
        else
          16
        end
      end


      def remove_calls_to_action_in_index(root)
        @stats.ensure_all_keys! if @stats && @stats.lazy_keys && (@stats.shared_keys || @stats.has_keyless)
        @running_text = {}
        @text_lengths = {}
        @card_links = {}

        stats = @stats
        nodes = stats.nodes
        root_idx = @root_idx
        to_remove = nil

        if @cta_candidates
          role_btns = @role_btn_candidates
          proved = @cta_btn_proved
          if role_btns.empty?
            @cta_candidates.each do |i|
              next unless live_at?(i, root_idx)

              (to_remove ||= []) << i if call_to_action?(nodes[i], i, !!(proved && proved[i]))
            end
          else
            seen = nil
            @cta_candidates.each do |i|
              next unless live_at?(i, root_idx)

              (seen ||= {})[i] = true
              (to_remove ||= []) << i if call_to_action?(nodes[i], i, !!(proved && proved[i]))
            end
            role_btns.each do |idx|
              next if seen && seen[idx]
              next unless live_at?(idx, root_idx)

              (to_remove ||= []) << idx if call_to_action?(nodes[idx], idx, true)
            end
          end
          to_remove.each { |idx| remove_at(idx, nodes[idx]) } if to_remove
          return
        end

        names_arr = (stats.names_arr ||= Array.new(nodes.size))
        classes_arr = stats.classes_arr
        ids_arr = (stats.ids_arr ||= Array.new(nodes.size))
        subtree_end = stats.subtree_end
        removed_arr = stats.removed_arr
        cta_names = CTA_HASH
        cl_flags = (@furn_cl_flags ||= {}.compare_by_identity)
        role_btns = root.css_impl(ROLE_BTN_SELECTOR).to_a
        rb_pos = 0
        rb_cur = role_btns[0]

        i = root_idx + 1
        root_end = @root_end
        while i <= root_end
          if removed_arr && removed_arr[i]
            i = subtree_end[i] + 1
            next
          end
          node = nodes[i]
          role_btn = false
          if rb_cur && node == rb_cur
            role_btn = true
            rb_pos += 1
            rb_cur = role_btns[rb_pos]
          end
          name = names_arr[i] || (names_arr[i] = node.name)
          if cta_names[name]
            if role_btn
              (to_remove ||= []) << i if call_to_action?(node, i, true)
            else
              proved = button_candidate?(i, node, classes_arr[i], ids_arr, cl_flags)
              (to_remove ||= []) << i if !proved.nil? && call_to_action?(node, i, proved)
            end
          end
          i += 1
        end
        if rb_pos < role_btns.size
          removed_set = to_remove ? to_remove.each_with_object({}) { |k, h| h[k] = true } : nil
          node_map = stats.node_index_map
          role_btns[rb_pos..].each do |rn|
            j = node_map[rn]
            next unless j && j > root_idx && j <= root_end && live_at?(j, root_idx)
            next unless cta_names[names_arr[j] || rn.name]
            next if removed_set && removed_set[j]

            if call_to_action?(rn, j, true)
              (to_remove ||= []) << j
              (removed_set ||= {})[j] = true
            end
          end
        end
        to_remove.each { |idx| remove_at(idx, nodes[idx]) } if to_remove
      end

      def button_candidate?(i, node, cl, ids_arr, cl_flags)
        cfl = 16
        if cl
          cfl = cl_flags[cl]
          if cfl.nil?
            cfl = Patterns.might_be_pruner_furn_raw?(cl) ? classify_button_class_bits(cl) : 16
            cl_flags[cl] = cfl
          elsif (cfl & 16) == 0
            cfl |= classify_button_class_bits(cl)
            cl_flags[cl] = cfl
          end
        end
        return nil if (cfl & 32) != 0

        id = ids_arr[i]
        if id.nil?
          id = node["id"]
          ids_arr[i] = id || false
        end
        has_id = id && !id.empty?
        return true if (cfl & 8) != 0 && !has_id
        return false if (cfl & 8) != 0

        return nil unless has_id && Patterns.might_be_pruner_furn_raw?(id)
        return nil unless id.ascii_only? ? id.match?(BUTTON_WORD_ASCII) : id.match?(BUTTON_WORD_UTF8)

        false
      end


      def remove_calls_to_action(root)
        with_indexed_root(root) { remove_calls_to_action_in_index(root) }
      end
    end
    include CallsToAction
  end
end
