# frozen_string_literal: true

module Nokodown
  # Removes site furniture (navigation, headers, footers, sidebars) and noise
  # widgets (ads, cookie banners, share bars) from the whole page.
  #
  # No rule may remove a content landmark, an ancestor of one, or an element
  # holding most of the page's prose: class names such as "has-sidebar" and
  # ad-targeting attributes routinely sit on the wrappers around the content.
  class Boilerplate
    LANDMARKS = "main, [role=main], [itemprop~=articleBody]"
    CONTENT_ANCESTORS = Set.new(%w[article main]).freeze
    SECTIONING = Set.new(%w[article aside main nav section]).freeze
    PHRASING = Set.new(%w[a abbr b bdi bdo cite code data dfn em i kbd mark q s samp small span strong sub sup time u var]).freeze
    AD_ATTRIBUTES = %w[data-ad-slot data-ad-unit data-adunit data-ad-client data-google-query-id data-ad-format].freeze
    AD_ATTRIBUTE_SELECTORS = AD_ATTRIBUTES.map { |name| "[#{name}]" }.freeze
    AD_ATTRIBUTES_IS = ":is(#{AD_ATTRIBUTE_SELECTORS.join(", ")})".freeze
    DRAWER = /(?<![a-z])drawer(?![a-z])/.freeze
    # Terms WordPress (tag-*, category-*) and WooCommerce (product_cat-*,
    # product_tag-*, product_brand-*) put on a post or product.
    TAXONOMY = /(?<![\w-])(?:tag|category|has|product_(?:cat|tag|brand))-[\w-]+/.freeze
    MIN_CARD_RUN = 3
    MIN_LEFT = 200
    CARD_RUN_SHARE = 0.2
    # A note continues the prose only after a sentence or more of it, not after a line of links.
    NOTE_PROSE = 80
    FOOTNOTE_MARK = /\A[*†‡§]+/.freeze
    # The word goes with its separators: "footer__disclaimer" without it is "footer", not "footer__".
    DISCLAIMER_WORD = /[-_]*#{Patterns::DISCLAIMER.source}[-_]*/.freeze
    SIGNATURE_WORD = /[-_]*#{Patterns::SIGNATURE.source}[-_]*/.freeze
    IN_SECTIONING = 1
    MAY_BE_SHIELDED = 2
    MAY_BE_DOMINANT = 4

    # The counts of the page left, or nil when member panels were replaced
    # with new elements.
    attr_reader :stats, :doc_numbered, :streamed_placed, :streamed_parents, :unnumbered_nodes

    def initialize(body, stats: nil, has_chrome_itemtype: true)
      @body = body
      @pre_stats = stats
      @has_chrome_itemtype = has_chrome_itemtype
      @doc_numbered = false
      @streamed_placed = false
      @streamed_parents = nil
      @unnumbered_nodes = false
    end

    def call
      @stats =
        if @pre_stats
          @pre_stats
        elsif @body.key?(Dom::KEY)
          Stats.new(@body, collect_classes: true, indexed: true)
        else
          Stats.new(@body, collect_classes: true, assign_keys: true, indexed: true)
        end
      @shared_keys = @stats.shared_keys
      unless @stats.indexed?
        prev = @stats
        @stats = Stats.new(@body, collect_classes: true, indexed: true)
        @stats.doc_numbered = prev.doc_numbered
        @stats.streamed_placed = prev.streamed_placed
        @stats.streamed_parents = prev.streamed_parents
        @stats.unnumbered_nodes = prev.unnumbered_nodes
      end
      @total = @stats.text_chars_at(0)
      @dom_threshold = @total * 0.5
      @dom_threshold = 200.0 if @dom_threshold < 200.0
      @has_anchors = !@stats.has_anchors.nil? ? @stats.has_anchors : true
      if @stats.fused?
        init_landmarks_from_stats
      else
        init_unnumbered_landmarks_and_attrs
      end
      @class_kind = Hash.new do |cache, signature|
        cache[signature] = classify_signature(signature)
      end
      @raw_class_kind = {}.compare_by_identity
      @disclaimer_only = Hash.new do |cache, signature|
        cache[signature] = signature.include?("discl") && disclaimer_only?(signature)
      end
      @signature_only = Hash.new do |cache, signature|
        cache[signature] = signature.include?("signature") && signature_only?(signature)
      end
      @noise = Hash.new { |cache, signature| cache[signature] = signature.gsub(TAXONOMY, " ").match?(Patterns::NOISE) }
      @notes_int = {}
      @prose_blocks = Set.new
      @pending_need_id = nil
      @card_min_chars = nil
      @f_chars = @stats.chars_arr
      @f_lchars = @stats.lchars_arr
      @f_scg = @stats.shared_cb_group
      @f_shared_winner = @stats.shared_group_winner
      @card_classes = card_classes
      @card_bases = @card_classes.map { |classes| base_classes(classes) }

      flags = 0
      flags |= MAY_BE_SHIELDED unless @shielded_int.nil?
      flags |= MAY_BE_DOMINANT if @shared_keys || @total >= 200.0
      flags |= IN_SECTIONING if @body["role"] == "main" || inside_sectioning?(@body)

      removals = []
      removal_indices = []
      walk(removals, removal_indices, flags)
      if almost_empty_without?(removal_indices)
        keep = content_guess(removals, removal_indices)
        if keep
          keep_idx = removals.index(keep)
          removals.delete_at(keep_idx)
          removal_indices.delete_at(keep_idx)
        end
      end
      if removals.none? { |_, kind| kind == :panel }
        @stats.remove_indexed(removal_indices, removals.map(&:first))
        @stats.shared_keys = true if @shared_keys
        @doc_numbered = @stats.doc_numbered
        @streamed_placed = @stats.streamed_placed
        @streamed_parents = @stats.streamed_parents
        @unnumbered_nodes = @stats.unnumbered_nodes
        return self
      end

      has_template = @stats.has_template
      doc_numbered = @stats.doc_numbered
      has_anchors = @stats.has_anchors
      has_keyless = @stats.has_keyless
      streamed_placed = @stats.streamed_placed
      streamed_parents = @stats.streamed_parents
      unnumbered_nodes = @stats.unnumbered_nodes
      @stats.ensure_all_keys! if @shared_keys || has_keyless
      @stats.release_index!
      removals.each do |node, kind|
        if kind == :panel
          if !doc_numbered && (!node.at_css_impl(MemberPanel::HOLDERS).nil? || !node.at_css_impl(MemberPanel::STAMPS).nil?)
            doc_numbered = true
          end
          if MemberPanel.reduce(node, key_match: @shared_keys || has_keyless, streamed: streamed_placed)
            unnumbered_nodes = true
          end
        else
          node.remove
        end
      end
      if @shared_keys || has_keyless
        # The lines panels leave are new elements, and later passes measure by key.
        Dom.assign_keys(@body)
        @doc_numbered = doc_numbered
        @streamed_placed = streamed_placed
        @streamed_parents = streamed_parents
        @unnumbered_nodes = unnumbered_nodes
        @stats = nil
      else
        @stats = Stats.new(
          @body,
          assign_keys: true, indexed: true,
          has_template: has_template, overwrite_keys: true
        )
        @stats.doc_numbered = doc_numbered
        @stats.has_anchors = has_anchors
        @stats.streamed_placed = streamed_placed
        @stats.streamed_parents = streamed_parents
        @stats.unnumbered_nodes = unnumbered_nodes
        @doc_numbered = doc_numbered
        @streamed_placed = streamed_placed
        @streamed_parents = streamed_parents
        @unnumbered_nodes = unnumbered_nodes
      end
      self
    end

    private

    def init_landmarks_from_stats
      parent_idx = @stats.parent_idx
      landmark_idxs = nil
      landmarks_matched = false
      if (mains = @stats.main_indices)
        mains.each do |idx|
          next unless @stats.live_index?(idx)

          (landmark_idxs ||= []) << idx
          landmarks_matched = true
        end
      end
      if (lms = @stats.landmark_indices)
        lms.each do |idx|
          next unless @stats.live_index?(idx)

          (landmark_idxs ||= []) << idx
          landmarks_matched = true
        end
      end
      if (articles = @stats.article_indices)
        article_idx = nil
        article_count = 0
        articles.each do |idx|
          next unless @stats.live_index?(idx)

          article_count += 1
          article_idx = idx
          break if article_count > 1
        end
        (landmark_idxs ||= []) << article_idx if article_count == 1
      end
      if landmark_idxs
        shielded_int = {}
        keyless = @stats.keyless_idxs
        landmark_idxs.each do |idx|
          cur = idx
          while cur && cur >= 0
            unless keyless && keyless[cur]
              break if shielded_int[cur]

              shielded_int[cur] = true
            end
            cur = parent_idx[cur]
          end
        end
        if (outer_matched = @stats.outer_ancestor_matched_indices)
          outer_matched.each_key { |oi| shielded_int[oi] = true }
        end
        propagate_shared_set!(shielded_int, @stats.shared_groups)
        @shielded_int = shielded_int
      else
        @shielded_int = nil
      end
      @has_itemtype = @has_chrome_itemtype
      @stats.doc_numbered = true if landmarks_matched
      @ad_attributes = true
    end

    def init_unnumbered_landmarks_and_attrs
      @shielded_int = shielded_keys
      # Few pages carry ad attributes; asking the page once per name (it also
      # reads templates, which the walk skips) spares asking every element for
      # each. A selector list would number the page's nodes for sorting, and
      # copies made later would then list nodes in another order. When
      # landmarks matched above, css(LANDMARKS) already numbered the page.
      @stats.doc_numbered = true if @landmarks_matched
      @body.css(LANDMARKS) if @stats.streamed_placed && !@stats.has_template
      @ad_attributes =
        if @landmarks_matched || @stats.doc_numbered
          !@body.at_css_impl(AD_ATTRIBUTES_IS).nil?
        else
          AD_ATTRIBUTE_SELECTORS.any? { |selector| !@body.at_css_impl(selector).nil? }
        end
      @has_itemtype = !@body.at_css_impl("[itemtype]").nil?
    end

    def shielded_keys
      nodes = @stats.nodes
      len = nodes.size
      if @stats.has_template
        landmarks = @body.css(LANDMARKS).to_a
        @landmarks_matched = !landmarks.empty?
        articles = @body.css_impl("article")
        landmarks << articles.first if articles.size == 1
        return nil if landmarks.empty?

        key_to_idx = {}
        i = 0
        while i < len
          if (k = Dom.key(nodes[i]))
            key_to_idx[k] = i
          end
          i += 1
        end
        shielded_int = {}
        el_type = Nokolexbor::Node::ELEMENT_NODE
        has_outer_keys = !@stats.outer_ancestor_keys.nil?
        landmarks.each do |node|
          cur = node
          while cur
            if cur.type == el_type && (k = Dom.key(cur)) && (idx = key_to_idx[k])
              break if shielded_int[idx] && !has_outer_keys

              shielded_int[idx] = true
            end
            cur = cur.parent
          end
        end
        return shielded_int
      end

      names_arr = (@stats.names_arr ||= Array.new(len))
      subtree_end = @stats.subtree_end
      removed_arr = @stats.removed_arr
      parent_idx = @stats.parent_idx
      landmark_idxs = nil
      landmarks_matched = false
      article_idx = nil
      article_count = 0

      i = 1
      while i < len
        if removed_arr && removed_arr[i]
          i = subtree_end[i] + 1
          next
        end
        node = nodes[i]
        nm = (names_arr[i] ||= node.name)
        if nm == "main" || node["role"] == "main" ||
           ((ip = node["itemprop"]) && ip.include?("articleBody") && ip.split(Dom::HTML_WS).include?("articleBody"))
          (landmark_idxs ||= []) << i
          landmarks_matched = true
        end
        if nm == "article"
          article_count += 1
          article_idx = i
        end
        i += 1
      end
      @landmarks_matched = landmarks_matched
      (landmark_idxs ||= []) << article_idx if article_count == 1
      return nil unless landmark_idxs

      shielded_int = {}
      keyless = @stats.keyless_idxs
      landmark_idxs.each do |idx|
        cur = idx
        while cur && cur >= 0
          unless keyless && keyless[cur]
            break if shielded_int[cur]

            shielded_int[cur] = true
          end
          cur = parent_idx[cur]
        end
      end
      if (outer_matched = @stats.outer_ancestor_matched_indices)
        outer_matched.each_key { |oi| shielded_int[oi] = true }
      end
      propagate_shared_set!(shielded_int, @stats.shared_groups)
      shielded_int
    end

    def propagate_shared_set!(set, shared_groups)
      return unless set && shared_groups

      shared_groups.each_value do |members|
        if members.any? { |c| set[c] }
          members.each { |c| set[c] = true }
        end
      end
    end

    # Code is never furniture, whatever classes its highlighter gives tokens.
    # Nothing is removed during the walk, so the element pointers stay valid.
    def walk(removals, removal_indices, root_flags)
      nodes = @stats.nodes
      classes_arr = @stats.classes_arr
      subtree_end = @stats.subtree_end
      chars_arr = @stats.chars_arr
      lchars_arr = @stats.lchars_arr
      removed_arr = @stats.removed_arr
      len = nodes.size
      shielded_int = @shielded_int
      dom_threshold = @dom_threshold
      names_arr = (@stats.names_arr ||= Array.new(len))
      ids_arr = (@stats.ids_arr ||= Array.new(len))
      ad_attributes = @ad_attributes
      has_itemtype = @has_itemtype
      raw_class_kind = @raw_class_kind
      class_kind = @class_kind
      prose_blocks = @prose_blocks
      chrome_roles = Patterns::CHROME_ROLES
      parent_idx = @stats.parent_idx
      csigs = Thread.current[Dom::CLASS_SIGNATURES]
      phrasing = PHRASING
      scg = @stats.shared_cb_group
      shared_winner = @stats.shared_group_winner
      shared_groups = @stats.shared_groups
      keep_dom = !shared_groups.nil? || @stats.has_keyless
      keep_shield = keep_dom || !@stats.outer_ancestor_keys.nil?

      end_stack = []
      flag_stack = []
      cur_end = len
      flags = root_flags

      i = 1
      while i < len
        if removed_arr && removed_arr[i]
          i = subtree_end[i] + 1
          next
        end
        while i > cur_end
          cur_end = end_stack.pop
          flags = flag_stack.pop
        end

        child = nodes[i]
        name = names_arr[i] || (names_arr[i] = child.name)
        if name == "pre" || name == "code"
          i = subtree_end[i] + 1
          next
        end

        child_flags = flags
        if (flags & MAY_BE_SHIELDED) != 0
          if shielded_int[i]
            next_flags = child_flags
            if (next_flags & IN_SECTIONING) == 0 && (SECTIONING.include?(name) || child["role"] == "main")
              next_flags |= IN_SECTIONING
            end
            se = subtree_end[i]
            if se > i && next_flags != flags
              end_stack << cur_end
              flag_stack << flags
              cur_end = se
              flags = next_flags
            end
            i += 1
            next
          end
          child_flags &= ~MAY_BE_SHIELDED unless keep_shield
        end

        if name == "aside"
          if aside_noise?(i, child)
            removals << [child, :chrome]
            removal_indices << i
            i = subtree_end[i] + 1
          else
            next_flags = child_flags | IN_SECTIONING
            se = subtree_end[i]
            if se > i && next_flags != flags
              end_stack << cur_end
              flag_stack << flags
              cur_end = se
              flags = next_flags
            end
            i += 1
          end
          next
        elsif name == "nav" || (name == "footer" && (flags & IN_SECTIONING) == 0)
          removals << [child, :chrome]
          removal_indices << i
          i = subtree_end[i] + 1
          next
        elsif name == "header"
          ei = scg && (gid = scg[i]) ? shared_winner[gid] : i
          tchars = chars_arr[ei] - lchars_arr[ei]
          if site_header_in_walk?(child, i, flags, tchars)
            removals << [child, :chrome]
            removal_indices << i
            i = subtree_end[i] + 1
            next
          end
        end

        role = child["role"]
        if role && chrome_roles.include?(role) && chrome_role_in_walk?(child, i, role, flags)
          removals << [child, :chrome]
          removal_indices << i
          i = subtree_end[i] + 1
          next
        end

        tchars = nil
        if (flags & MAY_BE_DOMINANT) != 0
          ei = scg && (gid = scg[i]) ? shared_winner[gid] : i
          tchars = chars_arr[ei] - lchars_arr[ei]
          if tchars >= dom_threshold
            next_flags = child_flags
            if (next_flags & IN_SECTIONING) == 0 && (SECTIONING.include?(name) || role == "main")
              next_flags |= IN_SECTIONING
            end
            se = subtree_end[i]
            if se > i && next_flags != flags
              end_stack << cur_end
              flag_stack << flags
              cur_end = se
              flags = next_flags
            end
            i += 1
            next
          end
          child_flags &= ~MAY_BE_DOMINANT unless keep_dom
        end

        if phrasing.include?(name)
          pidx = parent_idx[i]
          if pidx && pidx >= 0
            ep = scg && (gid = scg[pidx]) ? shared_winner[gid] : pidx
            ei = scg && (gid = scg[i]) ? shared_winner[gid] : i
            if chars_arr[ep] - chars_arr[ei] >= 20
            next_flags = child_flags
            if (next_flags & IN_SECTIONING) == 0 && role == "main"
              next_flags |= IN_SECTIONING
            end
            se = subtree_end[i]
            if se > i && next_flags != flags
              end_stack << cur_end
              flag_stack << flags
              cur_end = se
              flags = next_flags
            end
            i += 1
            next
            end
          end
        end

        classes = classes_arr[i]
        id = ids_arr[i]
        if id.nil?
          id = child["id"]
          ids_arr[i] = id || false
        elsif id == false
          id = nil
        end
        matched_sig = nil
        matched =
          (name == "ins" && classes && classes.include?("adsbygoogle")) ||
          (id && id.start_with?("div-gpt-ad", "google_ads")) ||
          (ad_attributes && (
            child.key?("data-ad-slot") || child.key?("data-ad-unit") || child.key?("data-adunit") ||
            child.key?("data-ad-client") || child.key?("data-google-query-id") || child.key?("data-ad-format")
          )) ||
          (has_itemtype && (itemtype = child["itemtype"]) && itemtype.match?(Patterns::CHROME_ITEMTYPES)) ||
          ((aria = child["aria-label"]) && aria.match?(Patterns::ARIA_LABEL) &&
            name != "main" && name != "article")

        unless matched || (classes.nil? && id.nil?)
          if id.nil?
            if prose_blocks.empty? || !prose_part_classes?(classes)
              entry = raw_class_kind[classes]
              if entry.nil?
                if !Patterns.might_be_noise_raw?(classes)
                  entry = raw_class_kind[classes] = false
                else
                  sig = csigs ? (csigs[classes] ||= Dom.signature_of(classes).freeze) : Dom.signature_of(classes)
                  if sig.empty?
                    raw_class_kind[classes] = false
                    entry = false
                  else
                    k = class_kind[sig]
                    entry = raw_class_kind[classes] = (k ? [k, sig] : false)
                  end
                end
              end
              if entry
                matched_sig = entry[1]
                matched = finish_class_noise?(child, i, classes, entry[0], matched_sig, child_flags, tchars)
              end
            end
          else
            matched = class_noise_with_id?(child, i, classes, id, child_flags, tchars, csigs)
          end
        end

        if matched
          is_panel =
            if matched_sig
              matched_sig.match?(Patterns::MEMBER_PANEL)
            elsif (classes.nil? || !Patterns.might_be_panel_raw?(classes)) &&
                  (id.nil? || !Patterns.might_be_panel_raw?(id))
              false
            else
              MemberPanel.panel_for?(classes, id, @has_anchors, child)
            end
          removals << [child, is_panel ? :panel : :guess]
          removal_indices << i
          i = subtree_end[i] + 1
        else
          next_flags = child_flags
          if (next_flags & IN_SECTIONING) == 0 && (SECTIONING.include?(name) || role == "main")
            next_flags |= IN_SECTIONING
          end
          se = subtree_end[i]
          if se > i && next_flags != flags
            end_stack << cur_end
            flag_stack << flags
            cur_end = se
            flags = next_flags
          end
          i += 1
        end
      end
    end

    def almost_empty_without?(removal_indices)
      total = @stats.chars_at(0)
      removed = 0.0
      removal_indices.each { |idx| removed += @stats.chars_at(idx) }
      total - removed < MIN_LEFT
    end

    def content_guess(removals, removal_indices)
      best = nil
      best_chars = -1.0
      removals.each_with_index do |pair, j|
        next unless pair[1] == :guess

        ch = @stats.chars_at(removal_indices[j])
        if ch > best_chars
          best_chars = ch
          best = pair
        end
      end
      return unless best && best_chars >= MIN_LEFT

      signature = Dom.signature(best.first)
      best unless signature.match?(Patterns::PLACE) || signature.match?(Patterns::OVERLAY)
    end

    def chrome_role_in_walk?(node, idx, role, flags, check_dominant: false)
      return false unless Patterns::CHROME_ROLES.include?(role)

      case role
      when "complementary" then aside_noise?(idx, node)
      when "banner" then check_dominant ? site_header?(idx, node) : site_header_in_walk?(node, idx, flags, nil)
      when "alert", "status" then Dom.char_count(node.content) < 300
      when "tablist" then tab_strip?(idx, node)
      else true
      end
    end

    # Sites also put role=tablist on the wrapper around the tabs and their
    # panels, or on an FAQ accordion; only a strip of short labels or links
    # is chrome.
    def tab_strip?(idx, node)
      return false if node.at_css("[role=tabpanel]")

      @stats.text_chars_at(idx) < 200 || @stats.link_density_at(idx) > 0.5
    end

    def classify_signature(signature)
      if Patterns.furniture?(signature) then :furniture
      elsif signature.include?("header") && signature.match?(Patterns::HEADER) then :header
      elsif Patterns.menu?(signature) then :menu
      else false
      end
    end

    def class_noise_with_id?(node, idx, classes, id, flags, tchars, csigs)
      return false if !@prose_blocks.empty? && classes && prose_part_classes?(classes)

      cl_entry = classes ? raw_kind(classes, csigs) : false
      id_may_noise = Patterns.might_be_noise_raw?(id)
      return false if !cl_entry && !id_may_noise

      name_id = !@has_anchors || !node.key?(Dom::ANCHOR) ? id : nil
      if name_id.nil?
        return false unless cl_entry

        return finish_class_noise?(node, idx, classes, cl_entry[0], cl_entry[1], flags, tchars)
      end

      id_sig = Dom.signature_of(name_id)
      id_kind =
        if !id_may_noise || id_sig.empty?
          false
        elsif @class_kind.key?(id_sig)
          @class_kind[id_sig]
        else
          classify_signature(id_sig)
        end
      return false if !cl_entry && !id_kind

      if cl_entry
        cl_kind = cl_entry[0]
        kind = if cl_kind == :furniture || id_kind == :furniture then :furniture
               elsif cl_kind == :header || id_kind == :header then :header
               else :menu
               end
        signature = id_sig.empty? ? cl_entry[1] : "#{cl_entry[1]} #{id_sig}"
      else
        kind = id_kind
        cl_sig = if classes
                   csigs ? (csigs[classes] ||= Dom.signature_of(classes).freeze) : Dom.signature_of(classes)
                 else
                   ""
                 end
        signature = cl_sig.empty? ? id_sig : "#{cl_sig} #{id_sig}"
      end

      finish_class_noise?(node, idx, classes, kind, signature, flags, tchars)
    end

    def raw_kind(classes, csigs)
      cached = @raw_class_kind[classes]
      return cached unless cached.nil?

      unless Patterns.might_be_noise_raw?(classes)
        return @raw_class_kind[classes] = false
      end

      sig = csigs ? (csigs[classes] ||= Dom.signature_of(classes).freeze) : Dom.signature_of(classes)
      return @raw_class_kind[classes] = false if sig.empty?

      k = @class_kind[sig]
      @raw_class_kind[classes] = k ? [k, sig] : false
    end

    def finish_class_noise?(node, idx, classes, kind, signature, flags, tchars)
      eff = @f_scg && (gid = @f_scg[idx]) ? @f_shared_winner[gid] : idx
      if tchars.nil?
        tchars = @f_chars[eff] - @f_lchars[eff]
      end
      if kind == :header
        return false unless site_header_in_walk?(node, idx, flags, tchars)
      elsif kind == :menu
        c = @f_chars[eff]
        return false unless c != 0 && @f_lchars[eff].to_f / c > 0.5
      else
        return false if signature.include?("signature") && @signature_only[signature] && !forum_signature?(node, signature)
        if tchars >= 400.0
          c = @f_chars[eff]
          ld = c == 0 ? 0.0 : @f_lchars[eff].to_f / c
          if ld < 0.2 && !signature.match?(Patterns::PLACE) && !signature.gsub(DRAWER, " ").match?(Patterns::NOISE) &&
             node.css("p").size >= 2
            @prose_blocks.merge(classes.to_s.split.select { |token| Patterns.furniture?(token.downcase) })
            return false
          end
        end
        return false if tchars >= 200.0 && !@noise[signature] && signature.match?(Patterns::POSITIVE)
        return false if signature.include?("discl") && content_note_for?(idx, node, signature)
      end

      resolve_pending_need_id if @pending_need_id && !@card_bases_resolved && pending_need_id_matches?(classes || "")
      @card_bases.empty? || !card_classes?(idx, node, classes)
    end

    # Fine print about the site is furniture, but a note on the content right
    # before it belongs to that content: a paragraph continuing the prose, or
    # the footnote to a mark in it ("40-46 states*"). Widgets nest the note's
    # text in an element named like the note.
    def content_note_for?(idx, node, signature)
      return false unless @disclaimer_only[signature]

      pidx = @stats.parent_idx[idx]
      keyless = @stats.keyless_idxs
      pk = keyless && keyless[pidx] ? -1 : pidx
      note = @notes_int[pk] || annotates_previous?(idx, node)
      if note
        if keyless && keyless[idx]
          @notes_int[-1] = true
        else
          @notes_int[idx] = true
          if (scg = @stats.shared_cb_group) && (gid = scg[idx]) && (members = @stats.shared_groups[gid])
            members.each { |c| @notes_int[c] = true }
          end
        end
      end
      note
    end

    def annotates_previous?(idx, node)
      previous = node.previous_element
      return false unless previous

      prose_note?(idx, node, previous) || footnote_to?(node, previous)
    end

    def prose_note?(idx, node, previous)
      return false unless @stats.names_arr[idx] == "p" && previous.name == "p"

      prev_idx = find_prev_sibling_idx(idx, previous)
      prev_chars = prev_idx ? @stats.text_chars_at(prev_idx) : @stats.text_chars(previous)
      prev_chars >= NOTE_PROSE && !Patterns.furniture?(Dom.signature(previous))
    end

    def find_prev_sibling_idx(idx, previous)
      pidx = @stats.parent_idx[idx]
      parent_idx = @stats.parent_idx
      nodes = @stats.nodes
      rem = @stats.removed_arr
      j = idx - 1
      while j > pidx
        j = parent_idx[j] while parent_idx[j] > pidx
        return (nodes[j] == previous ? j : nil) unless rem && rem[j]

        j -= 1
      end
      nil
    end

    def footnote_to?(node, previous)
      lines = node.css("p, li")
      @stats.doc_numbered = true unless lines.empty?
      marks = [node, *lines].map { |line| Dom.text(line)[FOOTNOTE_MARK] }.compact.uniq
      marks.any? { |mark| previous.content.match?(/[[:alnum:]]#{Regexp.escape(mark)}/) }
    end

    # Only a signature that is furniture for its disclaimer name alone can be
    # a note; "ad-disclaimer" or "footer__disclaimer" stays furniture.
    def disclaimer_only?(signature)
      signature.match?(Patterns::DISCLAIMER) && !Patterns.furniture?(signature.gsub(DISCLAIMER_WORD, " "))
    end

    # Furniture for its signature name alone ("signature", "member-signature").
    def signature_only?(signature)
      signature.match?(Patterns::SIGNATURE) && !Patterns.furniture?(signature.gsub(SIGNATURE_WORD, " "))
    end

    # A member's signature is named after the post ("message-signature") or
    # sits in one; a function's signature in API docs does neither.
    def forum_signature?(node, signature)
      signature.gsub(SIGNATURE_WORD, " ").match?(Patterns::POST) ||
        node.ancestors.any? { |ancestor| ancestor.element? && Dom.signature(ancestor).match?(Patterns::POST) }
    end

    def furniture_class?(idx, node)
      signature = Dom.signature(node)
      return false if signature.empty?

      kind = @class_kind[signature]
      return false unless kind
      return site_header?(idx, node) if kind == :header
      return @stats.link_density_at(idx) > 0.5 if kind == :menu
      return false if @signature_only[signature] && !forum_signature?(node, signature)
      return false if prose_section_classes?(idx, node, signature, @stats.classes_arr[idx])
      return true if @noise[signature]

      !(signature.match?(Patterns::POSITIVE) && @stats.text_chars_at(idx) >= 200)
    end

    # Sections named after the TOC entry or skip link that points to them
    # ("toc-para", "skip-item") and accordions named "drawer" like slide-out
    # panels are content when they hold prose. Furniture named for its place
    # on the page or for an overlay, ad or share bar is not.
    def prose_section_classes?(idx, node, signature, classes)
      return false if @stats.text_chars_at(idx) < 400 || @stats.link_density_at(idx) >= 0.2
      return false if signature.match?(Patterns::PLACE) || signature.gsub(DRAWER, " ").match?(Patterns::NOISE)
      return false if node.css("p").size < 2

      @prose_blocks.merge(classes.to_s.split.select { |token| Patterns.furniture?(token.downcase) })
      true
    end

    def chrome_element?(idx, node)
      name = (@stats.names_arr ||= Array.new(@stats.nodes.size))[idx] ||= node.name
      case name
      when "nav" then true
      when "footer" then !inside_sectioning?(node)
      when "header" then site_header?(idx, node)
      when "aside" then aside_noise?(idx, node)
      else false
      end
    end

    def chrome_role?(idx, node)
      role = node["role"]
      return false unless role && Patterns::CHROME_ROLES.include?(role)

      chrome_role_in_walk?(node, idx, role, inside_sectioning?(node) ? IN_SECTIONING : 0, check_dominant: true)
    end

    # Per the HTML spec a header inside sectioning content belongs to that
    # section; outside, one holding the page title (h1, few links, no
    # navigation) is still content.
    def site_header?(idx, node)
      site_header_in_walk?(node, idx, inside_sectioning?(node) ? IN_SECTIONING : MAY_BE_DOMINANT, nil)
    end

    def site_header_in_walk?(node, idx, flags, tchars)
      return false if (flags & IN_SECTIONING) != 0
      if (flags & MAY_BE_DOMINANT) != 0
        tchars ||= @stats.text_chars_at(idx)
        return false if tchars >= @dom_threshold
      end

      title_block = @stats.link_density_at(idx) < 0.5 &&
                    subtree_has_h1?(idx) &&
                    !subtree_has_nav?(idx)
      !title_block
    end

    def subtree_has_h1?(idx)
      h_idxs = @stats.heading_indices
      se = @stats.subtree_end[idx]
      if h_idxs
        pos = h_idxs.bsearch_index { |hi| hi > idx }
        return false unless pos

        names_arr = @stats.names_arr
        hlen = h_idxs.size
        while pos < hlen
          hi = h_idxs[pos]
          break if hi > se

          return true if names_arr[hi] == "h1" && @stats.live_index?(hi)

          pos += 1
        end
        return false
      end
      nodes = @stats.nodes
      names_arr = (@stats.names_arr ||= Array.new(nodes.size))
      removed_arr = @stats.removed_arr
      subtree_end = @stats.subtree_end
      j = idx + 1
      while j <= se
        if removed_arr && removed_arr[j]
          j = subtree_end[j] + 1
          next
        end
        return true if (names_arr[j] || (names_arr[j] = nodes[j].name)) == "h1"

        j += 1
      end
      false
    end

    def subtree_has_nav?(idx)
      se = @stats.subtree_end[idx]
      nodes = @stats.nodes
      names_arr = (@stats.names_arr ||= Array.new(nodes.size))
      removed_arr = @stats.removed_arr
      subtree_end = @stats.subtree_end
      j = idx + 1
      while j <= se
        if removed_arr && removed_arr[j]
          j = subtree_end[j] + 1
          next
        end
        if (names_arr[j] || (names_arr[j] = nodes[j].name)) == "nav"
          @stats.doc_numbered = true
          return true
        end
        if (r = nodes[j]["role"]) && (r == "navigation" || r == "search")
          @stats.doc_numbered = true
          return true
        end

        j += 1
      end
      false
    end

    def aside_noise?(idx, node)
      !(inside_content?(node) && @stats.link_density_at(idx) < 0.5)
    end

    def inside_sectioning?(node)
      ancestor = node.parent
      while ancestor
        return true if ancestor.element? && (SECTIONING.include?(ancestor.name) || ancestor["role"] == "main")

        ancestor = ancestor.parent
      end
      false
    end

    def inside_content?(node)
      ancestor = node.parent
      while ancestor
        if ancestor.element? && (CONTENT_ANCESTORS.include?(ancestor.name) || ancestor["role"] == "main" ||
            ((itemprop = ancestor["itemprop"]) && itemprop.include?("articleBody")))
          return true
        end

        ancestor = ancestor.parent
      end
      false
    end
  end
end
