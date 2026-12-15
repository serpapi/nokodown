# frozen_string_literal: true

module Nokodown
  # Decides what part of the cleaned page is the content.
  #
  # Pages with one dominant body of prose (articles, posts, documentation)
  # are narrowed to that body using Readability's scoring. Everything else
  # (home pages, listings, product pages, pricing tables) keeps the whole main
  # region, because there the content is spread across many small blocks and
  # picking a single winner would throw most of it away.
  class ContentLocator
    Selection = Struct.new(:nodes, :mode, :indices)

    MIN_ARTICLE_CHARS = 250

    # Share of the page's prose the article candidate must hold, by the page
    # type its metadata declares. A declared article only needs a real body.
    REQUIRED_SHARE = { article: 0.15, product: 0.9 }.freeze
    DEFAULT_SHARE = 0.7

    # Sibling sections extend an article whose top candidate holds the share.
    # When only they reach it, they must hold nearly the whole page: page mode
    # would keep every band, and article mode drops the bands they leave out.
    WHOLE_PAGE_SHARE = 0.9

    # Page types whose replies are content: forum threads and Q&A pages.
    DISCUSSIONS = %i[forum qa].freeze

    # Share of a forum page that one comment-named container, or a run of
    # same-named ones, must hold to be the thread itself.
    THREAD_SHARE = 0.25
    THREAD_RUN_SHARE = 0.5

    # stats: the counts of body as it is, if already made.
    def initialize(body, page_type: nil, stats: nil)
      @body = body
      @page_type = page_type
      @stats = stats
    end

    def call
      stats = @stats
      if stats.nil?
        stats = Stats.new(@body, assign_keys: true, indexed: true, overwrite_keys: true)
      elsif !stats.indexed?
        prev = stats
        stats = Stats.new(@body, indexed: true)
        stats.doc_numbered = prev.doc_numbered
        stats.streamed_placed = prev.streamed_placed
        stats.streamed_parents = prev.streamed_parents
        stats.unnumbered_nodes = prev.unnumbered_nodes
      end

      root, root_idx = main_region(stats)
      mark_thread(root_idx, stats) if @page_type == :forum
      result = Scorer.new(root, stats, root_idx: root_idx).call
      if @stats && !@stats.equal?(stats)
        @stats.doc_numbered = true if stats.doc_numbered
        @stats.unnumbered_nodes = stats.unnumbered_nodes
      end
      if result && article?(result, root_idx, stats)
        leads = result.lead_idxs
        return Selection.new(result.nodes, :article, result.node_idxs) unless leads

        idxs = (leads + result.node_idxs).sort
        return Selection.new(idxs.map { |idx| stats.nodes[idx] }, :article, idxs)
      end

      # A thread's posts score alike, so no candidate holds it, and the replies'
      # container alone would leave out the question. Cleaning the whole region
      # as an article still drops per-answer comments, badges and chrome.
      return Selection.new([root], :article, [root_idx]) if DISCUSSIONS.include?(@page_type)

      Selection.new([root], :page, [root_idx])
    end

    private

    def main_region(stats)
      candidates =
        if stats.fused?
          list = nil
          if (mains = stats.main_indices)
            mains.each { |idx| (list ||= []) << idx if stats.live_index?(idx) }
          end
          if (rmains = stats.role_main_indices)
            rmains.each { |idx| (list ||= []) << idx if stats.live_index?(idx) }
          end
          list
        else
          nodes = stats.nodes
          names = (stats.names_arr ||= Array.new(nodes.size))
          rem = stats.removed_arr
          se = stats.subtree_end
          list = nil
          i = 1
          len = nodes.size
          while i < len
            if rem && rem[i]
              i = se[i] + 1
              next
            end
            nm = names[i] || (names[i] = nodes[i].name)
            if nm == "main" || nodes[i]["role"] == "main"
              (list ||= []) << i
              i = se[i] + 1
              next
            end
            i += 1
          end
          list
        end
      return [@body, 0] unless candidates
      stats.doc_numbered = true
      return [@body, 0] if in_main_ancestor?(@body)

      candidates.uniq!
      candidates.sort!
      body_is_main = @body.name == "main" || @body["role"] == "main"
      return [@body, 0] if body_is_main

      if stats.streamed_placed
        css_mains = @body.css("main, [role=main]").reject { |n| in_main_ancestor?(n) }
        if css_mains.empty?
          return [@body, 0]
        end

        stats.ensure_all_keys! if stats.lazy_keys
        snodes = stats.nodes
        by_node = Dom::NodeMap.new
        candidates.each do |idx|
          by_node[snodes[idx]] = idx
        end
        ordered = css_mains.filter_map { |n| by_node[n] }
        best_idx = nil
        best_chars = -1.0
        ordered.each do |idx|
          tc = stats.text_chars_at(idx)
          if tc > best_chars
            best_chars = tc
            best_idx = idx
          end
        end
        return best_idx && best_chars >= stats.text_chars_at(0) * 0.4 ? [stats.nodes[best_idx], best_idx] : [@body, 0]
      end

      se = stats.subtree_end
      best_idx = nil
      best_chars = -1.0
      prev_end = -1
      candidates.each do |idx|
        next if idx <= prev_end

        prev_end = se[idx]
        tc = stats.text_chars_at(idx)
        if tc > best_chars
          best_chars = tc
          best_idx = idx
        end
      end
      if best_idx && best_chars >= stats.text_chars_at(0) * 0.4
        [stats.nodes[best_idx], best_idx]
      else
        [@body, 0]
      end
    end

    # The outermost <main> holding a fair share of the page, if any.
    def in_main_ancestor?(node)
      ancestor = node.parent
      while ancestor
        if ancestor.element? && (ancestor.name == "main" || ancestor["role"] == "main")
          return true
        end

        ancestor = ancestor.parent
      end
      false
    end

    def article?(result, root_idx, stats)
      required = REQUIRED_SHARE.fetch(@page_type, DEFAULT_SHARE)
      return true if holds_share?(result.core_idxs, root_idx, stats, required)
      return false if result.node_idxs.size == result.core_idxs.size

      holds_share?(result.node_idxs, root_idx, stats, [required, WHOLE_PAGE_SHARE].max)
    end

    def holds_share?(idxs, root_idx, stats, required)
      article_text = idxs.sum { |idx| stats.text_chars_at(idx) }
      return false if article_text < MIN_ARTICLE_CHARS

      root_text = stats.text_chars_at(root_idx)
      return true if root_text <= 0 || article_text / root_text >= required

      page_text = root_text - secondary_text(root_idx, idxs, stats)
      return true if page_text <= 0

      article_text / page_text >= required
    end

    def secondary_text(root_idx, article_idxs, stats)
      parent_idx = stats.parent_idx
      subtree_end = stats.subtree_end
      removed_arr = stats.removed_arr
      nodes = stats.nodes
      classes_arr = stats.classes_arr
      ids_arr = (stats.ids_arr ||= Array.new(nodes.size))
      chars_arr = stats.chars_arr
      lchars_arr = stats.lchars_arr
      has_anchors = stats.has_anchors
      scg = stats.shared_cb_group
      shared_winner = stats.shared_group_winner
      keyless = stats.keyless_idxs
      use_eq = !!(scg || keyless)

      article_set = {}
      anc_set = {}
      outer_matched = stats.outer_ancestor_matched_indices
      outer_has_nil = keyless && stats.outer_ancestor_has_unkeyed?
      article_idxs.each do |idx|
        if use_eq
          article_set[stats.equiv_key(idx)] = true
          anc_set[-1] = true if outer_has_nil
          p = parent_idx[idx]
          while p && p >= 0
            anc_set[stats.equiv_key(p)] = true
            p = parent_idx[p]
          end
        else
          article_set[idx] = true
          p = parent_idx[idx]
          while p && p >= root_idx
            break if anc_set[p]

            anc_set[p] = true
            p = parent_idx[p]
          end
        end
      end
      if outer_matched && !article_idxs.empty?
        outer_matched.each_key do |oi|
          anc_set[use_eq ? stats.equiv_key(oi) : oi] = true
        end
      end

      @sec_answers = Thread.current[Dom::SECONDARY]
      @raw_sec_class = {}.compare_by_identity
      total = 0.0
      sec_vals = stats.frag_anc ? [] : nil
      root_end = subtree_end[root_idx]
      thread_arr = stats.thread_arr
      i = root_idx + 1
      while i <= root_end
        if removed_arr && removed_arr[i]
          i = subtree_end[i] + 1
          next
        end
        eq_i = use_eq ? stats.equiv_key(i) : i
        if article_set[eq_i]
          i = subtree_end[i] + 1
          next
        end
        is_anc = anc_set[eq_i]
        node = nodes[i]
        if thread_arr.nil? ? Dom.thread?(node) : (thread_arr && thread_arr[i])
          i = subtree_end[i] + 1
          next
        end
        if !is_anc && secondary_cached?(node, i, classes_arr, ids_arr, has_anchors)
          ei = scg && (gid = scg[i]) ? shared_winner[gid] : i
          val = (chars_arr[ei] - lchars_arr[ei]).to_f
          if sec_vals
            sec_vals << val
          else
            total += val
          end
          i = subtree_end[i] + 1
          next
        end
        unless is_anc
          if !scg && chars_arr[i] - lchars_arr[i] <= 0
            i = subtree_end[i] + 1
            next
          end
        end
        i += 1
      end
      if sec_vals
        sec_vals.reverse_each { |v| total += v }
      end
      total
    end

    def secondary_cached?(node, idx, classes_arr, ids_arr, has_anchors)
      cl = classes_arr[idx]
      id = ids_arr[idx]
      if id.nil?
        id = node["id"]
        ids_arr[idx] = id || false
      elsif id == false
        id = nil
      end
      return false if cl.nil? && id.nil?

      name_id = id && (!has_anchors || !node.key?(Dom::ANCHOR)) ? id : nil
      if name_id.nil?
        return false if cl.nil?

        cached = @raw_sec_class[cl]
        return cached unless cached.nil?

        sig = Dom.class_signature(cl)
        @raw_sec_class[cl] = secondary_for_sig?(sig)
      else
        secondary_for_sig?(Dom.signature_for(cl, name_id))
      end
    end

    def secondary_for_sig?(sig)
      answers = @sec_answers
      return Patterns.secondary?(sig) unless answers

      cached = answers[sig]
      return cached unless cached.nil?

      answers[sig] = Patterns.secondary?(sig)
    end

    # A forum's replies sit in containers named like a comment section: one
    # holding a fair share of the page, or a run of them, one per post. Not on
    # Q&A pages, where the comments under a short question pass the share.
    def mark_thread(root_idx, stats)
      nodes = stats.nodes
      names_arr = (stats.names_arr ||= Array.new(nodes.size))
      classes_arr = stats.classes_arr
      ids_arr = (stats.ids_arr ||= Array.new(nodes.size))
      chars_arr = stats.chars_arr
      lchars_arr = stats.lchars_arr
      subtree_end = stats.subtree_end
      parent_idx = stats.parent_idx
      removed_arr = stats.removed_arr
      has_anchors = stats.has_anchors != false
      scg = stats.shared_cb_group
      shared_winner = stats.shared_group_winner
      eroot = scg && (gid = scg[root_idx]) ? shared_winner[gid] : root_idx
      total = (chars_arr[eroot] - lchars_arr[eroot]).to_f

      @sec_answers = Thread.current[Dom::SECONDARY]
      @raw_sec_class = {}.compare_by_identity
      regions = []
      if stats.shared_groups || stats.has_keyless
        # Match main's right-to-left LIFO traversal order so shared-attribute
        # writes happen in the exact same sequence across formatting copies.
        stack = []
        push_live_children(root_idx, subtree_end, removed_arr, stack)
        until stack.empty?
          idx = stack.pop
          if secondary_cached?(nodes[idx], idx, classes_arr, ids_arr, has_anchors)
            regions << idx
          else
            push_live_children(idx, subtree_end, removed_arr, stack)
          end
        end
      else
        root_end = subtree_end[root_idx]
        i = root_idx + 1
        while i <= root_end
          if removed_arr && removed_arr[i]
            i = subtree_end[i] + 1
            next
          end
          if secondary_cached?(nodes[i], i, classes_arr, ids_arr, has_anchors)
            regions << i
            i = subtree_end[i] + 1
            next
          end
          i += 1
        end
        regions.reverse!
      end

      if regions.empty?
        return
      end

      share_limit = total * THREAD_SHARE
      run_limit = total * THREAD_RUN_SHARE
      thread_idxs = []
      by_sig = {}
      by_par = {}
      regions.each do |idx|
        ei = scg && (gid = scg[idx]) ? shared_winner[gid] : idx
        tc = (chars_arr[ei] - lchars_arr[ei]).to_f
        thread_idxs << idx if tc >= share_limit
        nm = names_arr[idx] || (names_arr[idx] = nodes[idx].name)
        cl = classes_arr[idx]
        id = ids_arr[idx]
        id = nil if id == false
        name_id = id && (!has_anchors || !nodes[idx].key?(Dom::ANCHOR)) ? id : nil
        sig = cl.nil? && name_id.nil? ? "" : Dom.signature_for(cl, name_id)
        sk = "#{nm} #{sig.delete("0-9")}"
        (by_sig[sk] ||= []) << idx
        pidx = parent_idx[idx]
        pkey = stats.equiv_key(pidx)
        pk = "#{nm} #{pkey == -1 ? nil : pkey}"
        (by_par[pk] ||= []) << idx
      end

      by_sig.each_value do |run|
        sum = run.sum do |idx|
          ei = scg && (gid = scg[idx]) ? shared_winner[gid] : idx
          (chars_arr[ei] - lchars_arr[ei]).to_f
        end
        thread_idxs.concat(run) if sum >= run_limit
      end
      by_par.each_value do |run|
        sum = run.sum do |idx|
          ei = scg && (gid = scg[idx]) ? shared_winner[gid] : idx
          (chars_arr[ei] - lchars_arr[ei]).to_f
        end
        thread_idxs.concat(run) if sum >= run_limit
      end

      if thread_idxs.empty?
        return
      end

      thread_attr = Dom::THREAD
      lazy = stats.lazy_keys
      if stats.shared_groups || stats.has_keyless
        stats.ensure_all_keys! if stats.lazy_keys
        thread_idxs.each do |idx|
          se = subtree_end[idx]
          j = idx
          while j <= se
            if removed_arr && removed_arr[j]
              j = subtree_end[j] + 1
              next
            end
            stats.write_attr_indexed(j, thread_attr, "1")
            j += 1
          end
        end
      else
        formatting = Dom::FORMATTING
        thread_arr = Array.new(nodes.size)
        thread_idxs.each do |idx|
          next if thread_arr[idx]

          se = subtree_end[idx]
          j = idx
          while j <= se
            if removed_arr && removed_arr[j]
              j = subtree_end[j] + 1
              next
            end
            unless thread_arr[j]
              thread_arr[j] = true
              nm = names_arr[j] || (names_arr[j] = nodes[j].name)
              if !lazy && formatting.include?(nm)
                stats.write_attr_indexed(j, thread_attr, "1")
              else
                nodes[j][thread_attr] = "1"
              end
            end
            j += 1
          end
        end
      end
      stats.forget_keyless
    end

    def push_live_children(pidx, subtree_end, removed_arr, stack)
      pend = subtree_end[pidx]
      c = pidx + 1
      while c <= pend
        stack << c unless removed_arr && removed_arr[c]
        c = subtree_end[c] + 1
      end
    end
  end
end
