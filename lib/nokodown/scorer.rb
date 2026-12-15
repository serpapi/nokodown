# frozen_string_literal: true

module Nokodown
  # Readability's paragraph scoring, run without rewriting the DOM: paragraphs
  # push score up to their ancestors, the best ancestor wins, and siblings that
  # look like part of the same article are merged back in.
  class Scorer
    # core is what Readability merges; nodes adds the sibling sections.
    Result = Struct.new(:top, :nodes, :score, :core, :node_idxs, :core_idxs, :lead_idxs)

    SCORED = Set.new(%w[p td pre section h2 h3 h4 h5 h6]).freeze
    PARAGRAPH_MIN = 25
    SECTIONS_SHARE = 0.75
    SECTION_LINK_DENSITY = 0.25
    TOP_CANDIDATES = 5
    LEAD_PARAGRAPH = 80
    LEAD_PARAGRAPHS = 2
    LEAD_SHARE = 0.5
    LEAD_TAGS = %w[div section].freeze
    LEAD_LABELS = %w[role aria-label aria-labelledby].freeze
    LEAD_HEADINGS = Set.new(%w[h2 h3 h4 h5 h6]).freeze
    LEAD_HEADING = 80
    NOT_LEAD = /
      a(?:uthor|bout|lert)|b(?:yline|(?<![a-z]b)io(?![a-z]))|callout|disclos|m(?:(?<![a-z]m)eter|ember)|notice|
      p(?:ay-?wall|r(?:emium|ivacy|omo|ev(?:ious)?(?![a-z])))|reg-?wall|survey|teaser|writer
    /x.freeze
    # The commas Readability counts, for String#count.
    COMMAS = ",\u060C\uFE50\uFE10\uFE11\u2E41\u2E34\u2E32\uFF0C"
    ELEMENT_NODE = Nokolexbor::Node::ELEMENT_NODE
    TEXT_NODE = Nokolexbor::Node::TEXT_NODE
    CDATA_NODE = Nokolexbor::Node::CDATA_SECTION_NODE
    PARAGRAPH_BREAKERS = Dom::PARAGRAPH_BREAKERS
    BLOCK = Dom::BLOCK
    DIVIDERS = [1.0, 2.0, 6.0, 9.0, 12.0].freeze
    TF_BREAKER = 1
    TF_BLOCK   = 2
    TF_SCORED  = 4
    TF_DIV     = 8
    TF_P       = 16
    TAG_FLAGS = begin
      h = Hash.new(0)
      PARAGRAPH_BREAKERS.each { |t| h[t] |= TF_BREAKER }
      BLOCK.each { |t| h[t] |= TF_BLOCK }
      SCORED.each { |t| h[t] |= TF_SCORED }
      h["div"] |= TF_DIV
      h["p"] |= TF_P
      h.default = 0
      h.freeze
    end
    BLOCK_OR_BREAKER_MASK = TF_BREAKER | TF_BLOCK
    # Fewer non-whitespace chars than this cannot squish to PARAGRAPH_MIN (25) chars.
    MIN_SCORED_CHARS = (PARAGRAPH_MIN + 1) / 2
    # Only "hidden" and "scroll" utility tokens overlap with Patterns::NEGATIVE.
    UTIL_NEG_ASCII = /hidden|scroll/n.freeze
    UTIL_NEG_UTF8 = /hidden|scroll/.freeze
    UPPER_ASCII = /[A-Z]/n.freeze
    POSITIVE_ASCII = Regexp.new(Patterns::POSITIVE.source.b, Regexp::NOENCODING | Regexp::EXTENDED).freeze
    NEGATIVE_ASCII = Regexp.new(Patterns::NEGATIVE.source.b, Regexp::NOENCODING | Regexp::EXTENDED).freeze

    def self.class_weight(node)
      total = 0
      classes = node["class"]
      total += words_weight(classes.downcase) if classes && !classes.empty?
      id = node["id"]
      total += words_weight(id.downcase) if id && !id.empty?
      total
    end

    def self.class_weight_values(classes, id)
      total = 0
      if classes && !classes.empty?
        if Patterns.might_weigh_raw?(classes)
          total += words_weight(classes.ascii_only? && !classes.match?(UPPER_ASCII) ? classes : classes.downcase)
        end
      end
      if id && !id.empty?
        if Patterns.might_weigh_raw?(id)
          total += words_weight(id.ascii_only? && !id.match?(UPPER_ASCII) ? id : id.downcase)
        end
      end
      total
    end

    # Conditional cleaning deletes whatever weighs negative, so it ignores CSS
    # utility tokens and heading anchors ("media" in "h-social-media-tips").
    # Candidate scoring keeps Readability's weight, which some pages need to
    # pick the right candidate.
    # Words matching ignore count for nothing.
    def self.cleaning_weight(node, ignore: nil)
      total = 0
      classes = node["class"]
      total += cleaning_value_weight(classes, ignore) if classes && !classes.empty?
      id = Dom.name_id(node)
      total += cleaning_value_weight(id, ignore) if id && !id.empty?
      total
    end

    def self.cleaning_value_weight(value, ignore)
      cache = Thread.current[Dom::CLEANING_WEIGHTS]
      if cache
        by_ignore = (cache[ignore] ||= {})
        cached = by_ignore[value]
        return cached if cached
      end

      if (ignore.nil? || ignore.equal?(ContainerCheck::PLAYER_CLASS)) &&
         !Patterns.might_weigh_raw?(value)
        by_ignore[value] = 0 if cache
        return 0
      end

      if value.ascii_only?
        down = value.match?(UPPER_ASCII) ? value.downcase : value
        if ignore.nil?
          pos = down.match?(POSITIVE_ASCII) ? 25 : 0
          weight =
            if !down.match?(NEGATIVE_ASCII)
              pos
            elsif !down.match?(UTIL_NEG_ASCII)
              pos - 25
            else
              joined = down.split.reject { |token| utility_class?(token) }.join(" ")
              (joined.match?(POSITIVE_ASCII) ? 25 : 0) - (joined.match?(NEGATIVE_ASCII) ? 25 : 0)
            end
        else
          tokens = down.split.reject { |token| utility_class?(token) }
          tokens = tokens.map { |token| token.gsub(ignore, "") }
          weight = words_weight(tokens.join(" "))
        end
      else
        down = value.downcase
        weight = if ignore.nil? && !down.match?(UTIL_NEG_UTF8)
          words_weight(down)
        else
          tokens = down.split.reject { |token| utility_class?(token) }
          tokens = tokens.map { |token| token.gsub(ignore, "") } if ignore
          words_weight(tokens.join(" "))
        end
      end
      by_ignore[value] = weight if cache
      weight
    end

    # "lg:overflow-hidden" is judged without its variant prefix.
    def self.utility_class?(token)
      token.rpartition(":").last.match?(Patterns::UTILITY_CLASS)
    end

    # Pages repeat their class lists, so an extraction weighs each one once,
    # in a cache kept and dropped with the signatures.
    def self.words_weight(value)
      return 0 if value.empty?

      weights = Thread.current[Dom::WEIGHTS]
      return weigh(value) unless weights

      cached = weights[value]
      return cached if cached

      weights[value] = weigh(value)
    end

    def self.weigh(value)
      if value.ascii_only?
        (value.match?(POSITIVE_ASCII) ? 25 : 0) - (value.match?(NEGATIVE_ASCII) ? 25 : 0)
      else
        (value.match?(Patterns::POSITIVE) ? 25 : 0) - (value.match?(Patterns::NEGATIVE) ? 25 : 0)
      end
    end
    private_class_method :utility_class?, :words_weight, :weigh

    def initialize(root, stats, root_idx: nil)
      @root = root
      @root_idx = root_idx
      @stats = stats
    end

    def call
      if @stats.respond_to?(:indexed?) && @stats.indexed? && (root_idx = @root_idx || index_of(@root))
        @root_idx = root_idx
      else
        prev = @stats
        @stats = Stats.new(@root, indexed: true)
        if prev
          @stats.doc_numbered = prev.doc_numbered
          @stats.streamed_placed = prev.streamed_placed
          @stats.streamed_parents = prev.streamed_parents
          @stats.unnumbered_nodes = prev.unnumbered_nodes
        end
        @root_idx = 0
      end
      # A CSS selector list numbers the document's nodes so later selector
      # lists on a copy return elements in document order.
      if !@stats.doc_numbered || @stats.streamed_placed || @stats.unnumbered_nodes
        has_shared = if @stats.shared_groups || @stats.has_keyless || @stats.outer_ancestor_keys
                       @stats.ensure_all_keys! if @stats.lazy_keys
                       Dom.shared_keys?(@root)
                     else
                       false
                     end
        unless has_shared
          if @stats.streamed_placed || @stats.unnumbered_nodes
            b = @root.css_impl(Dom::PARAGRAPH_BREAKER_SELECTOR)
            p = @root.css_impl("p, div")
            numbered = !b.empty? || !p.empty?
            @stats.doc_numbered ||= numbered
            @stats.unnumbered_nodes = false if numbered
          else
            @stats.doc_numbered = !(@root.at_css_impl("p, div") ||
                                    @root.at_css_impl(Dom::PARAGRAPH_BREAKER_SELECTOR)).nil?
          end
        end
      end
      if prev
        prev.doc_numbered = true if @stats.doc_numbered
        prev.unnumbered_nodes = @stats.unnumbered_nodes
      end
      @has_anchors = @stats.has_anchors.nil? ? true : @stats.has_anchors
      @int_scores = {}
      if @stats.shared_cb_group || @stats.has_keyless || @stats.outer_ancestor_keys
        score_shared(@root_idx)
      else
        walk_and_score(@root_idx)
        return if @int_scores.empty?

        finalize
      end
    end

    private

    # Fallback for documents with shared-attribute formatting copies, where
    # copies share one key in the score table, secondary ignore set and
    # bottom-up paragraph check.
    def score_shared(root_idx)
      nodes = @stats.nodes
      chars_arr = @stats.chars_arr
      lchars_arr = @stats.lchars_arr
      classes_arr = @stats.classes_arr
      subtree_end = @stats.subtree_end
      parent_idx = @stats.parent_idx
      names_arr = (@stats.names_arr ||= Array.new(nodes.size))
      ids_arr = (@stats.ids_arr ||= Array.new(nodes.size))
      removed_arr = @stats.removed_arr
      sg = @stats.shared_groups
      scg = @stats.shared_cb_group
      shared_winner = @stats.shared_group_winner
      keyless = @stats.keyless_idxs
      @sec_answers = Thread.current[Dom::SECONDARY]
      @raw_weight_class = {}.compare_by_identity
      raw_sec_class = {}.compare_by_identity
      tag_flags = TAG_FLAGS
      root_end = subtree_end[root_idx]

      # Collect live pre-order indices under root_idx and post-order traversal.
      order = []
      stack_end = []
      stack_idx = []
      i = root_idx + 1
      while i <= root_end
        if removed_arr && removed_arr[i]
          i = subtree_end[i] + 1
          next
        end
        while !stack_end.empty? && i > stack_end[-1]
          order << stack_idx.pop
          stack_end.pop
        end
        se = subtree_end[i]
        if se == i
          order << i
        else
          stack_idx << i
          stack_end << se
        end
        i += 1
      end
      order << stack_idx.pop until stack_idx.empty?
      order << root_idx

      # Paragraph keys matching Dom.paragraph_keys(@root). Slots 0..root_end map
      # element indices/shared group ids; slot -1 (the last slot) holds keyless
      # nodes. When an ancestor above @root carries a key or keyless nodes exist
      # without shared formatting groups, delegate directly to Dom.paragraph_keys
      # so breaker climbs that collide with outer keys or nil match main.
      para_keys = Array.new(root_end + 2, false)
      if @stats.outer_ancestor_keys || (@stats.has_keyless && @stats.shared_groups.nil?)
        @stats.ensure_all_keys! if @stats.lazy_keys
        dom_pkeys = Dom.paragraph_keys(@root)
        order.each do |idx|
          para_keys[@stats.equiv_key(idx)] = true if dom_pkeys.include?(Dom.key(nodes[idx]))
        end
      else
        breaks = Array.new(root_end + 2, false)
        kless = keyless
        order.each do |idx|
          nm = names_arr[idx] || (names_arr[idx] = nodes[idx].name)
          k = kless && kless[idx] ? -1 : ((scg && scg[idx]) || idx)
          se = subtree_end[idx]
          broken = false
          if se > idx
            c = idx + 1
            while c <= se
              if removed_arr && removed_arr[c]
                c = subtree_end[c] + 1
                next
              end
              cnm = names_arr[c] || (names_arr[c] = nodes[c].name)
              if (tag_flags[cnm] & TF_BREAKER) != 0 || breaks[kless && kless[c] ? -1 : ((scg && scg[c]) || c)]
                broken = true
                break
              end
              c = subtree_end[c] + 1
            end
          end
          breaks[k] = broken
          para_keys[k] = true if nm == "p" || (nm == "div" && !broken)
        end
      end
      @shared_para_keys = para_keys

      # Secondary regions and all their descendants (propagated across shared keys).
      root_eff = scg && (gid = scg[root_idx]) ? shared_winner[gid] : root_idx
      sec_limit = (chars_arr[root_eff] - lchars_arr[root_eff]) * 0.5
      ignored = Array.new(root_end + 2, false)
      i = root_idx + 1
      while i <= root_end
        if removed_arr && removed_arr[i]
          i = subtree_end[i] + 1
          next
        end
        eff_i = scg && (gid = scg[i]) ? shared_winner[gid] : i
        if (chars_arr[eff_i] - lchars_arr[eff_i]) < sec_limit
          cl = classes_arr[i]
          sec = false
          if cl
            cached = raw_sec_class[cl]
            if cached.nil?
              cached = raw_sec_class[cl] =
                if !Patterns.might_be_secondary_raw?(cl)
                  false
                else
                  secondary_for_sig?(Dom.class_signature(cl))
                end
            end
            sec = cached
          end
          unless sec
            id = ids_arr[i]
            if id.nil?
              id = nodes[i]["id"]
              ids_arr[i] = id || false
            end
            if id && Patterns.might_be_secondary_raw?(id) && (!@has_anchors || !nodes[i].key?(Dom::ANCHOR))
              id_sig = Dom.signature_of(id)
              sec = !id_sig.empty? && secondary_for_sig?(id_sig)
            end
          end
          if sec
            j = i
            se = subtree_end[i]
            while j <= se
              if removed_arr && removed_arr[j]
                j = subtree_end[j] + 1
                next
              end
              ignored[@stats.equiv_key(j)] = true
              j += 1
            end
            i = se + 1
            next
          end
        end
        i += 1
      end

      scores = {}
      cand_node_idx = {}
      root_key = @stats.equiv_key(root_idx)
      has_tmpl = @stats.has_template
      kless = keyless
      order.each do |idx|
        k = kless && kless[idx] ? -1 : ((scg && scg[idx]) || idx)
        next if ignored[k]
        next if !has_tmpl && chars_arr[idx] < MIN_SCORED_CHARS

        nm = names_arr[idx] || (names_arr[idx] = nodes[idx].name)
        tfl = tag_flags[nm]
        if (tfl & TF_SCORED) != 0 || para_keys[k]
          pidx = parent_idx[idx]
          if (tfl & TF_P) != 0 && pidx && pidx >= root_idx && (names_arr[pidx] || nodes[pidx].name) == "div"
            if has_tmpl || chars_arr[pidx] == chars_arr[idx]
              pend = subtree_end[pidx]
              j = pidx + 1
              el_cnt = 0
              while j <= pend
                if removed_arr && removed_arr[j]
                  j = subtree_end[j] + 1
                  next
                end
                el_cnt += 1
                break if el_cnt > 1

                j = subtree_end[j] + 1
              end
              pidx = parent_idx[pidx] if el_cnt == 1 && single_element_div?(nodes[pidx])
            end
          end
          add_shared_score(Dom.text(nodes[idx]), pidx, root_idx, root_key,
                           scores, cand_node_idx,
                           nodes, names_arr, classes_arr, ids_arr, parent_idx)
        elsif (tfl & TF_DIV) != 0
          buf = nil
          ch = nodes[idx].child
          while ch
            t = ch.type
            if t == ELEMENT_NODE
              if (tag_flags[ch.name] & BLOCK_OR_BREAKER_MASK) != 0
                if buf
                  txt = Dom.squish!(buf)
                  unless txt.empty?
                    add_shared_score(txt, idx, root_idx, root_key,
                                     scores, cand_node_idx,
                                     nodes, names_arr, classes_arr, ids_arr, parent_idx)
                  end
                  buf = nil
                end
              else
                c = ch.content
                buf ? (buf << c) : (buf = +c) unless c.empty?
              end
            elsif t == Stats::TEXT_NODE || t == Stats::CDATA_NODE
              c = ch.content
              buf ? (buf << c) : (buf = +c) unless c.empty?
            end
            ch = ch.next_sibling
          end
          if buf
            txt = Dom.squish!(buf)
            unless txt.empty?
              add_shared_score(txt, idx, root_idx, root_key,
                               scores, cand_node_idx,
                               nodes, names_arr, classes_arr, ids_arr, parent_idx)
            end
          end
        end
      end

      return if scores.empty?

      scores.each_key do |k|
        cidx = cand_node_idx[k]
        scores[k] *= 1 - @stats.link_density_at(cidx)
      end
      # Populate @int_scores keyed by node idx (propagated across shared copies)
      # so climb/merge_siblings/with_sections look up by idx seamlessly.
      ranked_keys = scores.keys.max_by(TOP_CANDIDATES) { |k| scores[k] }
      ranked_idxs = ranked_keys.map { |k| cand_node_idx[k] }
      scores.each do |k, val|
        if k == -1 && keyless
          keyless.each_key { |m| @int_scores[m] = val }
        elsif sg && (members = sg[k])
          members.each { |m| @int_scores[m] = val }
        else
          @int_scores[cand_node_idx[k]] = val
        end
      end
      top_idx = climb(shared_ancestor(ranked_idxs) || ranked_idxs.first)
      core_idxs = merge_siblings(top_idx)
      node_idxs = with_sections(top_idx, core_idxs)
      core_nodes = core_idxs.map { |m| nodes[m] }
      all_nodes = node_idxs.equal?(core_idxs) ? core_nodes : node_idxs.map { |m| nodes[m] }
      Result.new(nodes[top_idx], all_nodes, @int_scores[top_idx] || 0.0, core_nodes, node_idxs, core_idxs)
    end

    def add_shared_score(text, pidx, root_idx, root_key,
                         scores, cand_node_idx,
                         nodes, names_arr, classes_arr, ids_arr, parent_idx)
      return if text.length < PARAGRAPH_MIN || pidx.nil? || pidx < root_idx

      points = 2 + text.count(COMMAS) + ((l = text.length / 100) < 3 ? l : 3)
      pts_f = points.to_f
      cur = pidx
      level = 0
      while cur && cur >= root_idx && level < 5
        ck = @stats.equiv_key(cur)
        unless scores.key?(ck)
          cand_node_idx[ck] = cur
          nm = names_arr[cur] || (names_arr[cur] = nodes[cur].name)
          scores[ck] = initial_score(cur, nm, nodes, classes_arr, ids_arr).to_f
        end
        scores[ck] += pts_f / DIVIDERS[level]
        break if ck == root_key

        cur = parent_idx[cur]
        level += 1
      end
    end

    def index_of(node)
      key = Dom.key(node)
      return nil unless key

      idx = key.to_i
      nodes = @stats.nodes
      idx >= 0 && idx < nodes.size && nodes[idx] == node && (key == Dom::KEY_STRINGS[idx] || key == idx.to_s) ? idx : nil
    end

    def walk_and_score(root_idx)
      nodes = @stats.nodes
      chars_arr = @stats.chars_arr
      lchars_arr = @stats.lchars_arr
      classes_arr = @stats.classes_arr
      subtree_end = @stats.subtree_end
      names_arr = (@stats.names_arr ||= Array.new(nodes.size))
      ids_arr = (@stats.ids_arr ||= Array.new(nodes.size))
      removed_arr = @stats.removed_arr
      @sec_answers = Thread.current[Dom::SECONDARY]
      @raw_weight_class = {}.compare_by_identity
      raw_sec_class = {}.compare_by_identity
      tag_flags = TAG_FLAGS
      int_scores = @int_scores

      root_chars = chars_arr[root_idx]
      root_tchars = root_chars - lchars_arr[root_idx]
      sec_limit = root_tchars * 0.5
      root_name = (names_arr[root_idx] ||= @root.name)
      root_end = subtree_end[root_idx]

      anc_score = [nil]
      anc_idx = [root_idx]
      anc_end = [root_end]
      anc_name = [root_name]
      anc_flags = [tag_flags[root_name]]
      anc_brk = [false]
      anc_bchars = [0]
      anc_chars = [root_chars]
      anc_single_div = [nil]
      top = 0
      has_anchors = @has_anchors

      i = root_idx + 1
      while i <= root_end
        if removed_arr && removed_arr[i]
          i = subtree_end[i] + 1
          next
        end

        while i > anc_end[top]
          finish_ancestor(
            top, anc_idx, anc_name, anc_flags, anc_score, anc_brk, anc_bchars, anc_chars, anc_single_div,
            nodes, classes_arr, ids_arr, subtree_end, removed_arr, chars_arr
          )
          top -= 1
        end

        chars = chars_arr[i]
        se = subtree_end[i]
        name = names_arr[i] || (names_arr[i] = nodes[i].name)
        tfl = tag_flags[name]
        if (tfl & BLOCK_OR_BREAKER_MASK) != 0
          if (tfl & TF_BREAKER) != 0
            anc_brk[top] = true
            anc_bchars[top] += chars if (anc_flags[top] & TF_DIV) != 0
          elsif (anc_flags[top] & TF_DIV) != 0
            anc_bchars[top] += chars
          end
        end

        if chars < MIN_SCORED_CHARS
          if se > i && (tfl & TF_BREAKER) == 0 && !anc_brk[top]
            anc_brk[top] = true if contains_breaker?(i, se, names_arr, nodes, subtree_end, removed_arr, tag_flags)
          end
          i = se + 1
          next
        end

        if chars - lchars_arr[i] < sec_limit
          cl = classes_arr[i]
          sec = false
          if cl
            cached = raw_sec_class[cl]
            if cached.nil?
              cached = raw_sec_class[cl] =
                if !Patterns.might_be_secondary_raw?(cl)
                  false
                else
                  secondary_for_sig?(Dom.class_signature(cl))
                end
            end
            sec = cached
          end
          unless sec
            id = ids_arr[i]
            if id.nil?
              id = nodes[i]["id"]
              ids_arr[i] = id || false
            end
            if id && Patterns.might_be_secondary_raw?(id) &&
               (!has_anchors || !nodes[i].key?(Dom::ANCHOR))
              id_sig = Dom.signature_of(id)
              sec = !id_sig.empty? && secondary_for_sig?(id_sig)
            end
          end
          if sec
            if se > i && (tfl & TF_BREAKER) == 0 && !anc_brk[top]
              anc_brk[top] = true if contains_breaker?(i, se, names_arr, nodes, subtree_end, removed_arr, tag_flags)
            end
            i = se + 1
            next
          end
        end

        if se == i
          if (tfl & (TF_SCORED | TF_DIV)) != 0
            score_element(
              nodes[i], chars, (tfl & TF_P) != 0, top, anc_idx, anc_name, anc_flags, anc_score, anc_single_div,
              nodes, classes_arr, ids_arr, subtree_end, removed_arr, chars_arr
            )
          end
          i += 1
        else
          top += 1
          anc_idx[top] = i
          anc_end[top] = se
          anc_name[top] = name
          anc_flags[top] = tfl
          anc_score[top] = nil
          anc_brk[top] = false
          anc_bchars[top] = 0
          anc_chars[top] = chars
          anc_single_div[top] = nil
          i += 1
        end
      end

      while top > 0
        finish_ancestor(
          top, anc_idx, anc_name, anc_flags, anc_score, anc_brk, anc_bchars, anc_chars, anc_single_div,
          nodes, classes_arr, ids_arr, subtree_end, removed_arr, chars_arr
        )
        top -= 1
      end

      if (anc_flags[0] & TF_DIV) != 0 && anc_brk[0] && anc_chars[0] - anc_bchars[0] >= MIN_SCORED_CHARS
        score_phrasing_runs(@root, 0, -1, anc_idx, anc_name, anc_score, nodes, classes_arr, ids_arr)
      end
      root_sc = anc_score[0]
      int_scores[root_idx] = root_sc unless root_sc.nil?
    end

    def finish_ancestor(
      top, anc_idx, anc_name, anc_flags, anc_score, anc_brk, anc_bchars, anc_chars, anc_single_div,
      nodes, classes_arr, ids_arr, subtree_end, removed_arr, chars_arr
    )
      idx = anc_idx[top]
      tfl = anc_flags[top]
      has_brk = anc_brk[top]
      parent_top = top - 1
      anc_brk[parent_top] = true if has_brk

      chars = anc_chars[top]
      if (tfl & TF_DIV) != 0
        if !has_brk
          if chars >= MIN_SCORED_CHARS
            score_element(
              nodes[idx], chars, false, parent_top, anc_idx, anc_name, anc_flags, anc_score, anc_single_div,
              nodes, classes_arr, ids_arr, subtree_end, removed_arr, chars_arr
            )
          end
        elsif chars - anc_bchars[top] >= MIN_SCORED_CHARS
          score_phrasing_runs(nodes[idx], top, parent_top, anc_idx, anc_name, anc_score, nodes, classes_arr, ids_arr)
        end
      elsif (tfl & TF_SCORED) != 0
        score_element(
          nodes[idx], chars, (tfl & TF_P) != 0, parent_top, anc_idx, anc_name, anc_flags, anc_score, anc_single_div,
          nodes, classes_arr, ids_arr, subtree_end, removed_arr, chars_arr
        )
      end
      sc = anc_score[top]
      @int_scores[idx] = sc unless sc.nil?
    end

    def contains_breaker?(idx, se, names_arr, nodes, subtree_end, removed_arr, tag_flags = TAG_FLAGS)
      j = idx + 1
      while j <= se
        if removed_arr && removed_arr[j]
          j = subtree_end[j] + 1
          next
        end
        n = names_arr[j] || (names_arr[j] = nodes[j].name)
        return true if (tag_flags[n] & TF_BREAKER) != 0

        j += 1
      end
      false
    end

    def element_points(node, chars)
      raw = node.content
      if raw.ascii_only?
        bs = raw.bytesize
        return nil if bs < PARAGRAPH_MIN

        if !raw.include?("\v") && raw.getbyte(-1) != 0
          return 5 + raw.count(",") if chars >= 300

          if chars >= PARAGRAPH_MIN
            lo = chars / 100
            return 2 + raw.count(",") + lo if lo == bs / 100
          end
        end
        raw.tr!(Dom::ASCII_SPACES, " ")
        raw.squeeze!(" ")
        raw.strip!
        bs = raw.bytesize
        return nil if bs < PARAGRAPH_MIN

        2 + raw.count(",") + ((len = bs / 100) < 3 ? len : 3)
      else
        return nil if raw.length < PARAGRAPH_MIN
        if chars >= 300 && !Dom.has_rare_ws_inplace?(raw)
          return 5 + raw.count(COMMAS)
        end
        return 5 + raw.count(COMMAS) if chars >= 300 && Dom.squishes_longer?(raw, 299)

        if chars >= PARAGRAPH_MIN
          lo = chars / 100
          if lo == raw.length / 100 && !Dom.has_rare_ws_inplace?(raw)
            return 2 + raw.count(COMMAS) + lo
          end
        end

        text = Dom.squish!(raw)
        len = text.length
        return nil if len < PARAGRAPH_MIN

        2 + text.count(COMMAS) + ((l = len / 100) < 3 ? l : 3)
      end
    end

    def score_element(
      node, chars, is_p, parent_top, anc_idx, anc_name, anc_flags, anc_score, anc_single_div,
      nodes, classes_arr, ids_arr, subtree_end, removed_arr, chars_arr
    )
      points = element_points(node, chars)
      return unless points

      pidx = parent_top
      if is_p && pidx >= 0 && (anc_flags[pidx] & TF_DIV) != 0
        sd = anc_single_div[pidx]
        if sd.nil?
          aidx = anc_idx[pidx]
          pend = subtree_end[aidx]
          j = aidx + 1
          el_cnt = 0
          only_child = -1
          while j <= pend
            if removed_arr && removed_arr[j]
              j = subtree_end[j] + 1
              next
            end
            el_cnt += 1
            only_child = j
            break if el_cnt > 1

            j = subtree_end[j] + 1
          end
          sd = if el_cnt != 1 || chars_arr[aidx] != chars_arr[only_child]
                 false
               else
                 single_element_div?(nodes[aidx])
               end
          anc_single_div[pidx] = sd
        end
        pidx -= 1 if sd
      end
      add_score_points(points, pidx, anc_idx, anc_name, anc_score, nodes, classes_arr, ids_arr) if pidx >= 0
    end

    def score_phrasing_runs(div, div_slot, parent_top, anc_idx, anc_name, anc_score, nodes, classes_arr, ids_arr)
      buf = nil
      child = div.child
      while child
        type = child.type
        if type == ELEMENT_NODE
          cname = child.name
          if (TAG_FLAGS[cname] & BLOCK_OR_BREAKER_MASK) != 0
            if buf
              text = Dom.squish!(buf)
              if text.length >= PARAGRAPH_MIN
                add_score_div(text, div_slot, parent_top, anc_idx, anc_name, anc_score, nodes, classes_arr, ids_arr)
              end
              buf = nil
            end
          else
            content = child.content
            buf ? (buf << content) : (buf = content) unless content.empty?
          end
        elsif type == TEXT_NODE || type == CDATA_NODE
          content = child.content
          buf ? (buf << content) : (buf = content) unless content.empty?
        end
        child = child.next_sibling
      end
      return unless buf

      text = Dom.squish!(buf)
      return if text.length < PARAGRAPH_MIN

      add_score_div(text, div_slot, parent_top, anc_idx, anc_name, anc_score, nodes, classes_arr, ids_arr)
    end

    def initial_score(idx, name, nodes, classes_arr, ids_arr)
      cl = classes_arr[idx]
      id = ids_arr[idx]
      if id.nil?
        id = nodes[idx]["id"]
        ids_arr[idx] = id || false
      elsif id == false
        id = nil
      end
      total = 0
      if cl && !cl.empty?
        w = @raw_weight_class[cl]
        w = (@raw_weight_class[cl] = self.class.class_weight_values(cl, nil)) if w.nil?
        total += w
      end
      if id && !id.empty?
        total += self.class.class_weight_values(nil, id)
      end
      total +
        case name
        when "div" then 5
        when "pre", "td", "blockquote" then 3
        when "address", "ol", "ul", "dl", "dd", "dt", "li", "form" then -3
        when "h1", "h2", "h3", "h4", "h5", "h6", "th" then -5
        else 0
        end
    end

    def add_score_points(points, pidx, anc_idx, anc_name, anc_score, nodes, classes_arr, ids_arr)
      pts_f = points.to_f
      int_scores = @int_scores
      d = pidx
      level = 0
      while d >= 0 && level < 5
        cur = anc_score[d]
        if cur.nil?
          aidx = anc_idx[d]
          int_scores[aidx] = 0.0
          cur = initial_score(aidx, anc_name[d], nodes, classes_arr, ids_arr)
        end
        anc_score[d] = cur + pts_f / DIVIDERS[level]
        d -= 1
        level += 1
      end
    end

    def add_score_div(text, div_slot, parent_top, anc_idx, anc_name, anc_score, nodes, classes_arr, ids_arr)
      points = 2 + text.count(COMMAS) + ((len = text.length / 100) < 3 ? len : 3)
      pts_f = points.to_f
      int_scores = @int_scores
      cur = anc_score[div_slot]
      if cur.nil?
        didx = anc_idx[div_slot]
        int_scores[didx] = 0.0
        cur = initial_score(didx, "div", nodes, classes_arr, ids_arr)
      end
      anc_score[div_slot] = cur + pts_f
      d = parent_top
      level = 1
      while d >= 0 && level < 5
        cur = anc_score[d]
        if cur.nil?
          aidx = anc_idx[d]
          int_scores[aidx] = 0.0
          cur = initial_score(aidx, anc_name[d], nodes, classes_arr, ids_arr)
        end
        anc_score[d] = cur + pts_f / DIVIDERS[level]
        d -= 1
        level += 1
      end
    end

    def finalize
      chars_arr = @stats.chars_arr
      lchars_arr = @stats.lchars_arr
      nodes = @stats.nodes
      scores = @int_scores
      scores.each_key do |idx|
        total = chars_arr[idx]
        ld = total == 0 ? 0.0 : lchars_arr[idx].to_f / total
        scores[idx] *= 1 - ld
      end
      ranked_idxs = scores.keys.max_by(TOP_CANDIDATES) { |idx| scores[idx] }
      top_idx = climb(shared_ancestor(ranked_idxs) || ranked_idxs.first)
      core_idxs = merge_siblings(top_idx)
      node_idxs = with_sections(top_idx, core_idxs)
      core_nodes = core_idxs.map { |i| nodes[i] }
      all_nodes = node_idxs.equal?(core_idxs) ? core_nodes : node_idxs.map { |i| nodes[i] }
      Result.new(nodes[top_idx], all_nodes, scores[top_idx] || 0.0, core_nodes, node_idxs, core_idxs,
                 lead_ins(top_idx, node_idxs))
    end

    def shared_ancestor(ranked_idxs)
      scores = @int_scores
      top_score = scores[ranked_idxs.first]
      return if top_score <= 0

      peers = ranked_idxs.drop(1).select { |idx| scores[idx] / top_score >= 0.75 }
      return if peers.size < 3

      parent_idx = @stats.parent_idx
      outer_matched = @stats.outer_ancestor_matched_indices
      peer_ancs = peers.map do |idx|
        ancs = []
        p = parent_idx[idx]
        while p && p >= 0
          ancs << @stats.equiv_key(p)
          p = parent_idx[p]
        end
        ancs
      end
      climbable_ancestors(ranked_idxs.first).find do |aidx|
        akey = @stats.equiv_key(aidx)
        next true if akey == -1 || (outer_matched && outer_matched[aidx])
        peer_ancs.count { |ancs| ancs.include?(akey) } >= 3
      end
    end

    def climbable_ancestors(idx)
      parent_idx = @stats.parent_idx
      names_arr = @stats.names_arr
      nodes = @stats.nodes
      root_idx = @root_idx
      ancestors = []
      p = parent_idx[idx]
      while p && p >= 0
        nm = names_arr[p] || (names_arr[p] = nodes[p].name)
        break if nm == "body"

        ancestors << p
        return ancestors if p == root_idx

        p = parent_idx[p]
      end
      if p && p >= 0
        cur = p
        while cur && cur >= 0
          return ancestors if cur == root_idx

          cur = parent_idx[cur]
        end
      end
      []
    end

    def climb(top_idx)
      scores = @int_scores
      last = scores[top_idx] || 0.0
      threshold = last / 3
      climbable_ancestors(top_idx).each do |pidx|
        parent_score = scores[pidx]
        next unless parent_score
        break if parent_score < threshold

        return single_child_ancestor(pidx) if parent_score > last

        last = parent_score
      end
      single_child_ancestor(top_idx)
    end

    def single_child_ancestor(idx)
      nodes = @stats.nodes
      climbable_ancestors(idx).each do |pidx|
        first = nodes[pidx].first_element_child
        break unless first && first.next_element.nil?

        idx = pidx
      end
      idx
    end

    def element_children_idxs(pidx)
      se = @stats.subtree_end
      rem = @stats.removed_arr
      pend = se[pidx]
      children = []
      j = pidx + 1
      while j <= pend
        if rem && rem[j]
          j = se[j] + 1
          next
        end
        children << j
        j = se[j] + 1
      end
      children
    end

    def merge_siblings(top_idx)
      pidx = @stats.parent_idx[top_idx]
      return [top_idx] if top_idx == @root_idx || pidx.nil? || pidx < 0

      top_score = @int_scores[top_idx] || 0.0
      threshold = sibling_threshold(top_score)
      top_class = @stats.classes_arr[top_idx]
      top_class = nil if top_class && top_class.empty?
      found = []
      element_children_idxs(pidx).each do |sidx|
        if sidx == top_idx || related_sibling?(sidx, top_class, top_score, threshold)
          found << sidx
        end
      end
      found
    end

    def related_sibling?(sidx, top_class, top_score, threshold)
      same_class = top_class && @stats.classes_arr[sidx] == top_class
      sibling_score = @int_scores[sidx]
      return true if sibling_score && sibling_score + (same_class ? top_score * 0.2 : 0) >= threshold
      return false unless paragraph?(sidx)

      text = Dom.text(@stats.nodes[sidx])
      density = @stats.link_density_at(sidx)
      (text.length > 80 && density < 0.25) || (text.length.between?(1, 80) && density.zero? && text.match?(/\.( |\z)/))
    end

    def paragraph?(sidx)
      return @shared_para_keys[@stats.equiv_key(sidx)] ? true : false if @shared_para_keys
      names_arr = @stats.names_arr
      nodes = @stats.nodes
      nm = names_arr[sidx] || (names_arr[sidx] = nodes[sidx].name)
      return true if nm == "p"
      return false unless nm == "div"

      se = @stats.subtree_end[sidx]
      return true if se == sidx

      !contains_breaker?(sidx, se, names_arr, nodes, @stats.subtree_end, @stats.removed_arr)
    end

    def lead_ins(top_idx, node_idxs)
      pidx = @stats.parent_idx[top_idx]
      return nil if top_idx == @root_idx || pidx.nil? || pidx < 0

      found = nil
      taken = 0
      element_children_idxs(pidx).each do |sidx|
        break if sidx >= top_idx

        taken += 1 while taken < node_idxs.size && node_idxs[taken] < sidx
        next if node_idxs[taken] == sidx

        if lead_in?(sidx)
          (found ||= []) << sidx
        elsif found && headline_within?(sidx)
          found = nil
        end
      end
      found
    end

    def headline_within?(sidx)
      stats = @stats
      nodes = stats.nodes
      names_arr = stats.names_arr
      subtree_end = stats.subtree_end
      removed_arr = stats.removed_arr
      last = subtree_end[sidx]
      j = sidx
      while j <= last
        if removed_arr && removed_arr[j]
          j = subtree_end[j] + 1
          next
        end
        return true if (names_arr[j] || (names_arr[j] = nodes[j].name)) == "h1"

        j += 1
      end
      false
    end

    def lead_in?(sidx)
      stats = @stats
      chars_arr = stats.chars_arr
      chars = chars_arr[sidx] || 0
      return false if chars < LEAD_PARAGRAPH * LEAD_PARAGRAPHS || stats.link_density_at(sidx) >= SECTION_LINK_DENSITY

      nodes = stats.nodes
      node = nodes[sidx]
      names_arr = stats.names_arr
      return false unless LEAD_TAGS.include?(names_arr[sidx] || (names_arr[sidx] = node.name))
      return false if LEAD_LABELS.any? { |label| node.key?(label) }

      classes_arr = stats.classes_arr
      return false if Scorer.class_weight_values(classes_arr[sidx], Dom.name_id(node)).negative? || Dom.secondary?(node)
      return false if Dom.signature(node).match?(NOT_LEAD)

      subtree_end = stats.subtree_end
      removed_arr = stats.removed_arr
      parent_idx = stats.parent_idx
      together = 0
      run = 0
      holder = nil
      cleared = nil
      prose = 0
      last = subtree_end[sidx]
      j = sidx + 1
      while j <= last
        if removed_arr && removed_arr[j]
          j = subtree_end[j] + 1
          next
        end
        name = names_arr[j] || (names_arr[j] = nodes[j].name)
        if name == "p"
          held = chars_arr[j] || 0
          if held >= LEAD_PARAGRAPH
            if parent_idx[j] == holder
              run += 1
            else
              holder = parent_idx[j]
              return false if named_otherwise?(holder, sidx, (cleared ||= {}))

              run = 1
            end
            together = run if run > together
            prose += held
          end
          j = subtree_end[j] + 1
          next
        end
        return false if LEAD_HEADINGS.include?(name) && furniture_heading?(nodes[j])

        j += 1
      end
      together >= LEAD_PARAGRAPHS && prose >= chars * LEAD_SHARE
    end

    def named_otherwise?(holder, sidx, cleared)
      classes_arr = @stats.classes_arr
      parent_idx = @stats.parent_idx
      while holder && holder > sidx && !cleared[holder]
        classes = classes_arr[holder]
        return true if classes && !classes.empty? && not_lead_name?(classes)

        cleared[holder] = true
        holder = parent_idx[holder]
      end
      false
    end

    def not_lead_name?(classes)
      names = (@lead_names ||= {})
      answer = names[classes]
      return answer unless answer.nil?

      names[classes] = classes.downcase.match?(NOT_LEAD)
    end

    def furniture_heading?(heading)
      content = heading.content
      return false if content.bytesize > LEAD_HEADING * 4

      text = Dom.squish!(content)
      return true if text.match?(Patterns::NOISE_HEADING)

      text = text.downcase(:fold)
      text.match?(Patterns::CROSS_SELL_HEADING) || text.match?(Patterns::RECIRCULATION_HEADING)
    end

    def with_sections(top_idx, merged_idxs)
      pidx = @stats.parent_idx[top_idx]
      return merged_idxs if top_idx == @root_idx || pidx.nil? || pidx < 0

      threshold = sibling_threshold(@int_scores[top_idx] || 0.0)
      top_class = @stats.classes_arr[top_idx]
      top_class = nil if top_class && top_class.empty?
      siblings = element_children_idxs(pidx)
      sections = siblings.select { |sidx| !merged_idxs.include?(sidx) && section?(sidx, top_class, threshold) }
      if sections.sum { |sidx| @stats.text_chars_at(sidx) } < @stats.text_chars_at(top_idx) * SECTIONS_SHARE
        return merged_idxs
      end

      siblings.select { |sidx| merged_idxs.include?(sidx) || sections.include?(sidx) }
    end

    def section?(sidx, top_class, threshold)
      return false if @stats.link_density_at(sidx) >= SECTION_LINK_DENSITY

      (top_class && @stats.classes_arr[sidx] == top_class) || best_score_within(sidx) >= threshold
    end

    def best_score_within(sidx)
      best = -Float::INFINITY
      se = @stats.subtree_end[sidx]
      scores = @int_scores
      if scores.size < se - sidx + 1
        scores.each do |idx, value|
          best = value if idx >= sidx && idx <= se && value > best
        end
      else
        j = sidx
        while j <= se
          value = scores[j]
          best = value if value && value > best
          j += 1
        end
      end
      best
    end

    def secondary_for_sig?(sig)
      answers = @sec_answers
      return Patterns.secondary?(sig) unless answers

      cached = answers[sig]
      return cached unless cached.nil?

      answers[sig] = Patterns.secondary?(sig)
    end

    def single_element_div?(parent)
      first = parent.first_element_child
      return false unless first && first.next_element.nil?

      child = parent.child
      while child
        t = child.type
        if t == TEXT_NODE || t == CDATA_NODE
          content = child.content
          return false unless content.empty? || content.strip.empty?
        end
        child = child.next_sibling
      end
      true
    end

    def sibling_threshold(top_score)
      [10, top_score * 0.2].max
    end
  end
end
