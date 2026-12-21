# frozen_string_literal: true

module Nokodown
  class Extractor
    TITLE_SIMILARITY = 0.75
    OPENING_PROSE = 150
    MIN_ARTICLE_LENGTH = 500
    CONDITIONAL_SHARE = 0.5
    REMOVED_LINK_SHARE = 0.5
    TITLE_BLOCKS = 3
    MIN_BUDGET = 1000
    # A paragraph that long makes the excerpt when the page gives none.
    EXCERPT_MIN = 80

    def initialize(html, url: nil, main_content: true, title: true, images: true, links: true, max_length: nil)
      @html = html
      @url = url
      @main_content = main_content
      @title = title
      @images = images
      @links = links
      @max_length = max_length
      return if max_length.nil? || (max_length.is_a?(Integer) && !max_length.negative?)

      raise ArgumentError, "max_length must be nil or a non-negative Integer, not #{max_length.inspect}"
    end

    def call
      html = Charset.prepare_utf8(@html.to_s)
      return result([], {}, :none) if html.nil?

      Dom.caching_signatures { extract(html) }
    end

    private

    def extract(html)
      doc = Nokolexbor::HTML(html)
      meta_reader = Metadata.new(doc, @url, prescan_body: @main_content)
      metadata = meta_reader.to_h
      urls = UrlResolver.new(@url, meta_reader.base_href)
      body = meta_reader.body_node
      return result([], metadata, :none) if body.nil?

      product_page = @main_content && meta_reader.product_page?(metadata[:page_type])
      defer_keys = @main_content
      if defer_keys
        fused_pre = Preprocessor.new(
          body, full: false, assign_keys: false, mark_anchors: false,
          article_body_nodes: meta_reader.article_body_nodes,
          body_h1s: meta_reader.body_h1s,
          prescan: meta_reader.prescan_ready ? meta_reader : nil
        )
        fused_pre.call_before_hidden
      else
        Preprocessor.new(body, full: true, assign_keys: true, mark_anchors: true).call
        fused_pre = nil
      end
      nodes, mode, unique_keys, indexed_stats, root_indices = select_content(
        body, metadata[:page_type], product_page, urls,
        defer_keys: defer_keys, fused_pre: fused_pre,
        doc_numbered: meta_reader.doc_numbered || (metadata[:page_type].nil? && product_page),
        has_chrome_itemtype: meta_reader.has_chrome_itemtype || (fused_pre && fused_pre.may_have_chrome_itemtype),
        site: (@title && metadata[:title] && metadata[:site].name?(metadata[:title])) ? metadata[:site] : nil
      )
      mut = if mode == :full
              ProtectedEmails.reveal(nodes)
            else
              ProtectedEmails.reveal_and_remove_furniture(nodes, has_likes: true)
            end
      if indexed_stats && mut
        indexed_stats.ensure_all_keys!
        indexed_stats.release_index!
        indexed_stats = nil
        root_indices = nil
      end
      if fused_pre && mode != :full
        clean_deferred_images(fused_pre, nodes, indexed_stats, root_indices)
      end
      blocks = content(
        nodes, mode, urls, metadata,
        unique_keys: unique_keys, stats: indexed_stats, root_indices: root_indices
      )
      indexed_stats&.release_index!
      result(blocks, metadata, mode)
    end

    # Restores lazy sources and cleans alt attributes for surviving images that
    # the fused walk deferred; images inside <picture> were cleaned beforehand.
    def clean_deferred_images(pre, nodes, stats, root_indices)
      unless stats && stats.indexed?
        nodes.each { |node| clean_deferred_images_dom(pre, node) }
        return
      end

      img_idxs = stats.img_indices
      return if img_idxs.nil? || img_idxs.empty?

      f_nodes = stats.nodes
      f_names = stats.names_arr
      f_classes = stats.classes_arr
      f_sub_end = stats.subtree_end
      f_parent = stats.parent_idx
      f_rem = stats.removed_arr
      has_pic = stats.has_picture
      nodes.each_with_index do |node, root_pos|
        root_idx = root_indices && root_indices[root_pos]
        root_idx = Dom.key(node)&.to_i unless root_idx && root_idx >= 0 && f_nodes[root_idx] == node
        unless root_idx && root_idx >= 0 && f_nodes[root_idx] == node
          clean_deferred_images_dom(pre, node)
          next
        end
        next if has_pic && ancestor_named_at?(f_parent[root_idx], "picture", f_parent, f_names)

        pos = img_idxs.bsearch_index { |idx| idx >= root_idx }
        next unless pos

        root_end = f_sub_end[root_idx]
        while pos < img_idxs.size && (img_idx = img_idxs[pos]) <= root_end
          if live_unpictured_img?(img_idx, root_idx, f_parent, f_names, f_rem, has_pic)
            pre.restore_and_clean_image(f_nodes[img_idx], f_classes[img_idx])
          end
          pos += 1
        end
      end
    end

    def ancestor_named_at?(idx, tag, parent_idx, names_arr)
      while idx > 0
        return true if names_arr[idx] == tag

        idx = parent_idx[idx]
      end
      false
    end

    def live_unpictured_img?(img_idx, root_idx, parent_idx, names_arr, removed_arr, has_pic)
      return true unless removed_arr || has_pic

      cur = img_idx
      while cur >= root_idx
        return false if (removed_arr && removed_arr[cur]) || (has_pic && names_arr[cur] == "picture")
        break if cur == root_idx

        cur = parent_idx[cur]
      end
      true
    end

    def clean_deferred_images_dom(pre, node)
      imgs = node.name == "img" ? [node] : node.css_impl("img").to_a
      imgs.each do |img|
        pre.restore_and_clean_image(img) unless Dom.ancestors_named(img, "picture").any?
      end
    end

    # With max_length, rendering stops after about twice that much. When that
    # settles the result it is kept; otherwise the whole content is rendered,
    # so a page costs at most one short render and a whole one.
    def content(nodes, mode, urls, metadata, unique_keys: false, stats: nil, root_indices: nil)
      redundant = redundant_images(nodes, mode, urls, stats: stats, root_indices: root_indices)
      budget = @max_length && [@max_length * 2, MIN_BUDGET].max
      blocks, settled = render(nodes, mode, urls, redundant, metadata, budget,
                               unique_keys: unique_keys, stats: stats, root_indices: root_indices)
      settled ? blocks : render(nodes, mode, urls, redundant, metadata, nil,
                                unique_keys: unique_keys, stats: stats, root_indices: root_indices).first
    end

    # The blocks, and whether they settle the result: either all of the
    # content was rendered, or the whole content gives the same first
    # max_length characters, title and excerpt. Cleanup keeps only blocks
    # that start the whole content's when content was left out.
    def render(nodes, mode, urls, redundant, metadata, budget, unique_keys: false, stats: nil, root_indices: nil)
      renderer = Markdown::Renderer.new(
        urls, images: @images, links: @links, redundant_images: redundant,
        budget: budget, unique_keys: unique_keys, stats: stats
      )
      rendered = renderer.render(nodes, root_indices: root_indices)
      more = renderer.cut?
      blocks = Markdown::Cleanup.call(rendered, renderer.rendered_images, full: mode == :full, more: more)
      h1 = blocks.any? { |block| block.kind == :heading && block.level == 1 }
      opening = blocks.size >= TITLE_BLOCKS || blocks.any? { |block| block.kind == :heading }
      blocks = with_title(blocks, metadata) if @title
      [blocks, !more || settled?(blocks, h1, opening, renderer.rendered_images, nodes, metadata)]
    end

    # An image whose copies so far are all redundant can still have one that
    # is not; a page title depends on the first H1, which must be among the
    # blocks or nowhere, and a site-name title on the opening blocks; the
    # excerpt, when the page gives none, on the first long paragraph.
    def settled?(blocks, h1, opening, images, nodes, metadata)
      return false if images.each_value.any?(&:redundant)
      return false if @title && !h1 && metadata[:title] && nodes.any? { |node| node.name == "h1" || node.at_css("h1") }
      return false if @title && !opening && metadata[:title] && metadata[:site].name?(metadata[:title])
      return false if metadata[:excerpt].nil? && blocks.none? { |block| long_paragraph?(block) }

      blocks.sum { |block| block.text.length + 2 } - 2 >= @max_length
    end

    def long_paragraph?(block)
      block.kind == :paragraph && Markdown::Text.plain(block.text).length >= EXCERPT_MIN
    end

    # Converting the whole page keeps every visible image.
    def redundant_images(nodes, mode, urls, stats: nil, root_indices: nil)
      return {} if mode == :full || !@images

      Markdown::RedundantImages.new(nodes, mode, urls, stats: stats, root_indices: root_indices).call
    end

    def select_content(body, page_type, product_page, urls,
                       defer_keys: false, fused_pre: nil, doc_numbered: false,
                       has_chrome_itemtype: true, site: nil)
      return [[body], :full, false, nil, nil] unless @main_content

      # ContentLocator reuses the counts Boilerplate kept, unless the page
      # changed after it, and Teasers unless attribution changes it.
      if defer_keys
        pre_stats = Stats.new(
          body,
          collect_classes: true, assign_keys: true, indexed: true,
          has_template: false, preprocessor: fused_pre,
          lazy_keys: true
        )
        pre_stats.doc_numbered = true if doc_numbered
        if pre_stats.indexed?
          pre_stats.ensure_all_keys! if pre_stats.shared_keys && pre_stats.lazy_keys
          if pre_stats.has_anchors.nil?
            if pre_stats.fused?
              HeadingAnchors.mark_indexed(body, pre_stats)
            else
              HeadingAnchors.mark(body)
            end
          end
          pre_stats.has_anchors = true
        else
          HeadingAnchors.mark(body)
        end
      end
      attribution = PostAttribution.new(body, stats: pre_stats).call if ContentLocator::DISCUSSIONS.include?(page_type)
      bp = Boilerplate.new(body, stats: pre_stats, has_chrome_itemtype: has_chrome_itemtype).call
      stats = bp.stats
      if product_page
        pr_stats = stats
        if pr_stats.nil?
          pr_stats = Stats.new(body)
          pr_stats.doc_numbered = bp.doc_numbered
          pr_stats.streamed_placed = bp.streamed_placed
          pr_stats.streamed_parents = bp.streamed_parents
          pr_stats.unnumbered_nodes = bp.unnumbered_nodes
        end
        ProductReviews.new(body, stats: pr_stats).call
        stats = pr_stats if stats.nil?
      end
      if stats.nil?
        stats = Stats.new(body)
        stats.doc_numbered = bp.doc_numbered
        stats.streamed_placed = bp.streamed_placed
        stats.streamed_parents = bp.streamed_parents
        stats.unnumbered_nodes = bp.unnumbered_nodes
      end
      selection = ContentLocator.new(body, page_type: page_type, stats: stats).call
      sel_indices = selection.indices
      if attribution
        indexed_before_write = stats.indexed?
        wrote = attribution.write(selection.nodes, assign_keys: !indexed_before_write)
        if wrote && indexed_before_write
          has_template = stats.has_template
          doc_numbered = stats.doc_numbered
          streamed_placed = stats.streamed_placed
          streamed_parents = stats.streamed_parents
          stats.ensure_all_keys! if stats.shared_keys
          stats.release_index!
          stats = Stats.new(
            body,
            assign_keys: true, indexed: true,
            has_template: has_template, overwrite_keys: true
          )
          stats.doc_numbered = doc_numbered
          stats.has_anchors = true
          stats.streamed_placed = streamed_placed
          stats.streamed_parents = streamed_parents
          stats.unnumbered_nodes = true
          sel_indices = nil
          if stats.indexed?
            snodes = stats.nodes
            unless selection.nodes.all? { |n| (k = Dom.key(n)) && (ki = k.to_i) >= 0 && snodes[ki] == n }
              stats.release_index!
              detached_selection = true
            end
          end
        elsif wrote
          stats.unnumbered_nodes = true
        end
      end
      # On a forum thread, the forum's other threads ("Similar threads").
      teasers = Teasers.new(body, @url, urls, attribution ? nil : stats) if page_type == :forum
      teasers = nil if teasers && !teasers.possible?(selection.nodes)
      unique_keys = !detached_selection && !stats.shared_keys && !stats.has_keyless
      pruner_stats = stats.indexed? ? stats : nil
      doc_meta_stats = stats
      pruning_type = product_page ? :product : page_type
      stats.ensure_all_keys! if (pruner_stats.nil? || teasers || !unique_keys) && stats.respond_to?(:ensure_all_keys!)
      if selection.mode == :article
        lead_idx = nil
        if @title && pruner_stats && sel_indices && unique_keys && !pruner_stats.outer_ancestor_keys
          lead, lead_idx = title_lead_indexed(selection.nodes, sel_indices, pruner_stats)
        else
          lead = @title ? title_lead(selection.nodes) : []
        end
        article, kept_stats = cleaned_article(
          selection.nodes, pruning_type, urls, teasers,
          unique_keys: unique_keys, stats: pruner_stats, has_thread: true,
          root_indices: sel_indices,
          doc_numbered: doc_meta_stats.doc_numbered,
          streamed_placed: doc_meta_stats.streamed_placed,
          streamed_parents: doc_meta_stats.streamed_parents,
          unnumbered_nodes: doc_meta_stats.unnumbered_nodes,
          site: site
        )
        out_indices = nil
        if kept_stats && sel_indices
          if lead.empty?
            out_indices = sel_indices
          elsif lead_idx
            out_indices = [lead_idx] + sel_indices
          else
            kept_stats.ensure_all_keys!
          end
        end
        if stats.indexed? && kept_stats.nil?
          stats.ensure_all_keys!
          stats.release_index!
        end
        return [lead + article, :article, unique_keys, kept_stats, out_indices]
      end

      found = teasers_in(teasers, selection.nodes)
      pruner = Pruner.new(selection.nodes, :page, urls: urls, unique_keys: unique_keys,
                          stats: pruner_stats, has_thread: true, page_type: pruning_type,
                          root_indices: pruner_stats ? sel_indices : nil,
                          doc_numbered: doc_meta_stats.doc_numbered,
                          streamed_placed: doc_meta_stats.streamed_placed,
                          streamed_parents: doc_meta_stats.streamed_parents,
                          unnumbered_nodes: doc_meta_stats.unnumbered_nodes).call
      kept_stats = pruner_stats && pruner_stats.indexed? && !pruner.index_dirty ? pruner_stats : nil
      if stats.indexed? && kept_stats.nil?
        stats.ensure_all_keys!
        stats.release_index!
      end
      [Teasers.strip(selection.nodes, found), :page, unique_keys, kept_stats, kept_stats ? sel_indices : nil]
    end

    # nodes: where teasers are looked for, before they are cleaned in place;
    # kept: what they are dropped from.
    def teasers_in(teasers, nodes, kept = nodes)
      teasers ? teasers.call(nodes, kept) : {}
    end

    # An article body chosen inside <main> can leave out the headline above
    # it; the page's H1, when it comes before the body there, opens the
    # content again, as the title would. A deck or subtitle below it stays
    # out: the article references of the benchmarks leave it out too.
    def title_lead(nodes)
      first = nodes.first
      return [] if first.nil? || nodes.any? { |node| node.name == "h1" || node.at_css("h1") }

      path = [first, *first.ancestors.select(&:element?)]
      main = path.drop(1).find { |node| node.name == "main" || node["role"] == "main" }
      h1 = main&.at_css("h1")
      return [] if h1.nil? || Dom.text(h1).empty?

      before?(h1, main, path.map { |node| Dom.key(node) }.to_set) ? [h1] : []
    end

    def title_lead_indexed(nodes, sel_indices, stats)
      first_idx = sel_indices.first
      return [[], nil] if first_idx.nil?

      names_arr = stats.names_arr
      subtree_end = stats.subtree_end
      h_idxs = stats.heading_indices
      hlen = h_idxs ? h_idxs.size : 0
      sel_indices.each do |si|
        return [[], nil] if names_arr[si] == "h1"

        se = subtree_end[si]
        if h_idxs
          pos = h_idxs.bsearch_index { |hi| hi > si }
          next unless pos

          while pos < hlen
            hi = h_idxs[pos]
            break if hi > se

            return [[], nil] if names_arr[hi] == "h1" && stats.live_index?(hi)

            pos += 1
          end
        else
          return [title_lead(nodes), nil]
        end
      end

      parent_idx = stats.parent_idx
      f_nodes = stats.nodes
      main_idx = nil
      p = parent_idx[first_idx]
      while p && p > 0
        if names_arr[p] == "main" || f_nodes[p]["role"] == "main"
          main_idx = p
          break
        end
        p = parent_idx[p]
      end
      return [[], nil] unless main_idx

      pos = h_idxs.bsearch_index { |hi| hi > main_idx }
      return [[], nil] unless pos

      while pos < hlen
        hi = h_idxs[pos]
        break if hi >= first_idx
        pos += 1
        next unless names_arr[hi] == "h1" && stats.live_index?(hi)

        h1 = f_nodes[hi]
        return [[], nil] if Dom.text(h1).empty?

        return [[], nil] if subtree_end[hi] >= first_idx

        return [[h1], hi]
      end
      [[], nil]
    end

    # Whether the body follows the headline inside <main>.
    def before?(h1, main, path_keys)
      current = h1
      until current == main
        sibling = current
        while (sibling = sibling.next_element)
          return true if path_keys.include?(Dom.key(sibling))
        end
        current = current.parent
      end
      false
    end

    # Like Readability, fall back to lighter cleaning when conditional cleaning
    # throws away most of what it sees; markup made of many small linky blocks
    # (React apps, card grids) trips it, and a short intro would otherwise pass
    # for the article. When almost nothing is left at all, the content is
    # pruned like a page. Cleaning runs on a copy so it can be undone.
    # Teasers are looked for in the content before it is cleaned in place,
    # or once a cleaned copy is kept, in what it still holds.
    def cleaned_article(nodes, page_type, urls, teasers = nil, unique_keys: false, stats: nil, has_thread: true,
                        root_indices: nil, doc_numbered: false, streamed_placed: false, streamed_parents: nil,
                        unnumbered_nodes: false, site: nil)
      if stats
        return cleaned_article_in_place(
          nodes, page_type, urls, teasers,
          unique_keys: unique_keys, stats: stats, has_thread: has_thread, root_indices: root_indices,
          site: site
        )
      end

      copies = nodes.map(&:dup)
      pruner = Pruner.new(
        copies, :article, unique_keys: unique_keys,
        doc_numbered: doc_numbered, streamed_placed: streamed_placed, streamed_parents: nil,
        unnumbered_nodes: unnumbered_nodes, page_type: page_type
      ).call
      if almost_nothing_kept?(copies, pruner.initial_text_length)
        found = teasers_in(teasers, nodes)
        Pruner.new(
          nodes, :page, urls: urls, unique_keys: unique_keys,
          doc_numbered: doc_numbered, streamed_placed: streamed_placed, streamed_parents: streamed_parents,
          unnumbered_nodes: unnumbered_nodes, page_type: page_type
        ).call
        return [Teasers.strip(nodes, found), nil]
      end
      if keep_conditional_cleaning?(pruner, page_type)
        return [Teasers.strip(copies, teasers_in(teasers, nodes, copies)), nil]
      end

      found = teasers_in(teasers, nodes)
      Pruner.new(
        nodes, :article, conditional: false, urls: urls, unique_keys: unique_keys,
        doc_numbered: doc_numbered, streamed_placed: streamed_placed, streamed_parents: streamed_parents,
        unnumbered_nodes: unnumbered_nodes, page_type: page_type
      ).call
      [Teasers.strip(nodes, found), nil]
    end

    # Unlinks the selected roots while Pruner cleans in place so removals stay
    # detached like a copy and can be undone if fallback cleaning is needed.
    def cleaned_article_in_place(nodes, page_type, urls, teasers, unique_keys:, stats:, has_thread:, root_indices:, site: nil)
      pre_prune_headings = site&.read_heading_words
      saved = nodes.map { |node| [node.parent, node.next_sibling] }
      nodes.each(&:unlink)
      pruner = Pruner.new(
        nodes, :article, unique_keys: unique_keys, stats: stats,
        has_thread: has_thread, record_undo: true, min_conditional_share: CONDITIONAL_SHARE,
        root_indices: root_indices, page_type: page_type
      ).call
      if !pruner.any_removed
        unless teasers
          site.cache_heading_words(pre_prune_headings) if pre_prune_headings
          return [nodes, pruner.index_dirty ? nil : stats]
        end

        reattach_backups(nodes, saved)
        found = teasers_in(teasers, nodes, nodes)
        nodes.each(&:unlink)
        site.cache_heading_words(pre_prune_headings) if pre_prune_headings
        return [Teasers.strip(nodes, found), found.empty? && !pruner.index_dirty ? stats : nil]
      end

      initial = pruner.initial_text_length
      min_needed = [MIN_ARTICLE_LENGTH, (initial * 0.25).ceil].min
      fallback_mode =
        if !pruner.kept_at_least?(min_needed) && almost_nothing_kept?(nodes, initial)
          :page
        elsif !keep_conditional_cleaning?(pruner, page_type)
          :article
        end
      unless fallback_mode
        unless teasers
          site.cache_heading_words(pre_prune_headings) if pre_prune_headings
          return [nodes, pruner.index_dirty ? nil : stats]
        end

        copies = nodes.map(&:dup)
        stats.undo_pruned!(pruner.undo_log, pruner.saved_counts)
        reattach_backups(nodes, saved)
        return [Teasers.strip(copies, teasers_in(teasers, nodes, copies)), nil]
      end

      stats.undo_pruned!(pruner.undo_log, pruner.saved_counts)
      reattach_backups(nodes, saved)
      found = teasers_in(teasers, nodes)
      pr2 = Pruner.new(
        nodes, fallback_mode, conditional: fallback_mode == :page, urls: urls,
        unique_keys: unique_keys, stats: stats, has_thread: has_thread, root_indices: root_indices,
        page_type: page_type
      ).call
      [teasers ? Teasers.strip(nodes, found) : nodes, found.empty? && !pr2.index_dirty ? stats : nil]
    end

    def reattach_backups(backups, saved)
      i = backups.size - 1
      while i >= 0
        parent, next_s = saved[i]
        if parent
          if next_s && next_s.parent == parent
            next_s.add_previous_sibling(backups[i])
          elsif i + 1 < backups.size && backups[i + 1].parent == parent
            backups[i + 1].add_previous_sibling(backups[i])
          else
            parent.add_child(backups[i])
          end
        end
        i -= 1
      end
    end

    # When what conditional cleaning removed from a declared article is mostly
    # links, it was a grid of teasers for other stories, not the article. On
    # listings and hubs the same teasers are the content.
    def keep_conditional_cleaning?(pruner, page_type)
      return true if pruner.conditional_share_at_least?(CONDITIONAL_SHARE)
      return true if pruner.conditional_share >= CONDITIONAL_SHARE
      return false unless page_type == :article || pruner.conditional_share_without_cut >= CONDITIONAL_SHARE

      pruner.removed_link_share > REMOVED_LINK_SHARE
    end

    def almost_nothing_kept?(copies, initial_length)
      kept = copies.sum { |node| Dom.text(node).length }
      kept < MIN_ARTICLE_LENGTH && kept < initial_length * 0.25
    end

    # One H1 at the top: the page's own if the content opens with one,
    # otherwise the metadata title, replacing a near-duplicate heading or
    # unlinked line right below it.
    # Nothing found stays empty, so a script-rendered shell or a bot wall does
    # not pass for a page; Result#title still has the title.
    def with_title(blocks, metadata)
      title = metadata[:title]
      return blocks if blocks.empty?

      first_h1 = blocks.find { |block| block.kind == :heading && block.level == 1 }
      return demote_h1s(blocks, first_h1) if first_h1 && (title.nil? || page_heading?(blocks, first_h1, title))
      return blocks if title.nil?
      return blocks if metadata[:site].name?(title) && !metadata[:site].heading?(title) && blocks.first(TITLE_BLOCKS).any? { |block| block.kind == :heading }

      duplicate = blocks.first(TITLE_BLOCKS).find { |block| repeats_title?(block, title) }
      rest = demote_h1s(blocks.reject { |block| block.equal?(duplicate) }, nil)
      [Markdown::Block.new(:heading, "# #{Markdown::Text.escape(title)}", 1)] + rest
    end

    def repeats_title?(block, title)
      return Dom.similarity(title, Markdown::Cleanup.heading_text(block)) > TITLE_SIMILARITY if block.kind == :heading

      block.kind == :paragraph && !block.text.include?("](") && Markdown::Text.plain(block.text) == title
    end

    # When the page's title block is left out of the content, the first H1
    # left can be a section heading below the body's opening paragraphs. A
    # headline may follow a caption or a promo line, but not the body.
    def page_heading?(blocks, h1, title)
      return true if Dom.similarity(title, Markdown::Cleanup.heading_text(h1)) > TITLE_SIMILARITY

      opening = blocks.take_while { |block| !block.equal?(h1) }.select { |block| block.kind == :paragraph }
      opening.sum { |block| Markdown::Text.plain(block.text).length } < OPENING_PROSE
    end

    def demote_h1s(blocks, keep)
      blocks.each do |block|
        next unless block.kind == :heading && block.level == 1 && !block.equal?(keep)

        block.text = "##{block.text}"
        block.level = 2
      end
    end

    def result(blocks, metadata, mode)
      markdown = blocks.map(&:text).join("\n\n")
      Result.new(
        markdown: @max_length ? markdown[0, @max_length] : markdown,
        title: metadata[:title],
        byline: metadata[:byline],
        excerpt: metadata[:excerpt] || first_paragraph(blocks),
        site_name: metadata[:site_name],
        published_time: metadata[:published_time],
        lang: metadata[:lang],
        mode: mode
      )
    end

    def first_paragraph(blocks)
      paragraphs = blocks.select { |block| block.kind == :paragraph }.map { |block| Markdown::Text.plain(block.text) }
      paragraphs.find { |text| text.length >= EXCERPT_MIN } || paragraphs.find { |text| !text.empty? }
    end
  end
end
