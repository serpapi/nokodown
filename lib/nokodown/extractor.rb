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
      nodes, mode = select_content(
        body, metadata[:page_type], product_page, urls,
        defer_keys: defer_keys, fused_pre: fused_pre,
        doc_numbered: meta_reader.doc_numbered || (metadata[:page_type].nil? && product_page),
        has_chrome_itemtype: meta_reader.has_chrome_itemtype || (fused_pre && fused_pre.may_have_chrome_itemtype)
      )
      if mode == :full
        ProtectedEmails.reveal(nodes)
      else
        has_likes = fused_pre.nil? || fused_pre.marked_likes == true
        ProtectedEmails.reveal_and_remove_furniture(nodes, has_likes: has_likes)
      end
      if fused_pre && @images && mode != :full
        nodes.each { |node| clean_deferred_images_dom(fused_pre, node) }
      end
      blocks = content(nodes, mode, urls, metadata)
      result(blocks, metadata, mode)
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
    def content(nodes, mode, urls, metadata)
      redundant = redundant_images(nodes, mode, urls)
      budget = @max_length && [@max_length * 2, MIN_BUDGET].max
      blocks, settled = render(nodes, mode, urls, redundant, metadata, budget)
      settled ? blocks : render(nodes, mode, urls, redundant, metadata, nil).first
    end

    # The blocks, and whether they settle the result: either all of the
    # content was rendered, or the whole content gives the same first
    # max_length characters, title and excerpt. Cleanup keeps only blocks
    # that start the whole content's when content was left out.
    def render(nodes, mode, urls, redundant, metadata, budget)
      renderer = Markdown::Renderer.new(urls, images: @images, links: @links, redundant_images: redundant, budget: budget)
      rendered = renderer.render(nodes)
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
    def redundant_images(nodes, mode, urls)
      return {} if mode == :full || !@images

      Markdown::RedundantImages.new(nodes, mode, urls).call
    end

    def select_content(body, page_type, product_page, urls,
                       defer_keys: false, fused_pre: nil, doc_numbered: false,
                       has_chrome_itemtype: true)
      return [[body], :full] unless @main_content

      # ContentLocator reuses the counts Boilerplate kept, unless the page
      # changed after it, and Teasers unless attribution changes it.
      if defer_keys
        pre_stats = Stats.new(
          body,
          collect_classes: true, assign_keys: true, indexed: true,
          has_template: false, preprocessor: fused_pre,
          lazy_keys: true
        )
        if pre_stats.indexed?
          pre_stats.doc_numbered = true if doc_numbered
          if pre_stats.has_anchors.nil?
            pre_stats.has_anchors =
              if pre_stats.fused?
                HeadingAnchors.mark_indexed(body, pre_stats)
              else
                HeadingAnchors.mark(body)
              end
          end
        else
          HeadingAnchors.mark(body)
        end
      end
      attribution = PostAttribution.new(body, stats: pre_stats).call if ContentLocator::DISCUSSIONS.include?(page_type)
      stats = Boilerplate.new(body, stats: pre_stats, has_chrome_itemtype: has_chrome_itemtype).call.stats
      if product_page
        ProductReviews.new(body, stats: stats).call
      end
      stats ||= Stats.new(body)
      selection = ContentLocator.new(body, page_type: page_type, stats: stats).call
      sel_indices = selection.indices
      if attribution
        indexed_before_write = stats.indexed?
        wrote = attribution.write(selection.nodes, assign_keys: !indexed_before_write)
        if wrote && indexed_before_write
          has_template = stats.has_template
          doc_numbered = stats.doc_numbered
          has_anchors = stats.has_anchors
          streamed_placed = stats.streamed_placed
          stats.release_index!
          stats = Stats.new(
            body,
            assign_keys: true, indexed: true,
            has_template: has_template, overwrite_keys: true
          )
          stats.doc_numbered = doc_numbered
          stats.has_anchors = has_anchors
          stats.streamed_placed = streamed_placed
          sel_indices = nil
        end
      end
      # On a forum thread, the forum's other threads ("Similar threads").
      teasers = Teasers.new(body, @url, urls, attribution ? nil : stats) if page_type == :forum
      teasers = nil if teasers && !teasers.possible?(selection.nodes)
      stats.ensure_all_keys! if stats.respond_to?(:ensure_all_keys!)
      if selection.mode == :article
        if @title && stats.indexed? && sel_indices
          lead, = title_lead_indexed(selection.nodes, sel_indices, stats)
        else
          lead = @title ? title_lead(selection.nodes) : []
        end
        stats.release_index! if stats.indexed?
        return [lead + cleaned_article(selection.nodes, page_type, urls, teasers), :article]
      end

      stats.release_index! if stats.indexed?
      found = teasers_in(teasers, selection.nodes)
      Pruner.new(selection.nodes, :page, urls: urls).call
      [Teasers.strip(selection.nodes, found), :page]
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

      before?(h1, main, path) ? [h1] : []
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
    def before?(h1, main, path)
      current = h1
      until current == main
        sibling = current
        while (sibling = sibling.next_element)
          return true if path.any? { |node| node == sibling }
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
    def cleaned_article(nodes, page_type, urls, teasers = nil)
      copies = nodes.map(&:dup)
      pruner = Pruner.new(copies, :article).call
      if almost_nothing_kept?(copies, nodes)
        found = teasers_in(teasers, nodes)
        Pruner.new(nodes, :page, urls: urls).call
        return Teasers.strip(nodes, found)
      end
      return Teasers.strip(copies, teasers_in(teasers, nodes, copies)) if keep_conditional_cleaning?(pruner, page_type)

      found = teasers_in(teasers, nodes)
      Pruner.new(nodes, :article, conditional: false, urls: urls).call
      Teasers.strip(nodes, found)
    end

    # When what conditional cleaning removed from a declared article is mostly
    # links, it was a grid of teasers for other stories, not the article. On
    # listings and hubs the same teasers are the content.
    def keep_conditional_cleaning?(pruner, page_type)
      return true if pruner.conditional_share >= CONDITIONAL_SHARE

      page_type == :article && pruner.removed_link_share > REMOVED_LINK_SHARE
    end

    def almost_nothing_kept?(copies, nodes)
      kept = copies.sum { |node| Dom.text(node).length }
      kept < MIN_ARTICLE_LENGTH && kept < nodes.sum { |node| Dom.text(node).length } * 0.25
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
