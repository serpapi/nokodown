# frozen_string_literal: true

module Nokodown
  class Pruner
    module ArticlePasses
      private

      def remove_boilerplate_text(root, selector_order: false)
        nodes = if selector_order
                  TEXT_BLOCK_TAGS.flat_map { |tag| root.css_impl(tag).to_a }
                else
                  root.css(TEXT_BLOCKS).to_a
                end
        nodes.each do |node|
          text = Dom.text(node)
          next if text.empty? || text.length > 200

          boilerplate = text.length <= 80 && text.match?(Patterns::BOILERPLATE_TEXT)
          copyright = !boilerplate && Patterns.copyright?(text) &&
                      node.at_css("img").nil? && !named_in_sentence?(node, text)
          remove(node) if boilerplate || copyright
        end
      end

      def leading_non_ws_offset(content)
        ws = ASCII_WS_BYTE
        pos = 0
        len = content.bytesize
        pos += 1 while pos < len && ws[content.getbyte(pos)]
        pos
      end

      def bp_ascii_prefix_ok?(content)
        b0 = content.getbyte(0)
        b0_tbl = BP_B0
        cls = b0_tbl[b0]
        return false if cls == 0
        return true if cls == 4

        len = content.bytesize
        pos = 0
        if cls == 1
          pos = 1
          pos += 1 while pos < len && b0_tbl[content.getbyte(pos)] == 1
          return false if pos >= len

          b0 = content.getbyte(pos)
          cls = b0_tbl[b0]
          return false if cls == 0
          return true if cls == 4
        end
        return content.include?("c") || content.include?("C") if cls == 3

        rem = len - pos
        return false if rem < 2

        b0 |= 32
        b1 = content.getbyte(pos + 1)
        return true if b1 >= 128
        b1 |= 32 if b1 >= 65 && b1 <= 90
        return b0 == 97 && b1 == 100 if rem == 2

        b2 = content.getbyte(pos + 2)
        return true if b2 >= 128
        b2 |= 32 if b2 >= 65 && b2 <= 90
        if rem >= 4
          b3 = content.getbyte(pos + 3)
          return true if b3 >= 128

          b3_lo = b3 | 32
          if b3_lo >= 97 && b3_lo <= 122
            return true if BP_FOUR_ALPHA[(b0 << 24) | (b1 << 16) | (b2 << 8) | b3_lo]
            return b0 == 97 && b1 == 100 && BP_THREE_END[(97 << 16) | (100 << 8) | b2] ? true : false
          end
        end
        BP_THREE_END[(b0 << 16) | (b1 << 8) | b2] ? true : false
      end

      # A sentence can name the words of a notice ("need not print <i>all rights
      # reserved</i>"); a symbol or a year at the start still makes one.
      def named_in_sentence?(node, text)
        return false unless Boilerplate::PHRASING.include?(node.name) && !text.match?(Patterns::COPYRIGHT_START)

        block = node.parent
        block = block.parent while block&.element? && Boilerplate::PHRASING.include?(block.name)
        return false unless block&.element?

        @sentence_chars ||= {}
        known(@sentence_chars, block) { Dom.char_count(block.content) } - Dom.char_count(text) >= SENTENCE_TEXT
      end


      def node_cleaning_weight(idx, node, classes_arr, ids_arr, has_anchors)
        cl = classes_arr[idx]
        id = ids_arr[idx]
        if id.nil?
          id = node["id"]
          ids_arr[idx] = id || false
        end
        return 0 unless cl || id

        w = 0
        w += Scorer.cleaning_value_weight(cl, nil) if cl && !cl.empty?
        if id && !id.empty?
          idw = Scorer.cleaning_value_weight(id, nil)
          w += idw if idw != 0 && (!has_anchors || !node.key?(Dom::ANCHOR))
        end
        w
      end

      def remove_furniture_passes(root, content_length)
        stats = @stats
        nodes = stats.nodes
        names_arr = (stats.names_arr ||= Array.new(nodes.size))
        classes_arr = stats.classes_arr
        ids_arr = (stats.ids_arr ||= Array.new(nodes.size))
        chars_arr = stats.chars_arr
        subtree_end = stats.subtree_end
        removed_arr = stats.removed_arr
        root_idx = @root_idx
        root_end = @root_end
        strict_ws = @strict_ws
        has_anchors = stats.has_anchors != false

        thread_attr = Dom::THREAD
        thread_arr = stats.thread_arr
        has_thread_known = !thread_arr.nil?
        has_thread = if !@has_thread || thread_arr == false
                       false
                     elsif thread_arr
                       true
                     else
                       !root[thread_attr].nil? || !root.at_css_impl("[#{thread_attr}]").nil?
                     end
        @root_has_thread = has_thread
        parent_idx = stats.parent_idx
        byl_role = root.css_impl(BYL_ROLE_SELECTOR).to_a
        br_pos = 0
        br_len = byl_role.size
        br_cur = br_len > 0 ? byl_role[0] : nil
        role_btn_idxs = nil

        sec_idx = nil
        byline_idx = nil
        footer_idx = nil
        aside_idx = nil
        share_idx = nil
        cta_idx = []
        cta_proved = nil
        cta_names = CTA_HASH
        # Cached class-list bits: 1=secondary, 2=byline, 4=share, 8=button,
        # 16=button checked, 32=link-styled button.
        cl_flags = (@furn_cl_flags ||= {}.compare_by_identity)

        i = root_idx + 1
        while i <= root_end
          if removed_arr && removed_arr[i]
            i = subtree_end[i] + 1
            next
          end

          name = names_arr[i] || (names_arr[i] = nodes[i].name)
          if name == "footer"
            (footer_idx ||= []) << i
          elsif name == "aside"
            (aside_idx ||= []) << i
          end

          is_byline_attr = false
          if br_cur && nodes[i] == br_cur
            node_i = nodes[i]
            if node_i["rel"] == "author" || ((ip = node_i["itemprop"]) && ip.include?("author"))
              is_byline_attr = true
              (byline_idx ||= []) << i
            end
            if cta_names[name] && node_i["role"] == "button"
              (role_btn_idxs ||= []) << i
            end
            br_pos += 1
            br_cur = br_pos < br_len ? byl_role[br_pos] : nil
          end

          cl = classes_arr[i]
          id = ids_arr[i]
          if id.nil?
            id = nodes[i]["id"]
            ids_arr[i] = id || false
          end

          class_fl = 0
          if cl
            class_fl = cl_flags[cl]
            if class_fl.nil?
              if !Patterns.might_be_pruner_furn_raw?(cl)
                class_fl = 16
              else
                csig = Dom.class_signature(cl)
                class_fl = 0
                unless csig.empty?
                  class_fl |= 1 if Dom.secondary_signature?(csig)
                  if csig.ascii_only? ? csig.match?(BYL_SHR_ASCII) : csig.match?(BYL_SHR_UTF8)
                    class_fl |= 2 if csig.match?(BYLINE)
                    class_fl |= 4 if csig.match?(SHARE)
                  end
                end
              end
              cl_flags[cl] = class_fl
            end
          end
          fl = class_fl

          id_may_match = false
          if id && !id.empty? && Patterns.might_be_pruner_furn_raw?(id)
            id_may_match = true
            isig = Dom.signature_of(id)
            unless isig.empty?
              id_fl = 0
              id_fl |= 1 if (fl & 1) == 0 && Dom.secondary_signature?(isig)
              if (fl & 6) != 6 && (isig.ascii_only? ? isig.match?(BYL_SHR_ASCII) : isig.match?(BYL_SHR_UTF8))
                id_fl |= 2 if (fl & 2) == 0 && isig.match?(BYLINE)
                id_fl |= 4 if (fl & 4) == 0 && isig.match?(SHARE)
              end
              fl |= id_fl if id_fl != 0 && (!has_anchors || !nodes[i].key?(Dom::ANCHOR))
            end
          end

          if (fl & 7) != 0
            (sec_idx ||= []) << i if (fl & 1) != 0 &&
                                     (!has_thread || (has_thread_known ? !thread_arr[i] : nodes[i][thread_attr].nil?))
            (byline_idx ||= []) << i if !is_byline_attr && (fl & 2) != 0
            (share_idx ||= []) << i if (fl & 4) != 0
          end

          if (cl || (id && !id.empty?)) && cta_names[name]
            has_id = id && !id.empty?
            if cl
              cfl = class_fl
              if (cfl & 16) == 0
                cfl |= classify_button_class_bits(cl)
                cl_flags[cl] = cfl
              end
              if !has_id
                if (cfl & 8) != 0
                  cta_idx << i
                  (cta_proved ||= {})[i] = true
                end
              elsif (cfl & 32) == 0 && ((cfl & 8) != 0 ||
                    (id_may_match && (id.ascii_only? ? id.match?(BUTTON_WORD_ASCII) : id.match?(BUTTON_WORD_UTF8))))
                cta_idx << i
              end
            elsif id_may_match && (id.ascii_only? ? id.match?(BUTTON_WORD_ASCII) : id.match?(BUTTON_WORD_UTF8))
              cta_idx << i
            end
          end

          i += 1
        end
        if br_pos < br_len
          byline_set = byline_idx ? byline_idx.each_with_object({}) { |k, h| h[k] = true } : nil
          node_map = @stats.node_index_map
          byl_role[br_pos..].each do |bn|
            j = node_map[bn]
            next unless j && j > root_idx && j <= root_end && live_at?(j, root_idx)

            if bn["rel"] == "author" || ((ip = bn["itemprop"]) && ip.include?("author"))
              unless byline_set && byline_set[j]
                (byline_idx ||= []) << j
                (byline_set ||= {})[j] = true
              end
            end
            if cta_names[names_arr[j] || bn.name] && bn["role"] == "button"
              (role_btn_idxs ||= []) << j
            end
          end
          byline_idx&.sort!
        end
        @role_btn_candidates = role_btn_idxs || []
        @cta_candidates = cta_idx
        @cta_btn_proved = cta_proved

        limit = content_length * 0.5
        if sec_idx
          sec_idx.each do |idx|
            next unless live_at?(idx, root_idx)

            node = nodes[idx]
            if has_thread
              if has_thread_known
                conn = true
                p = parent_idx[idx]
                while p > root_idx
                  if thread_arr[p]
                    conn = false
                    break
                  end
                  p = parent_idx[p]
                end
                next unless conn
              elsif !connected_to_root?(node, root, thread_attr)
                next
              end
            end

            remove_at(idx, node) if text_within_at?(idx, node, limit, true)
          end
        end

        if byline_idx
          bylines = []
          byline_idx.each do |idx|
            next unless live_at?(idx, root_idx)

            c = chars_arr[idx] || -1
            next if c == 0 || (strict_ws && c > 99)

            node = nodes[idx]
            if strict_ws && c >= 1 && (2 * c - 1) <= 99
              bylines << idx
            else
              content = node.content
              next if content.empty? || Dom.squishes_longer?(content, 99)

              len = Dom.squish!(content).length
              bylines << idx if len >= 1 && len <= 99
            end
          end
          bylines.each { |idx| remove_at(idx, nodes[idx]) } if bylines.size <= 2
        end

        remove_within(footer_idx, limit, true) if footer_idx

        if aside_idx
          aside_idx.each do |idx|
            next unless live_at?(idx, root_idx)

            node = nodes[idx]
            remove_at(idx, node) if text_within_at?(idx, node, 200, false) ||
                                      ContainerCheck.new(node, content_length, Set.new).remove?
          end
        end

        remove_within(share_idx, 500, false) if share_idx
      end

      def remove_within(idxs, max_len, inclusive)
        nodes = @stats.nodes
        root_idx = @root_idx
        idxs.each do |idx|
          next unless live_at?(idx, root_idx)

          node = nodes[idx]
          remove_at(idx, node) if text_within_at?(idx, node, max_len, inclusive)
        end
      end

      def remove_related_links_in_index(root)
        return remove_related_links_dom(root, selector_order: selector_order?) if root_streamed?(root) || selector_order?

        has_rel_words = has_related_words?(root_superset_bytes(root))
        if has_rel_words && unnumbered_detached? && unnumbered_related_hit?
          return remove_related_links_dom(root, selector_order: false)
        end
        stats = @stats
        nodes = stats.nodes
        names_arr = stats.names_arr
        chars_arr = stats.chars_arr
        lchars_arr = stats.lchars_arr
        frag_anc = stats.frag_anc
        subtree_end = stats.subtree_end
        removed_arr = stats.removed_arr
        rel_names = RELATED_LINK_HASH
        rel_first = RELATED_FIRST_BYTE
        root_end = @root_end
        strict_ws = @strict_ws
        skip_c = -1
        skip_end = -1

        i = @root_idx + 1
        while i <= root_end
          if removed_arr && removed_arr[i]
            i = subtree_end[i] + 1
            next
          end
          name = names_arr[i] || (names_arr[i] = nodes[i].name)
          if rel_names[name]
            c = chars_arr[i]
            lc = lchars_arr[i]
            se_i = subtree_end[i]
            skip_node = if c == 0
                          true
                        elsif !has_rel_words && (name != "p" || lc == 0)
                          true
                        elsif strict_ws
                          if i <= skip_end && c == skip_c && (name != "p" || lc == 0)
                            true
                          elsif se_i == i && (c < 4 || c > 30)
                            true
                          elsif lc == 0
                            c < 4 || c > 30
                          elsif lc == c
                            name != "p" && c < 4
                          elsif c < 4 && name != "p"
                            true
                          elsif c > 30 && !(frag_anc && frag_anc[i])
                            2.0 * lc < 0.5 * c
                          else
                            false
                          end
                        else
                          false
                        end
            unless skip_node
              is_p = name == "p"
              if strict_ws && !has_rel_words && is_p && se_i == i
                i += 1
                next
              end
              node = nodes[i]
              content = node.content
              unless content.empty?
                rel_match = if !has_rel_words
                              false
                            elsif content.ascii_only?
                              pos = leading_non_ws_offset(content)
                              pos < content.bytesize && rel_first[content.getbyte(pos)] && content.match?(RELATED_RAW_ASCII, pos)
                            else
                              content.match?(RELATED_RAW_UNICODE)
                            end
                if rel_match
                  text = Dom.squish!(content)
                  if related_label?(text)
                    removed_end = remove_with_link_box(node, i, text)
                    removed_arr = stats.removed_arr
                    if removed_end
                      i = removed_end + 1
                      next
                    end
                  elsif related_box?(node, i, se_i, text)
                    if remove_at(i, node)
                      removed_arr = stats.removed_arr
                      i = subtree_end[i] + 1
                      next
                    end
                  end
                elsif is_p && se_i > i && lc != 0 && p_link_box_p?(i, se_i, node, content)
                  if remove_at(i, node)
                    removed_arr = stats.removed_arr
                    i = subtree_end[i] + 1
                    next
                  end
                elsif strict_ws && c > 0
                  # Without rare whitespace, a descendant with the same char
                  # count has the same text and will not match either.
                  if se_i > i
                    skip_c = c
                    skip_end = se_i
                  end
                end
              end
            end
          end
          i += 1
        end
      end

      def related_box?(node, idx, se_i, text)
        if text.match?(Patterns::RELATED_LABEL)
          return false if se_i == idx || text.empty?

          return link_text_length(node).fdiv(text.length) >= 0.5
        end
        return false unless node.name == "p" && se_i > idx && !text.empty?

        links = node.css("a[href]")
        links.size >= 2 && links_text_length(links).fdiv(text.length) >= 0.8
      end

      def links_text_length(links)
        sum = 0
        links.to_a.each do |link|
          c = link.content
          sum += Dom.squish!(c).length unless c.empty?
        end
        sum
      end

      def p_link_box_p?(idx, se_i, node, content)
        return false if se_i == idx + 1

        links = node.css("a[href]")
        return false if links.size < 2

        text_len = Dom.squish!(content).length
        return false unless text_len.positive?

        links_text_length(links).fdiv(text_len) >= 0.8
      end

      def remove_with_link_box(label, label_idx, text)
        holder = label
        holder_idx = label_idx
        parent_idx = @stats.parent_idx
        nodes = @stats.nodes
        se = @stats.subtree_end
        rem = @stats.removed_arr
        while holder.next_element.nil? && holder.parent&.element? && Dom.text(holder.parent) == text
          holder = holder.parent
          if holder_idx > @root_idx
            pidx = parent_idx[holder_idx]
            holder_idx = pidx && pidx > @root_idx && nodes[pidx] == holder ? pidx : -1
          else
            holder_idx = -1
          end
        end
        following = holder.next_element
        if following && link_density(following) >= 0.6
          fidx = -1
          if holder_idx > @root_idx
            j = se[holder_idx] + 1
            j = se[j] + 1 while j <= @root_end && rem && rem[j]
            fidx = j if j <= @root_end && nodes[j] == following
          end
          if fidx > @root_idx && fidx <= @root_end && nodes[fidx] == following
            remove_at(fidx, following)
          else
            remove(following)
          end
        end
        if holder_idx > @root_idx && holder_idx <= @root_end && nodes[holder_idx] == holder
          return se[holder_idx] if remove_at(holder_idx, holder)
        else
          remove(holder)
        end
        nil
      end

      def remove_related_links_dom(root, selector_order: false)
        nodes = if selector_order
                  RELATED_LINK_TAGS.flat_map { |tag| root.css_impl(tag).to_a }
                else
                  root.css("p, li, h2, h3, h4, h5, h6, strong, b").to_a
                end
        nodes.each do |node|
          text = Dom.text(node)
          if related_label?(text)
            holder = node
            holder = holder.parent while holder.next_element.nil? && holder.parent&.element? && Dom.text(holder.parent) == text
            following = holder.next_element
            remove(following) if following && link_density(following) >= 0.6
            remove(holder)
          elsif related_box_dom?(node, text)
            remove(node)
          end
        end
      end

      def related_box_dom?(node, text)
        return link_density(node) >= 0.5 if text.match?(Patterns::RELATED_LABEL)

        node.name == "p" && !node.first_element_child.nil? && node.css("a[href]").size >= 2 && link_density(node) >= 0.8
      end

      def remove_stray_lines_in_index(root)
        stats = @stats
        names_arr = stats.names_arr
        ridx = @root_idx
        rname = names_arr[ridx] || (names_arr[ridx] = root.name)
        return if rname == "table"

        anc = root.parent
        while anc
          return if anc.element? && anc.name == "table"

          anc = anc.parent
        end

        root_bytes = root_superset_bytes(root)
        has_fold_chars = root_has_fold_chars?(root_bytes)
        has_pub = root_bytes.match?(ASCII_DIGIT_BYTES) && has_stray_pub?(root_bytes, has_fold_chars)
        has_follow = has_stray_follow?(root_bytes, has_fold_chars) && root_bytes.match?(STRAY_SOCIAL_BYTES)
        return unless has_pub || has_follow
        return remove_stray_lines_dom(root, selector_order: selector_order?) if root_streamed?(root) || selector_order?
        if unnumbered_detached? && unnumbered_stray_hit?(has_pub, has_follow)
          return remove_stray_lines_dom(root, selector_order: false)
        end

        nodes = stats.nodes
        chars_arr = stats.chars_arr
        subtree_end = stats.subtree_end
        removed_arr = stats.removed_arr
        stray_names = STRAY_LINE_HASH
        stray_first = STRAY_FIRST_BYTE
        root_end = @root_end
        strict_ws = @strict_ws
        min_c = has_pub ? 7 : 9
        skip_c = -1
        skip_end = -1

        i = @root_idx + 1
        while i <= root_end
          if removed_arr && removed_arr[i]
            i = subtree_end[i] + 1
            next
          end
          name = names_arr[i] || (names_arr[i] = nodes[i].name)
          if name == "table"
            i = subtree_end[i] + 1
            next
          end
          if stray_names[name]
            c = chars_arr[i] || -1
            if c != 0 && !(strict_ws && (c < min_c || c > 120 || (i <= skip_end && c == skip_c)))
              node = nodes[i]
              content = node.content
              unless content.empty?
                match_lead = if !has_pub
                               false
                             elsif content.ascii_only?
                               pos = leading_non_ws_offset(content)
                               pos < content.bytesize && stray_first[content.getbyte(pos)] && content.match?(STRAY_LEAD_ASCII, pos)
                             else
                               content.match?(STRAY_LEAD_UNICODE)
                             end
                if match_lead
                  if !Dom.squishes_longer?(content, 120)
                    text = Dom.squish!(content)
                    if text.length <= 120 && text.match?(Patterns::STRAY_LINE) && !spared_line?(node, text) && remove_at(i, node)
                      removed_arr = stats.removed_arr
                      i = subtree_end[i] + 1
                      next
                    end
                  end
                elsif has_follow && !Dom.squishes_longer?(content, 120) && content.match?(STRAY_FOLLOW)
                  text = Dom.squish!(content)
                  if text.length <= 120 && text.match?(Patterns::STRAY_LINE) && !spared_line?(node, text) && remove_at(i, node)
                    removed_arr = stats.removed_arr
                    i = subtree_end[i] + 1
                    next
                  end
                end
                if strict_ws && c > 0
                  se = subtree_end[i]
                  if se > i
                    skip_c = c
                    skip_end = se
                  end
                end
              end
            end
          end
          i += 1
        end
      end

      def remove_stray_lines_dom(root, selector_order: false)
        nodes = if selector_order
                  STRAY_LINE_TAGS.flat_map { |tag| root.css_impl(tag).to_a }
                else
                  root.css("p, div, span, li, small, time").to_a
                end
        return if root.name == "table" || Dom.ancestors_named(root, "table").any?

        @stats.ensure_all_keys! if @stats && @stats.lazy_keys
        tabled = root.xpath(OUTER_TABLES).to_a.flat_map { |table| Dom.elements(table).map { |node| Dom.key(node) } }.to_set
        nodes.each do |node|
          next if tabled.include?(Dom.key(node)) && Dom.ancestors_named(node, "table").any?

          content = node.content
          next if Dom.squishes_longer?(content, 120)

          text = Dom.squish(content)
          remove(node) if text.length <= 120 && text.match?(Patterns::STRAY_LINE) && !spared_line?(node, text)
        end
      end

      def spared_line?(node, text)
        return true if text == @spared_line
        return false unless sentence_in_a_block?(node)

        @spared_line = text
        true
      end

      def sentence_in_a_block?(node)
        node.css(STRAY_LINE_BLOCKS).any? do |block|
          inner = Dom.squish(block.content)
          inner.match?(SENTENCE_CLOSE) && inner.match?(WORD_PAIR) && !inner.match?(Patterns::STRAY_LINE)
        end
      end

      def remove_negative_headings(_root)
        stats = @stats
        nodes = stats.nodes
        classes_arr = stats.classes_arr
        ids_arr = (stats.ids_arr ||= Array.new(nodes.size))
        root_idx = @root_idx
        has_anchors = stats.has_anchors != false

        if @tree_headings
          return if @tree_headings.empty?

          @tree_headings.each do |i|
            next unless live_at?(i, root_idx)

            remove_at(i, nodes[i]) if node_cleaning_weight(i, nodes[i], classes_arr, ids_arr, has_anchors).negative?
          end
          return
        end

        each_live_index do |i|
          name = stats.names_arr[i] || (stats.names_arr[i] = nodes[i].name)
          next unless name == "h1" || name == "h2"
          next unless node_cleaning_weight(i, nodes[i], classes_arr, ids_arr, has_anchors).negative?

          remove_at(i, nodes[i])
        end
      end

      def remove_boilerplate_text_in_index(root)
        check_copyright = has_copyright_bytes?(root_superset_bytes(root))
        return remove_boilerplate_text(root, selector_order: selector_order?) if root_streamed?(root) || selector_order?
        if unnumbered_detached? && unnumbered_boilerplate_hit?(check_copyright)
          return remove_boilerplate_text(root, selector_order: false)
        end

        limit = check_copyright ? 200 : 80

        stats = @stats
        nodes = stats.nodes
        names_arr = (stats.names_arr ||= Array.new(nodes.size))
        chars_arr = stats.chars_arr
        subtree_end = stats.subtree_end
        removed_arr = stats.removed_arr
        tb_names = TEXT_BLOCK_HASH
        root_end = @root_end
        strict_ws = @strict_ws
        min_c = check_copyright ? 1 : 2
        skip_c = -1
        skip_end = -1
        bp_per_letter = BP_PER_LETTER

        i = @root_idx + 1
        while i <= root_end
          if removed_arr && removed_arr[i]
            i = subtree_end[i] + 1
            next
          end
          name = names_arr[i] || (names_arr[i] = nodes[i].name)
          if tb_names[name]
            c = chars_arr[i] || -1
            if c != 0 && !(strict_ws && (c < min_c || c > limit || (i <= skip_end && c == skip_c)))
              node = nodes[i]
              content = node.content
              unless content.empty?
                ascii = content.ascii_only?
                node_cr = check_copyright && (ascii ? content.match?(COPYRIGHT_ANY_ASCII) :
                  (content.valid_encoding? ? content.match?(COPYRIGHT_ANY_UTF8) : content.b.match?(COPYRIGHT_ANY_BYTES)))
                eff_limit = node_cr ? 200 : 80
                skip = !node_cr && !bp_ascii_prefix_ok?(content)
                text_matched = false
                if !skip && !Dom.squishes_longer?(content, eff_limit)
                  text = Dom.squish!(content)
                  if !text.empty? && text.length <= eff_limit
                    boilerplate = if text.length <= 80
                                    if ascii
                                      re = bp_per_letter[text.getbyte(0)]
                                      re ? text.match?(re) : false
                                    else
                                      text.match?(Patterns::BOILERPLATE_TEXT)
                                    end
                                  else
                                    false
                                  end
                    cr_text = !boilerplate && node_cr && Patterns.copyright?(text)
                    text_matched = boilerplate || cr_text
                    copyright = cr_text && node.at_css_impl("img").nil? && !named_in_sentence?(node, text)
                    if (boilerplate || copyright) && remove_at(i, node)
                      removed_arr = stats.removed_arr
                      i = subtree_end[i] + 1
                      next
                    end
                  end
                end
                if strict_ws && !text_matched && c > 0
                  se = subtree_end[i]
                  if se > i
                    skip_c = c
                    skip_end = se
                  end
                end
              end
            end
          end
          i += 1
        end
      end

      def each_unnumbered_line_candidate(with_strong)
        stats = @stats
        nodes = stats.nodes
        names = (stats.names_arr ||= Array.new(nodes.size))
        se = stats.subtree_end
        rem = stats.removed_arr
        classes = stats.classes_arr
        root_end = @root_end
        i = @root_idx + 1
        while i <= root_end
          if rem && rem[i]
            i = se[i] + 1
            next
          end
          name = names[i] || (names[i] = nodes[i].name)
          if name == "p" && (classes.nil? || classes[i].nil?)
            sei = se[i]
            if sei == i
              yield i, nodes[i]
            elsif sei == i + 1 && (classes.nil? || classes[i + 1].nil?) &&
                  (names[i + 1] || (names[i + 1] = nodes[i + 1].name)) == "strong"
              yield i, nodes[i]
              yield i + 1, nodes[i + 1] if with_strong && !(rem && rem[i + 1])
            end
          end
          i += 1
        end
      end

      def unnumbered_related_hit?
        chars_arr = @stats.chars_arr
        strict_ws = @strict_ws
        rel_first = RELATED_FIRST_BYTE
        each_unnumbered_line_candidate(true) do |idx, node|
          c = chars_arr[idx] || -1
          next if c == 0 || (strict_ws && (c < 4 || c > 30))

          content = node.content
          next if content.empty?

          matched = if content.ascii_only?
                      pos = leading_non_ws_offset(content)
                      pos < content.bytesize && rel_first[content.getbyte(pos)] && content.match?(RELATED_RAW_ASCII, pos)
                    else
                      content.match?(RELATED_RAW_UNICODE)
                    end
          return true if matched && related_label?(Dom.squish!(content))
        end
        false
      end

      def unnumbered_stray_hit?(has_pub, has_follow)
        chars_arr = @stats.chars_arr
        strict_ws = @strict_ws
        min_c = has_pub ? 7 : 9
        stray_first = STRAY_FIRST_BYTE
        each_unnumbered_line_candidate(false) do |idx, node|
          c = chars_arr[idx] || -1
          next if c == 0 || (strict_ws && (c < min_c || c > 120))

          content = node.content
          next if content.empty?

          matched = if !has_pub
                      false
                    elsif content.ascii_only?
                      pos = leading_non_ws_offset(content)
                      pos < content.bytesize && stray_first[content.getbyte(pos)] && content.match?(STRAY_LEAD_ASCII, pos)
                    else
                      content.match?(STRAY_LEAD_UNICODE)
                    end
          if matched || (has_follow && content.match?(STRAY_FOLLOW))
            next if Dom.squishes_longer?(content, 120)

            text = Dom.squish!(content)
            return true if text.length <= 120 && text.match?(Patterns::STRAY_LINE)
          end
        end
        false
      end

      def unnumbered_boilerplate_hit?(check_copyright)
        chars_arr = @stats.chars_arr
        strict_ws = @strict_ws
        limit = check_copyright ? 200 : 80
        min_c = check_copyright ? 1 : 2
        each_unnumbered_line_candidate(true) do |idx, node|
          c = chars_arr[idx] || -1
          next if c == 0 || (strict_ws && (c < min_c || c > limit))

          content = node.content
          next if content.empty?

          ascii = content.ascii_only?
          node_cr = check_copyright && (ascii ? content.match?(COPYRIGHT_ANY_ASCII) :
            (content.valid_encoding? ? content.match?(COPYRIGHT_ANY_UTF8) : content.b.match?(COPYRIGHT_ANY_BYTES)))
          eff_limit = node_cr ? 200 : 80
          next if (!node_cr && !bp_ascii_prefix_ok?(content)) || Dom.squishes_longer?(content, eff_limit)

          text = Dom.squish!(content)
          next if text.empty? || text.length > eff_limit
          return true if (text.length <= 80 && text.match?(Patterns::BOILERPLATE_TEXT)) ||
                         (node_cr && Patterns.copyright?(text))
        end
        false
      end

      def remove_related_links(root)
        with_indexed_root(root) { remove_related_links_in_index(root) }
      end

      def remove_stray_lines(root)
        with_indexed_root(root) { remove_stray_lines_in_index(root) }
      end

    end
    include ArticlePasses
  end
end
