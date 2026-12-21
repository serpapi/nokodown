# frozen_string_literal: true

module Nokodown
  class Stats
    module FusedWalk
      private

      # Runs Preprocessor's DOM cleaning alongside key assignment and counting in
      # one walk. Falls back to the standalone passes on pre-keyed documents or
      # nesting deeper than Preprocessor::MAX_DEPTH.
      def assign_and_measure_fused
        lazy_keys = @want_lazy_keys
        key_attr = lazy_keys ? Dom::FUSED_KEY : Dom::KEY
        @saw_existing_key = !lazy_keys && @root.key?(key_attr)
        ah_arr = @pre.prescan_hidden
        ah_tags = @pre.prescan_hidden_tags
        ah_codes = @pre.prescan_hidden_codes
        lm_arr = @pre.prescan_landmarks
        streamed_placed = @pre.streamed_placed
        streamed_parents = @pre.streamed_parents
        if @saw_existing_key || read_outer_ancestor_keys ||
           (streamed_placed && (@pre.noscript_mutated || streamed_needs_dom_fallback?(ah_tags, lm_arr)))
          @pre.finish_from_deep_abort
          has_anchors = HeadingAnchors.mark(@root)
          Dom.assign_keys(@root)
          pre_numbered = @pre.doc_numbered || @doc_numbered
          @pre = nil
          assign_and_measure(write_keys: false)
          @index.has_anchors = has_anchors if @index
          @doc_numbered = true if pre_numbered
          @streamed_placed = true if streamed_placed
          @streamed_parents = streamed_parents if streamed_parents
          @shared_keys = @index ? !@index.shared_groups.nil? : Dom.shared_keys?(@root)
          return self
        end
        marked_tags = nil
        if ah_arr && !ah_arr.empty?
          i = 0
          alen = ah_arr.size
          while i < alen
            tag = ah_tags[i]
            node = ah_arr[i]
            if !lazy_keys && node.key?(key_attr) && !PRESCAN_MARKS.key?(node[key_attr])
              @saw_existing_key = true
            else
              node[key_attr] = ah_codes[i]
              (marked_tags ||= {})[tag] = true
            end
            i += 1
          end
        end
        if lm_arr && !lm_arr.empty?
          tag_info = Preprocessor::FUSED_TAG_INFO
          lm_arr.each do |node|
            raw_nm = node.name
            nm = (ti = tag_info[raw_nm]) ? ti[0] : raw_nm
            if !lazy_keys && node.key?(key_attr) && !PRESCAN_MARKS.key?(node[key_attr])
              @saw_existing_key = true
            else
              node[key_attr] = LANDMARK_MARK[node[key_attr]] || "L"
              (marked_tags ||= {})[nm] = true
            end
          end
        end
        @marked_tags = marked_tags

        @has_keyless = false
        @c = 0
        @lc = 0.0
        @key_idx = 0
        @root[Dom::KEY] = "0"
        @counts = nil
        index = Index.new
        index.class_groups = {}
        index.chars_arr = [0]
        index.lchars_arr = [0]
        index.nodes = [@root]
        index.classes_arr = [@root["class"]&.freeze]
        rname = @root.name
        index.names_arr = [(ti = Preprocessor::FUSED_TAG_INFO[rname]) ? ti[0] : rname]
        index.subtree_end = [0]
        index.parent_idx = [-1]
        index.has_picture = false
        index.lazy_keys = lazy_keys
        attach_index(index)
        @has_template = false
        @removed_hidden = nil
        @removed_controls = nil
        @removed_control_parents = nil
        @removed_h1_a_controls = nil
        @removed_h1_a_control_parents = nil
        @removed_panel_hidden = nil
        @kept_hidden = nil
        @total_chars = nil
        @junk_stripped = false
        @panel_ids = nil
        @forms = nil
        @inputs = nil
        @buttons = nil
        @labels = nil
        @heading_indices = nil
        @main_indices = nil
        @article_indices = nil
        @landmark_indices = nil
        @role_main_indices = nil
        @img_indices = nil
        @frag_anc = nil
        @has_picture = false
        @deep_abort = false
        @resolved_sub = nil
        @doc_num = @pre.doc_numbered
        @streamed_walk = streamed_placed

        fec = @root.first_element_child
        if fec
          walk_fused_elements(@root, 0, fec, 0, 1, 0)
        else
          s = @root.content
          @chars_arr[0] = s.empty? ? 0 : Dom.char_count(s)
        end
        @doc_numbered = true if @doc_num
        index.heading_indices = @heading_indices
        index.main_indices = @main_indices
        index.article_indices = @article_indices
        index.landmark_indices = @landmark_indices
        index.role_main_indices = @role_main_indices
        index.img_indices = @img_indices
        index.frag_anc = @frag_anc
        index.has_picture = @has_picture

        if @deep_abort
          clear_fused_state(lazy_keys, key_attr, ah_arr, ah_tags, lm_arr, clear_non_lazy: true)
          @root.remove_attribute(Dom::KEY)
          @pre.finish_from_deep_abort(
            @removed_hidden, @removed_controls, @total_chars, @kept_hidden,
            removed_control_parents: @removed_control_parents,
            removed_h1_a_controls: @removed_h1_a_controls,
            removed_h1_a_control_parents: @removed_h1_a_control_parents,
            removed_panel_hidden: @removed_panel_hidden, pre_panel_ids: @panel_ids
          )
          has_anchors = HeadingAnchors.mark(@root)
          Dom.assign_keys(@root)
          pre_numbered = @pre.doc_numbered || @doc_numbered
          @pre = nil
          assign_and_measure(write_keys: false)
          @index.has_anchors = has_anchors if @index
          @doc_numbered = true if pre_numbered
          @streamed_placed = true if streamed_placed
          @streamed_parents = streamed_parents if streamed_parents
          @shared_keys = @index ? !@index.shared_groups.nil? : Dom.shared_keys?(@root)
        elsif @saw_existing_key
          fused_numbered = @doc_numbered
          clear_fused_state(lazy_keys, key_attr, ah_arr, ah_tags, lm_arr)
          Dom.assign_keys(@root) if lazy_keys
          @pre.remove_form_controls
          pre_numbered = @pre.doc_numbered || fused_numbered
          @pre = nil
          assign_and_measure(write_keys: false)
          if pre_numbered || !@root.at_css_impl("[style], pre [class], table[class] td[class]").nil?
            @doc_numbered = true
          end
          @streamed_placed = true if streamed_placed
          @streamed_parents = streamed_parents if streamed_parents
          @shared_keys = @index ? !@index.shared_groups.nil? : Dom.shared_keys?(@root)
        else
          resolve_direct_text(0, false) if fec
          @indexed = true
          if @pre.doc_numbered ||
             (!@doc_numbered && !@root.at_css_impl("[style], pre [class], table[class] td[class]").nil?)
            @doc_numbered = true
          end
          apply_form_controls
          recompute_shared_eff_idx! if index.shared_groups
          @doc_numbered = true if @pre.doc_numbered
          @streamed_placed = true if streamed_placed
          @streamed_parents = streamed_parents if streamed_parents
          @shared_keys = !index.shared_groups.nil?
        end
        self
      end

      def record_removed_control(child, parent_node, in_h1_or_a)
        if !@junk_stripped || @panel_ids.nil? || in_h1_or_a || !child.first_element_child.nil?
          (@removed_controls ||= []) << child
          (@removed_control_parents ||= []) << parent_node
        end
        return unless in_h1_or_a

        (@removed_h1_a_controls ||= []) << child
        (@removed_h1_a_control_parents ||= []) << parent_node
        @pre.invalidate_body_h1_logo!
      end

      def control_triggers_doc_num?(child)
        return true if child.key?("style")
        return false if child.first_element_child.nil?

        !child.at_css_impl(Preprocessor::CONTROL_DOC_NUM_CSS).nil?
      end

      def iframe_triggers_doc_num?(child)
        !child.first_element_child.nil? && control_triggers_doc_num?(child)
      end

      def streamed_needs_dom_fallback?(ah_tags, lm_arr)
        tag_info = Preprocessor::FUSED_TAG_INFO
        if ah_tags && !ah_tags.empty?
          i = 0
          len = ah_tags.size
          while i < len
            ti = tag_info[ah_tags[i]]
            tc = ti && ti[1]
            return true if tc == Preprocessor::TAG_FORMATTING || tc == Preprocessor::TAG_LINK

            i += 1
          end
        end
        if lm_arr && !lm_arr.empty?
          i = 0
          len = lm_arr.size
          while i < len
            ti = tag_info[lm_arr[i].name]
            tc = ti && ti[1]
            return true if tc == Preprocessor::TAG_FORMATTING || tc == Preprocessor::TAG_LINK

            i += 1
          end
        end
        return true unless @root.at_css_impl("video video, video audio, audio video, audio audio").nil?

        @root.css_impl("h1").each do |h1|
          return true unless h1.at_css_impl(Preprocessor::HIDDEN_CANDIDATES).nil?

          cur = h1
          steps = 0
          while cur && cur != @root
            return true if steps >= Preprocessor::MAX_DEPTH
            return true if node_could_be_hidden?(cur)
            return true if cur.name == "a" && !cur.at_css_impl(Preprocessor::HIDDEN_CANDIDATES).nil?

            cur = cur.parent
            steps += 1
          end
        end
        false
      end

      def node_could_be_hidden?(node)
        return true if node.key?("hidden") && node["hidden"] != "until-found"
        return true if node["aria-hidden"] == "true"

        style = node["style"]
        return true if style && style.match?(Preprocessor::HIDDEN_STYLE)

        cl = node["class"]
        !cl.nil? && classify_hidden_class(cl) != 0
      end

      def clear_fused_state(lazy_keys, key_attr, ah_arr, ah_tags, lm_arr, clear_non_lazy: false)
        saved_nodes = @index&.nodes
        release_index!
        return unless lazy_keys || (clear_non_lazy && !@saw_existing_key)

        ah_arr&.each { |n| n.remove_attribute(key_attr) }
        lm_arr&.each { |n| n.remove_attribute(key_attr) }
        saved_nodes&.each { |n| n.remove_attribute(key_attr) }
      end

      def count_text_siblings(node, reverse = false)
        aw = Dom::ASCII_WHITESPACE
        uw = Dom::WHITESPACE
        total = 0
        sib = node
        while sib
          t = sib.type
          if t == TEXT_NODE || t == CDATA_NODE
            s = sib.content
            total += s.empty? ? 0 : (s.ascii_only? ? (s.bytesize - s.count(aw)) : (s.length - s.count(uw)))
          end
          sib = reverse ? sib.previous_sibling : sib.next_sibling
        end
        total
      end

      # Walks element children during fused preprocessing and resolves any direct
      # text nodes afterwards. Fragment links (weight 0.3) walk all child nodes so
      # floating-point link sums add in document order.
      def walk_fused_elements(parent_node, link_mode, fec, node_idx, depth, scope_flags)
        if depth > Preprocessor::MAX_DEPTH
          @deep_abort = true
          return
        end
        if link_mode == 2
          walk_fused_fragment(parent_node, fec, node_idx, depth, scope_flags)
          return
        end

        chars = 0
        link_chars = 0
        has_frag = false
        in_form = (scope_flags & 1) != 0
        in_h1_or_a = (scope_flags & 2) != 0
        groups = @class_groups
        key_strings = Dom::KEY_STRINGS
        lazy_keys = @lazy_keys
        key_attr = lazy_keys ? Dom::FUSED_KEY : Dom::KEY
        nodes = @nodes
        classes_arr = @classes_arr
        names_arr = @names_arr
        subtree_end = @subtree_end
        chars_arr = @chars_arr
        lchars_arr = @lchars_arr
        parent_idx = @parent_idx
        ascii_ws = Dom::ASCII_WHITESPACE
        uni_ws = Dom::WHITESPACE
        tag_info = Preprocessor::FUSED_TAG_INFO
        marked_tags = @marked_tags

        prev_el = nil
        child = fec
        removed_prior_el = false
        after_button = nil
        while child
          raw_name = child.name
          if (ti = tag_info[raw_name])
            name = ti[0]
            tag_code = ti[1]
          else
            name = raw_name
            tag_code = nil
          end
          if tag_code && tag_code <= Preprocessor::TAG_PICTURE
            if tag_code == Preprocessor::TAG_JUNK
              @doc_num = true unless @doc_num
              next_el = child.next_element
              child.remove
              child = next_el
              removed_prior_el = true
              next
            elsif tag_code == Preprocessor::TAG_META
              @doc_num = true unless @doc_num
              @pre.mark_like_meta(child) unless removed_prior_el
              next_el = child.next_element
              child.remove
              child = next_el
              removed_prior_el = true
              next
            elsif tag_code == Preprocessor::TAG_IFRAME
              unless Preprocessor.video_embed?(child["src"])
                @doc_num = true if !@doc_num && iframe_triggers_doc_num?(child)
                next_el = child.next_element
                child.remove
                child = next_el
                removed_prior_el = true
                next
              end
            elsif tag_code == Preprocessor::TAG_MEDIA
              @doc_num = true unless @doc_num
              @pre.keep_playable(child)
              if child.parent != parent_node
                child = prev_el ? prev_el.next_element : parent_node.first_element_child
                removed_prior_el = true
                next
              end
            else
              @pre.clean_picture_images_and_source(child)
              @has_picture = true
            end
          end

          ah_code = nil
          is_lm = false
          shared_orig = nil
          if (!lazy_keys || tag_code == Preprocessor::TAG_LINK || tag_code == Preprocessor::TAG_FORMATTING ||
              (marked_tags && marked_tags[name])) &&
             child.key?(key_attr)
            kv = child[key_attr]
            if kv == "A"
              ah_code = 2
            elsif kv == "S"
              ah_code = 3
            elsif kv == "H"
              ah_code = 1
            elsif kv == "L"
              is_lm = true
            elsif kv == "MA"
              ah_code = 2
              is_lm = true
            elsif kv == "MS"
              ah_code = 3
              is_lm = true
            elsif kv == "MH"
              ah_code = 1
              is_lm = true
            elsif (tag_code == Preprocessor::TAG_LINK || tag_code == Preprocessor::TAG_FORMATTING) &&
                  (ki = kv.to_i) > 0 && ki <= @key_idx && names_arr[ki] == name &&
                  (orig = nodes[ki]) && kv == (key_strings[ki] || ki.to_s)
              # Verify the attribute list is shared with the earlier copy.
              child[key_attr] = "X"
              if orig[key_attr] == "X"
                child[key_attr] = kv
                shared_orig = ki
                ah_code = hidden_attr_code_for(child)
                is_lm = landmark_attr_for?(child)
              else
                child[key_attr] = kv
                @saw_existing_key = true
              end
            else
              @saw_existing_key = true
            end
          end
          classes = child["class"]
          if classes
            entry = groups[classes]
            if entry
              cls_kind = entry[2]
            else
              frozen_cl = classes.freeze
              cls_kind = classify_hidden_class(frozen_cl)
              entry = [0, frozen_cl, cls_kind]
              groups[frozen_cl] = entry
            end
          else
            entry = nil
            cls_kind = 0
          end

          if ah_code || cls_kind != 0
            @doc_num = true unless @doc_num
            if remove_hidden_candidate?(child, classes, ah_code, cls_kind, entry)
              @pre.invalidate_body_h1_logo! if in_h1_or_a
              next_el = child.next_element
              child.remove
              child = next_el
              removed_prior_el = true
              next
            end
            return if @deep_abort
          end

          # Drop or unwrap standalone form controls outside <form>.
          if !in_form && tag_code && tag_code >= Preprocessor::TAG_INPUT && tag_code <= Preprocessor::TAG_LABEL
            if tag_code == Preprocessor::TAG_INPUT
              tp = child["type"]
              unless tp && tp.casecmp?("checkbox") && names_arr[node_idx] == "li"
                @doc_num = true if !@doc_num && control_triggers_doc_num?(child)
                record_removed_control(child, parent_node, in_h1_or_a) if child.key?("aria-controls")
                next_el = child.next_element
                child.remove
                child = next_el
                removed_prior_el = true
                next
              end
            elsif tag_code == Preprocessor::TAG_BUTTON
              cand_disc = child.key?("aria-expanded") || child.key?("aria-controls") ||
                          (node_idx > 0 && Dom::HEADINGS.include?(names_arr[node_idx]))
              if !cand_disc
                if child != after_button && Preprocessor.sentence_button!(child)
                  @doc_num = true if !@doc_num && child.key?("style")
                  next_el = child.next_element
                  child.replace(child.children)
                  child = next_el
                  removed_prior_el = true
                  next
                end
                @doc_num = true if !@doc_num && control_triggers_doc_num?(child)
                record_removed_control(child, parent_node, in_h1_or_a)
                next_el = child.next_element
                after_button = Preprocessor.next_in_row(child)
                child.remove
                child = next_el
                removed_prior_el = true
                next
              elsif child.first_element_child.nil?
                if Dom.text(child).count(" ") >= 2 || (child != after_button && Preprocessor.sentence_button!(child))
                  @doc_num = true if !@doc_num && child.key?("style")
                  record_removed_control(child, parent_node, in_h1_or_a) if child.key?("aria-controls")
                  next_el = child.next_element
                  child.replace(child.children)
                  child = next_el
                  removed_prior_el = true
                  next
                else
                  @doc_num = true if !@doc_num && child.key?("style")
                  record_removed_control(child, parent_node, in_h1_or_a)
                  next_el = child.next_element
                  after_button = Preprocessor.next_in_row(child)
                  child.remove
                  child = next_el
                  removed_prior_el = true
                  next
                end
              end
            elsif child.key?("for")
              @doc_num = true if !@doc_num && control_triggers_doc_num?(child)
              record_removed_control(child, parent_node, in_h1_or_a)
              next_el = child.next_element
              child.remove
              child = next_el
              removed_prior_el = true
              next
            end
          end

          n = (@key_idx += 1)
          if shared_orig
            child[key_attr] = key_strings[n] || n.to_s.freeze
            record_shared_copy(@index, shared_orig, n)
          elsif !lazy_keys || tag_code == Preprocessor::TAG_LINK || tag_code == Preprocessor::TAG_FORMATTING
            child[key_attr] = key_strings[n] || n.to_s.freeze
          elsif ah_code || is_lm
            child.remove_attribute(key_attr)
          end
          nodes[n] = child
          parent_idx[n] = node_idx
          names_arr[n] = name
          classes_arr[n] = entry ? entry[1] : nil
          if is_lm
            (@landmark_indices ||= []) << n
            (@role_main_indices ||= []) << n if child["role"] == "main"
          end

          if tag_code == Preprocessor::TAG_IMG || tag_code == Preprocessor::TAG_VOID_BREAK
            (@img_indices ||= []) << n if tag_code == Preprocessor::TAG_IMG
            child_chars = 0
            chars_arr[n] = 0
            lchars_arr[n] = 0
            subtree_end[n] = n
          else
            child_mode = link_mode
            child_scope = scope_flags
            if tag_code && tag_code >= Preprocessor::TAG_LINK
              case tag_code
              when Preprocessor::TAG_LINK
                href = child["href"]
                if href.nil? || href.empty? || (href.getbyte(0) <= 32 && UrlResolver.normalize(href).empty?)
                  @pre.restore_link_target(child)
                  href = child["href"]
                end
                child_mode = href.getbyte(0) == 35 ? 2 : 1 if href
                child_scope |= 2
              when Preprocessor::TAG_PRE
                @doc_num = true if @pre.remove_line_numbers_in(child, "pre")
              when Preprocessor::TAG_TABLE
                @doc_num = true if classes && @pre.remove_line_numbers_in(child, "table")
              when Preprocessor::TAG_FORM
                (@forms ||= []) << n
                child_scope |= 1
              when Preprocessor::TAG_INPUT then (@inputs ||= []) << n
              when Preprocessor::TAG_BUTTON then (@buttons ||= []) << n
              when Preprocessor::TAG_LABEL then (@labels ||= []) << n
              when Preprocessor::TAG_HEADING
                (@heading_indices ||= []) << n
                child_scope |= 2 if name == "h1"
              when Preprocessor::TAG_MAIN then (@main_indices ||= []) << n
              when Preprocessor::TAG_ARTICLE then (@article_indices ||= []) << n
              end
            end

            gfec = child.first_element_child
            if gfec.nil?
              s = child.content
              if s.empty?
                child_chars = 0
                chars_arr[n] = 0
                lchars_arr[n] = 0
              else
                child_chars = s.ascii_only? ? (s.bytesize - s.count(ascii_ws)) : (s.length - s.count(uni_ws))
                if child_chars > 0
                  chars_arr[n] = child_chars
                  if child_mode == 0
                    lchars_arr[n] = 0
                  elsif child_mode == 1
                    lchars_arr[n] = child_chars
                    link_chars += child_chars
                  else
                    has_frag = true
                    (@frag_anc ||= {})[n] = true
                    child_lc = fragment_leaf_link_chars(child, child_chars, FRAGMENT_LINK_WEIGHT)
                    lchars_arr[n] = child_lc
                    link_chars = link_chars.to_f if link_chars.is_a?(Integer)
                    link_chars += child_lc
                  end
                  chars += child_chars
                else
                  chars_arr[n] = 0
                  lchars_arr[n] = 0
                end
              end
              subtree_end[n] = n
            else
              walk_fused_elements(child, child_mode, gfec, n, depth + 1, child_scope)
              return if @deep_abort

              if link_mode == 0 && child_mode == 1 && subtree_end[n] > n
                saved_c = @c
                saved_lc = @lc
                saved_hf = @hf
                added = resolve_link_sub(n)
                (@resolved_sub ||= {})[n] = true
                child_chars = saved_c + added
                chars += child_chars
                link_chars += saved_lc + added
                has_frag = true if saved_hf
                entry[0] += 0x1_0000_0000 + saved_c if entry
                prev_el = child
                child = child.next_element
                next
              else
                child_chars = @c
                chars += child_chars
                if @hf
                  link_chars = link_chars.to_f if link_chars.is_a?(Integer)
                  link_chars += @lc
                  has_frag = true
                else
                  link_chars += @lc
                end
              end
            end
          end
          entry[0] += 0x1_0000_0000 + child_chars if entry
          prev_el = child
          child = child.next_element
        end

        if @key_idx == node_idx
          s = parent_node.content
          unless s.empty?
            chars = s.ascii_only? ? (s.bytesize - s.count(ascii_ws)) : (s.length - s.count(uni_ws))
            link_chars = chars if link_mode == 1
          end
        end

        @c = chars
        @lc = link_chars
        @hf = has_frag
        (@frag_anc ||= {})[node_idx] = true if has_frag
        chars_arr[node_idx] = chars
        lchars_arr[node_idx] = link_chars
        subtree_end[node_idx] = @key_idx
        nil
      end

      def walk_fused_fragment(parent_node, fec, node_idx, depth, scope_flags)
        chars = 0
        link_chars = 0.0
        has_frag = false
        in_form = (scope_flags & 1) != 0
        in_h1_or_a = (scope_flags & 2) != 0
        groups = @class_groups
        key_strings = Dom::KEY_STRINGS
        lazy_keys = @lazy_keys
        key_attr = lazy_keys ? Dom::FUSED_KEY : Dom::KEY
        nodes = @nodes
        classes_arr = @classes_arr
        names_arr = @names_arr
        subtree_end = @subtree_end
        chars_arr = @chars_arr
        lchars_arr = @lchars_arr
        parent_idx = @parent_idx
        ascii_ws = Dom::ASCII_WHITESPACE
        uni_ws = Dom::WHITESPACE
        tag_info = Preprocessor::FUSED_TAG_INFO
        marked_tags = @marked_tags

        prev = fec.previous_sibling
        while prev
          t = prev.type
          if t == TEXT_NODE || t == CDATA_NODE
            s = prev.content
            count = s.ascii_only? ? (s.bytesize - s.count(ascii_ws)) : (s.length - s.count(uni_ws))
            if count > 0
              chars += count
              link_chars += count * FRAGMENT_LINK_WEIGHT
              has_frag = true
            end
            prev = prev.previous_sibling
          elsif t == COMMENT_NODE
            p2 = prev.previous_sibling
            prev.remove
            prev = p2
          else
            prev = prev.previous_sibling
          end
        end

        child = fec
        removed_prior_el = false
        after_button = nil
        while child
          type = child.type
          if type != ELEMENT_NODE
            if type == TEXT_NODE || type == CDATA_NODE
              s = child.content
              count = s.ascii_only? ? (s.bytesize - s.count(ascii_ws)) : (s.length - s.count(uni_ws))
              if count > 0
                chars += count
                link_chars += count * FRAGMENT_LINK_WEIGHT
                has_frag = true
              end
              child = child.next_sibling
            elsif type == COMMENT_NODE
              next_sib = child.next_sibling
              child.remove
              child = next_sib
            else
              child = child.next_sibling
            end
            next
          end

          raw_name = child.name
          if (ti = tag_info[raw_name])
            name = ti[0]
            tag_code = ti[1]
          else
            name = raw_name
            tag_code = nil
          end
          if tag_code && tag_code <= Preprocessor::TAG_PICTURE
            if tag_code == Preprocessor::TAG_JUNK
              @doc_num = true
              next_sib = child.next_sibling
              child.remove
              child = next_sib
              removed_prior_el = true
              next
            elsif tag_code == Preprocessor::TAG_META
              @doc_num = true
              @pre.mark_like_meta(child) unless removed_prior_el
              next_sib = child.next_sibling
              child.remove
              child = next_sib
              removed_prior_el = true
              next
            elsif tag_code == Preprocessor::TAG_IFRAME
              unless Preprocessor.video_embed?(child["src"])
                @doc_num = true if !@doc_num && iframe_triggers_doc_num?(child)
                next_sib = child.next_sibling
                child.remove
                child = next_sib
                removed_prior_el = true
                next
              end
            elsif tag_code == Preprocessor::TAG_MEDIA
              @doc_num = true
              prev_sib = child.previous_sibling
              @pre.keep_playable(child)
              if child.parent != parent_node
                child = prev_sib ? prev_sib.next_sibling : parent_node.child
                removed_prior_el = true
                next
              end
            else
              @pre.clean_picture_images_and_source(child)
              @has_picture = true
            end
          end

          ah_code = nil
          is_lm = false
          shared_orig = nil
          if (!lazy_keys || tag_code == Preprocessor::TAG_LINK || tag_code == Preprocessor::TAG_FORMATTING ||
              (marked_tags && marked_tags[name])) &&
             child.key?(key_attr)
            kv = child[key_attr]
            if kv == "A"
              ah_code = 2
            elsif kv == "S"
              ah_code = 3
            elsif kv == "H"
              ah_code = 1
            elsif kv == "L"
              is_lm = true
            elsif kv == "MA"
              ah_code = 2
              is_lm = true
            elsif kv == "MS"
              ah_code = 3
              is_lm = true
            elsif kv == "MH"
              ah_code = 1
              is_lm = true
            elsif (tag_code == Preprocessor::TAG_LINK || tag_code == Preprocessor::TAG_FORMATTING) &&
                  (ki = kv.to_i) > 0 && ki <= @key_idx && names_arr[ki] == name &&
                  (orig = nodes[ki]) && kv == (key_strings[ki] || ki.to_s)
              child[key_attr] = "X"
              if orig[key_attr] == "X"
                child[key_attr] = kv
                shared_orig = ki
                ah_code = hidden_attr_code_for(child)
                is_lm = landmark_attr_for?(child)
              else
                child[key_attr] = kv
                @saw_existing_key = true
              end
            else
              @saw_existing_key = true
            end
          end
          classes = child["class"]
          if classes
            entry = groups[classes]
            if entry
              cls_kind = entry[2]
            else
              frozen_cl = classes.freeze
              cls_kind = classify_hidden_class(frozen_cl)
              entry = [0, frozen_cl, cls_kind]
              groups[frozen_cl] = entry
            end
          else
            entry = nil
            cls_kind = 0
          end

          if ah_code || cls_kind != 0
            @doc_num = true
            if remove_hidden_candidate?(child, classes, ah_code, cls_kind, entry)
              @pre.invalidate_body_h1_logo! if in_h1_or_a
              next_sib = child.next_sibling
              child.remove
              child = next_sib
              removed_prior_el = true
              next
            end
            return if @deep_abort
          end

          if !in_form && tag_code && tag_code >= Preprocessor::TAG_INPUT && tag_code <= Preprocessor::TAG_LABEL
            if tag_code == Preprocessor::TAG_INPUT
              tp = child["type"]
              unless tp && tp.casecmp?("checkbox") && names_arr[node_idx] == "li"
                @doc_num = true if !@doc_num && control_triggers_doc_num?(child)
                record_removed_control(child, parent_node, in_h1_or_a) if child.key?("aria-controls")
                next_sib = child.next_sibling
                child.remove
                child = next_sib
                removed_prior_el = true
                next
              end
            elsif tag_code == Preprocessor::TAG_BUTTON
              cand_disc = child.key?("aria-expanded") || child.key?("aria-controls") ||
                          (node_idx > 0 && Dom::HEADINGS.include?(names_arr[node_idx]))
              if !cand_disc
                if child != after_button && Preprocessor.sentence_button!(child)
                  @doc_num = true if !@doc_num && child.key?("style")
                  prev_sib = child.previous_sibling
                  child.replace(child.children)
                  child = prev_sib ? prev_sib.next_sibling : parent_node.child
                  removed_prior_el = true
                  next
                end
                @doc_num = true if !@doc_num && control_triggers_doc_num?(child)
                record_removed_control(child, parent_node, in_h1_or_a)
                next_sib = child.next_sibling
                after_button = Preprocessor.next_in_row(child)
                child.remove
                child = next_sib
                removed_prior_el = true
                next
              elsif child.first_element_child.nil?
                if Dom.text(child).count(" ") >= 2 || (child != after_button && Preprocessor.sentence_button!(child))
                  @doc_num = true if !@doc_num && child.key?("style")
                  record_removed_control(child, parent_node, in_h1_or_a) if child.key?("aria-controls")
                  prev_sib = child.previous_sibling
                  child.replace(child.children)
                  child = prev_sib ? prev_sib.next_sibling : parent_node.child
                  removed_prior_el = true
                  next
                else
                  @doc_num = true if !@doc_num && child.key?("style")
                  record_removed_control(child, parent_node, in_h1_or_a)
                  next_sib = child.next_sibling
                  after_button = Preprocessor.next_in_row(child)
                  child.remove
                  child = next_sib
                  removed_prior_el = true
                  next
                end
              end
            elsif child.key?("for")
              @doc_num = true if !@doc_num && control_triggers_doc_num?(child)
              record_removed_control(child, parent_node, in_h1_or_a)
              next_sib = child.next_sibling
              child.remove
              child = next_sib
              removed_prior_el = true
              next
            end
          end

          n = (@key_idx += 1)
          if shared_orig
            child[key_attr] = key_strings[n] || n.to_s.freeze
            record_shared_copy(@index, shared_orig, n)
          elsif !lazy_keys || tag_code == Preprocessor::TAG_LINK || tag_code == Preprocessor::TAG_FORMATTING
            child[key_attr] = key_strings[n] || n.to_s.freeze
          elsif ah_code || is_lm
            child.remove_attribute(key_attr)
          end
          nodes[n] = child
          parent_idx[n] = node_idx
          names_arr[n] = name
          classes_arr[n] = entry ? entry[1] : nil
          if is_lm
            (@landmark_indices ||= []) << n
            (@role_main_indices ||= []) << n if child["role"] == "main"
          end

          if tag_code == Preprocessor::TAG_IMG || tag_code == Preprocessor::TAG_VOID_BREAK
            (@img_indices ||= []) << n if tag_code == Preprocessor::TAG_IMG
            child_chars = 0
            chars_arr[n] = 0
            lchars_arr[n] = 0
            subtree_end[n] = n
          else
            child_mode = 2
            child_scope = scope_flags
            if tag_code && tag_code >= Preprocessor::TAG_LINK
              case tag_code
              when Preprocessor::TAG_LINK
                href = child["href"]
                if href.nil? || href.empty? || (href.getbyte(0) <= 32 && UrlResolver.normalize(href).empty?)
                  @pre.restore_link_target(child)
                  href = child["href"]
                end
                child_mode = href.getbyte(0) == 35 ? 2 : 1 if href
                child_scope |= 2
              when Preprocessor::TAG_PRE
                @doc_num = true if @pre.remove_line_numbers_in(child, "pre")
              when Preprocessor::TAG_TABLE
                @doc_num = true if classes && @pre.remove_line_numbers_in(child, "table")
              when Preprocessor::TAG_FORM
                (@forms ||= []) << n
                child_scope |= 1
              when Preprocessor::TAG_INPUT then (@inputs ||= []) << n
              when Preprocessor::TAG_BUTTON then (@buttons ||= []) << n
              when Preprocessor::TAG_LABEL then (@labels ||= []) << n
              when Preprocessor::TAG_HEADING
                (@heading_indices ||= []) << n
                child_scope |= 2 if name == "h1"
              when Preprocessor::TAG_MAIN then (@main_indices ||= []) << n
              when Preprocessor::TAG_ARTICLE then (@article_indices ||= []) << n
              end
            end

            gfec = child.first_element_child
            if gfec.nil?
              s = child.content
              if s.empty?
                child_chars = 0
                chars_arr[n] = 0
                lchars_arr[n] = 0
              else
                child_chars = s.ascii_only? ? (s.bytesize - s.count(ascii_ws)) : (s.length - s.count(uni_ws))
                if child_chars > 0
                  chars_arr[n] = child_chars
                  if child_mode == 1
                    lchars_arr[n] = child_chars
                    link_chars += child_chars
                  else
                    has_frag = true
                    (@frag_anc ||= {})[n] = true
                    child_lc = fragment_leaf_link_chars(child, child_chars, FRAGMENT_LINK_WEIGHT)
                    lchars_arr[n] = child_lc
                    link_chars += child_lc
                  end
                  chars += child_chars
                else
                  chars_arr[n] = 0
                  lchars_arr[n] = 0
                end
              end
              subtree_end[n] = n
            else
              walk_fused_elements(child, child_mode, gfec, n, depth + 1, child_scope)
              return if @deep_abort

              if child_mode == 1 && subtree_end[n] > n
                saved_c = @c
                saved_lc = @lc
                saved_hf = @hf
                added = resolve_link_sub(n)
                (@resolved_sub ||= {})[n] = true
                child_chars = saved_c + added
                chars += child_chars
                link_chars += saved_lc + added
                has_frag = true if saved_hf
                entry[0] += 0x1_0000_0000 + saved_c if entry
                child = child.next_sibling
                next
              else
                child_chars = @c
                chars += child_chars
                link_chars += @lc
                has_frag = true if @hf
              end
            end
          end
          entry[0] += 0x1_0000_0000 + child_chars if entry
          child = child.next_sibling
        end

        (@resolved_sub ||= {})[node_idx] = true
        @c = chars
        @lc = link_chars
        @hf = has_frag
        (@frag_anc ||= {})[node_idx] = true if has_frag
        chars_arr[node_idx] = chars
        lchars_arr[node_idx] = has_frag ? link_chars : link_chars.to_i
        subtree_end[node_idx] = @key_idx
        nil
      end

      def add_resolved_chars(ni, added, in_link)
        return if added == 0

        @chars_arr[ni] += added
        @lchars_arr[ni] += added if in_link
        if ni > 0 && (cl = @classes_arr[ni]) && (entry = @class_groups[cl])
          entry[0] += added
        end
      end

      def resolve_link_sub(ni)
        cur_c = @chars_arr[ni]
        if cur_c <= DISC_LIMIT
          aw = Dom::ASCII_WHITESPACE
          uw = Dom::WHITESPACE
          s = @nodes[ni].content
          ctot = s.empty? ? 0 : (s.ascii_only? ? (s.bytesize - s.count(aw)) : (s.length - s.count(uw)))
          diff = ctot - cur_c
          resolve_known_total(ni, ctot, true) if diff > 0
          return diff
        end
        resolve_direct_text(ni, true)
      end

      def resolve_known_total(ni, known_total, in_link)
        chars_arr = @chars_arr
        cur_c = chars_arr[ni]
        diff = known_total - cur_c
        return 0 if diff == 0

        se_arr = @subtree_end
        se = se_arr[ni]
        if se > ni
          nodes = @nodes
          resolved_sub = @resolved_sub
          if se_arr[ni + 1] == se && (only = nodes[ni + 1]) &&
             se > ni + 1 && only.previous_sibling.nil? && only.next_sibling.nil?
            resolve_known_total(ni + 1, known_total, in_link) unless resolved_sub && resolved_sub[ni + 1]
            add_resolved_chars(ni, diff, in_link)
            return diff
          end
          rem = diff
          aw = Dom::ASCII_WHITESPACE
          uw = Dom::WHITESPACE
          ci = ni + 1
          while ci <= se
            cse = se_arr[ci]
            if cse > ci && !(resolved_sub && resolved_sub[ci])
              s = nodes[ci].content
              ctot = s.empty? ? 0 : (s.ascii_only? ? (s.bytesize - s.count(aw)) : (s.length - s.count(uw)))
              cd = ctot - chars_arr[ci]
              if cd > 0
                resolve_known_total(ci, ctot, in_link)
                rem -= cd
                break if rem == 0
              end
            end
            ci = cse + 1
          end
        end
        add_resolved_chars(ni, diff, in_link)
        diff
      end

      def resolve_direct_text(ni, in_link = false)
        se_arr = @subtree_end
        se = se_arr[ni]
        return 0 if se == ni

        resolved_sub = @resolved_sub
        return 0 if !in_link && resolved_sub && resolved_sub[ni]

        cur_c = @chars_arr[ni]
        nodes = @nodes
        aw = Dom::ASCII_WHITESPACE
        uw = Dom::WHITESPACE
        if cur_c <= DISC_LIMIT
          s = nodes[ni].content
          ctot = s.empty? ? 0 : (s.ascii_only? ? (s.bytesize - s.count(aw)) : (s.length - s.count(uw)))
          cd = ctot - cur_c
          resolve_known_total(ni, ctot, in_link) if cd > 0
          return cd
        end

        added = 0
        if se_arr[ni + 1] == se
          only = nodes[ni + 1]
          added += count_text_siblings(only.previous_sibling, true)
          added += count_text_siblings(only.next_sibling)
          added += resolve_direct_text(ni + 1, in_link) if se > ni + 1
        else
          added += count_text_siblings(nodes[ni].child)
          ci = ni + 1
          while ci <= se
            cse = se_arr[ci]
            added += resolve_direct_text(ci, in_link) if cse > ci
            ci = cse + 1
          end
        end
        add_resolved_chars(ni, added, in_link)
        added
      end
    end
    include FusedWalk
  end
end
