# frozen_string_literal: true

module Nokodown
  class Stats
    module FusedCleanup
      private

      def classify_hidden_class(cl)
        len = cl.bytesize
        return 0 if len < 4
        return cl == "hide" ? 1 : 0 if len == 4

        tbl = HIDDEN_PAIR_TBL
        ws = HIDDEN_WS_LUT
        i = 1
        while i < len
          if (sub = tbl[cl.getbyte(i)]) && (chk = sub[cl.getbyte(i - 1)])
            pos = i + chk[0]
            matched = pos >= 0 && pos < len && cl.getbyte(pos) == chk[1]
            if !matched && chk.size > 2
              k = 2
              while k < chk.size
                pos = i + chk[k]
                if pos >= 0 && pos < len && cl.getbyte(pos) == chk[k + 1]
                  matched = true
                  break
                end
                k += 2
              end
            end
            if matched
              ts = ws[cl.getbyte(i - 1)] ? i : i - 1
              ts -= 1 while ts > 0 && !ws[cl.getbyte(ts - 1)]
              te = i + 1
              te += 1 while te < len && !ws[cl.getbyte(te)]
              tok_len = te - ts
              if tok_len >= 4 && tok_len <= 21
                tok = ts == 0 && te == len ? cl : cl.byteslice(ts, tok_len)
                if (kind = Preprocessor::HIDDEN_CLASS_MAP[tok])
                  return kind if ts == 0 && te == len
                  return kind unless kind == 2 || cl.include?(":") || cl.include?("d-")

                  tokens = cl.split
                  return 0 if tokens.any? { |t| t.match?(Preprocessor::RESPONSIVE_SHOW) }
                  return 1 if tokens.any? { |t| Preprocessor::HIDDEN_CLASSES.include?(t) }
                  return 2 if tokens.any? { |t| Preprocessor::FORM_MESSAGES.include?(t) }

                  return 0
                end
              end
              i = te + 1
              next
            end
          end
          i += 4
        end
        0
      end

      def fused_panel_ids
        if @panel_ids.nil?
          ids = Set.new
          @root.css_impl("[aria-controls]").to_a.each do |control|
            next unless @pre.alive_before_hidden?(control, @root)

            control["aria-controls"].split.each { |id| ids << id }
          end
          @pre.collect_detached_panel_ids(@removed_controls, ids) if @removed_controls
          @pre.collect_detached_panel_ids(@removed_panel_hidden, ids) if @removed_panel_hidden
          @removed_panel_hidden = nil
          @panel_ids = ids
        end
        @panel_ids
      end

      def class_disclosure?(entry, cl)
        cached = entry[3]
        return cached unless cached.nil?

        entry[3] = Dom.signature_of(cl).match?(Patterns::DISCLOSURE)
      end

      def disclosure_signature?(cl, id, entry)
        return false unless cl || id

        if id.nil?
          entry ? class_disclosure?(entry, cl) : Dom.signature_of(cl).match?(Patterns::DISCLOSURE)
        elsif cl.nil?
          Dom.signature_of(id).match?(Patterns::DISCLOSURE)
        elsif !cl.include?("[")
          (entry ? class_disclosure?(entry, cl) : Dom.signature_of(cl).match?(Patterns::DISCLOSURE)) ||
            Dom.signature_of(id).match?(Patterns::DISCLOSURE)
        else
          Dom.signature_of("#{cl} #{id}").match?(Patterns::DISCLOSURE)
        end
      end

      def fused_disclosure?(node, cl, entry = nil)
        role = node["role"]
        return true if role == "tabpanel"

        id = node["id"]
        return true if disclosure_signature?(cl, id, entry)

        id && (node.key?("aria-labelledby") || role == "region") && fused_panel_ids.include?(id)
      end

      def aria_hidden_removed?(node, cl, entry)
        return false if cl && cl.include?("fallback-image")

        lb = node.key?("aria-labelledby")
        id = node["id"]
        return true if !lb && id.nil?

        aria_hidden_removed_with_id?(node, cl, entry, lb, id)
      end

      def aria_hidden_removed_with_id?(node, cl, entry, lb, id)
        role = node["role"]
        if role == "tabpanel" || disclosure_signature?(cl, id, entry)
          !(lb || (id && fused_panel_ids.include?(id)))
        elsif id && (lb || role == "region")
          !fused_panel_ids.include?(id)
        else
          true
        end
      end

      def style_or_class_hidden?(node, cl, cls_kind, entry)
        style = node["style"]
        if (style && style.match?(Preprocessor::HIDDEN_STYLE)) ||
           cls_kind == 1 ||
           (cls_kind == 2 && !(style && style.match?(Preprocessor::SHOWN_STYLE)))
          !fused_disclosure?(node, cl, entry)
        else
          false
        end
      end

      def removed_char_count(nodes)
        total = 0
        nodes.each do |rn|
          @pre.strip_junk_for_char_count(rn) if rn.first_element_child
          s = rn.content
          total += Dom.char_count(s) unless s.empty?
        end
        total
      end

      def remove_hidden_candidate?(node, cl, ah_code, cls_kind, entry = nil)
        is_hidden = if ah_code
          if ah_code == 2
            if cl && cl.include?("fallback-image")
              false
            else
              lb = node.key?("aria-labelledby")
              id = node["id"]
              !lb && id.nil? ? true : aria_hidden_removed_with_id?(node, cl, entry, lb, id)
            end
          elsif ah_code == 3
            style_or_class_hidden?(node, cl, cls_kind, entry)
          else
            if node["hidden"] != "until-found"
              !fused_disclosure?(node, cl, entry)
            elsif node["aria-hidden"] == "true"
              aria_hidden_removed?(node, cl, entry)
            else
              style_or_class_hidden?(node, cl, cls_kind, entry)
            end
          end
        elsif cls_kind == 1
          !fused_disclosure?(node, cl, entry)
        elsif cls_kind == 2
          style = node["style"]
          !(style && style.match?(Preprocessor::SHOWN_STYLE)) && !fused_disclosure?(node, cl, entry)
        end
        return false unless is_hidden

        nc = node.content
        if @streamed_walk
          if nc.bytesize > 150 && Dom.char_count(nc) > 150
            unless @junk_stripped
              @pre.strip_junk_for_char_count(@root)
              @junk_stripped = true
              rem = 0
              if @removed_hidden
                rem += removed_char_count(@removed_hidden)
                @removed_hidden = nil
              end
              rem += removed_char_count(@removed_controls) if @removed_controls
              @total_chars = Dom.char_count(@root.content) + rem
              nc = node.content
            end
            if @total_chars > 500 && nc.bytesize > 150 && Dom.char_count(nc) > @total_chars * 0.3
              @deep_abort = true
              return false
            end
          end
        elsif nc.bytesize > 150 && Dom.char_count(nc) > 150 &&
              @pre.page_like_in_body?(node, @removed_controls, @removed_control_parents,
                                      removed_h1_a_controls: @removed_h1_a_controls,
                                      removed_h1_a_control_parents: @removed_h1_a_control_parents)
          unless @junk_stripped
            @pre.strip_junk_for_char_count(@root)
            @junk_stripped = true
            rem = 0
            if @removed_hidden
              rem += removed_char_count(@removed_hidden)
              @removed_hidden = nil
            end
            rem += removed_char_count(@removed_controls) if @removed_controls
            @total_chars = Dom.char_count(@root.content) + rem
            nc = node.content
          end
          if @total_chars > 500 && nc.bytesize > 150 && Dom.char_count(nc) > @total_chars * 0.3
            (@kept_hidden ||= []) << node
            return false
          end
        end
        (@removed_hidden ||= []) << node if !@junk_stripped && !nc.empty?
        if @panel_ids.nil? && (!node.first_element_child.nil? || node.key?("aria-controls"))
          (@removed_panel_hidden ||= []) << node
        end
        true
      end

      def remove_subtree!(idx, removed_arr, groups)
        index = @index
        se = index.subtree_end[idx]
        nodes = index.nodes
        classes_arr = index.classes_arr
        chars_arr = index.chars_arr
        lchars_arr = index.lchars_arr
        j = idx
        removed_els = 0
        while j <= se
          if removed_arr[j]
            j = index.subtree_end[j] + 1
            next
          end
          removed_els += 1
          cl = classes_arr[j]
          if cl && (entry = groups[cl])
            entry[0] -= (0x1_0000_0000 + chars_arr[j])
          end
          j += 1
        end
        removed_arr[idx] = true
        dc = chars_arr[idx]
        dlc = lchars_arr[idx]
        nodes[idx].remove
        if dc != 0 || dlc != 0
          parent_idx = index.parent_idx
          p = parent_idx[idx]
          while p > 0
            pcl = classes_arr[p]
            if pcl && (pentry = groups[pcl])
              pentry[0] -= dc
            end
            p = parent_idx[p]
          end
          subtract_ancestors(parent_idx[idx], dc, dlc, chars_arr, lchars_arr, parent_idx, index.frag_anc)
        end
        removed_els
      end

      def ancestor_removed?(idx, removed_arr)
        p = idx
        parent_idx = @index.parent_idx
        while p > 0
          return true if removed_arr[p]

          p = parent_idx[p]
        end
        false
      end

      def utility_form?(fidx, form, removed_arr)
        index = @index
        return false unless index.chars_arr[fidx] < 300
        return true if form["role"] == "search"

        if @inputs
          fend = index.subtree_end[fidx]
          ipos = @inputs.bsearch_index { |ii| ii > fidx }
          while ipos && (iidx = @inputs[ipos]) && iidx <= fend
            ipos += 1
            next if ancestor_removed?(iidx, removed_arr)

            t = index.nodes[iidx]["type"]
            return true if t && Preprocessor::UTILITY_INPUT_TYPES.include?(t.downcase)
          end
        end
        action = form["action"]
        return true if action && action.match?(Preprocessor::UTILITY_ACTION)

        fcl = index.classes_arr[fidx]
        fid = form["id"]
        fsig = fid.nil? ? (fcl.nil? ? "" : Dom.class_signature(fcl)) : Dom.signature_for(fcl, fid)
        !fsig.empty? && fsig.match?(Patterns::NOISE)
      end

      def apply_form_controls
        index = @index
        nodes = index.nodes
        total_els = nodes.size - 1
        if @forms.nil? && @inputs.nil? && @buttons.nil? && @labels.nil?
          index.surviving_el_count = total_els
          return
        end

        removed_arr = (index.removed_arr ||= Array.new(nodes.size))
        groups = index.class_groups
        parent_idx = index.parent_idx
        names_arr = index.names_arr
        classes_arr = index.classes_arr
        chars_arr = index.chars_arr
        subtree_end = index.subtree_end
        removed_count = 0
        surviving_forms = nil

        @forms&.each do |fidx|
          next if ancestor_removed?(fidx, removed_arr)

          if utility_form?(fidx, nodes[fidx], removed_arr)
            removed_count += remove_subtree!(fidx, removed_arr, groups)
          else
            (surviving_forms ||= []) << fidx
          end
        end

        @inputs&.each do |iidx|
          next if ancestor_removed?(iidx, removed_arr)

          type = nodes[iidx]["type"]
          next if type && type.casecmp?("checkbox") && names_arr[parent_idx[iidx]] == "li"

          removed_count += remove_subtree!(iidx, removed_arr, groups)
        end

        after_button = nil
        @buttons&.each do |bidx|
          next if ancestor_removed?(bidx, removed_arr)

          button = nodes[bidx]
          pidx = parent_idx[bidx]
          disclosure = (button.key?("aria-expanded") || button.key?("aria-controls") ||
                        (pidx > 0 && Dom::HEADINGS.include?(names_arr[pidx]))) && Dom.text(button).count(" ") >= 2
          if disclosure || (button != after_button && Preprocessor.sentence_button!(button))
            button.replace(button.children)
            removed_arr[bidx] = true
            removed_count += 1
            if (cl = classes_arr[bidx]) && (entry = groups[cl])
              entry[0] -= (0x1_0000_0000 + chars_arr[bidx])
            end
            ((bidx + 1)..subtree_end[bidx]).each { |j| parent_idx[j] = pidx if parent_idx[j] == bidx }
            subtree_end[bidx] = bidx
          else
            after_button = Preprocessor.next_in_row(button)
            removed_count += remove_subtree!(bidx, removed_arr, groups)
          end
        end

        @labels&.each do |lidx|
          next if ancestor_removed?(lidx, removed_arr)

          label = nodes[lidx]
          in_f = false
          if !label.key?("for") && surviving_forms
            p = parent_idx[lidx]
            while p > 0
              break in_f = true if names_arr[p] == "form"

              p = parent_idx[p]
            end
          end
          removed_count += remove_subtree!(lidx, removed_arr, groups) if label.key?("for") || in_f
        end

        surviving_forms&.each do |fidx|
          next if ancestor_removed?(fidx, removed_arr) || (chars_arr[fidx] && chars_arr[fidx] >= 30)

          form = nodes[fidx]
          text = Dom.text(form)
          next unless text.length < 30 && !text.match?(Preprocessor::DIGIT)
          next if form.at_css_impl("img")

          removed_count += remove_subtree!(fidx, removed_arr, groups)
        end

        recompute_shared_eff_idx! if index.shared_groups && removed_count > 0
        index.surviving_el_count = total_els - removed_count
        index.heading_indices.reject! { |hidx| ancestor_removed?(hidx, removed_arr) } if index.heading_indices && removed_count > 0
      end
    end
    include FusedCleanup
  end
end
