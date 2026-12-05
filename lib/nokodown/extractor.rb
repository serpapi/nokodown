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
    # Links a Hugo theme hides with its stylesheet, which cleaning takes
    # from a listing's items with the rest of their metadata.
    THEME_HIDDEN = "a.post-hidden-url, a.post-hidden-author"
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
      @unlisted = nil
      return if max_length.nil? || (max_length.is_a?(Integer) && !max_length.negative?)

      raise ArgumentError, "max_length must be nil or a non-negative Integer, not #{max_length.inspect}"
    end

    def call
      return result([], {}, :none) if Charset.binary?(@html.to_s)

      Dom.caching_signatures { extract }
    end

    private

    def extract
      doc = Nokolexbor::HTML(Charset.utf8(@html.to_s))
      metadata = Metadata.new(doc, @url).to_h
      urls = UrlResolver.new(@url, doc.at_css("base[href]")&.[]("href"))
      body = doc.at_css("body")
      return result([], metadata, :none) if body.nil?

      product_page = @main_content && ProductReviews.product_page?(doc, metadata[:page_type])
      Preprocessor.new(body, full: !@main_content).call
      nodes, mode = select_content(body, metadata[:page_type], product_page)
      ProtectedEmails.reveal(nodes)
      CardFurniture.remove(nodes) unless mode == :full
      blocks = content(nodes, mode, urls, metadata)
      result(blocks, metadata, mode)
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

    # Converting the whole page keeps every visible image. A listing's
    # titles do not take away an image its cleaning without them showed.
    def redundant_images(nodes, mode, urls)
      return {} if mode == :full || !@images

      return Markdown::RedundantImages.new(nodes, mode, urls).call unless @unlisted

      dropped = Markdown::RedundantImages.new(@unlisted, mode, urls).call
      shown = @unlisted.flat_map { |node| node.css("img").map { |img| Dom.key(img) } }
      shown.reject! { |key| dropped.key?(key) }
      Markdown::RedundantImages.new(nodes, mode, urls, shown: shown.to_set).call
    end

    def select_content(body, page_type, product_page)
      return [[body], :full] unless @main_content

      attribution = PostAttribution.new(body).call if ContentLocator::DISCUSSIONS.include?(page_type)
      # ContentLocator reuses the counts Boilerplate kept, unless the page
      # changed after it.
      stats = Boilerplate.new(body).call.stats
      if product_page
        ProductReviews.new(body).call
        stats = nil
      end
      selection = ContentLocator.new(body, page_type: page_type, stats: stats).call
      attribution&.write(selection.nodes)
      if selection.mode == :article
        lead = @title ? title_lead(selection.nodes) : []
        return [lead + cleaned_article(selection.nodes, page_type, stats), :article]
      end

      Pruner.new(selection.nodes, :page).call
      [selection.nodes, :page]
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
    #
    # A listing's items are kept only once cleaning is known to stay: kept,
    # they would count as text cleaning kept and hide that it removed most
    # of the rest.
    def cleaned_article(nodes, page_type, stats = nil)
      copies = nodes.map(&:dup)
      pruner = Pruner.new(copies, :article).call
      if almost_nothing_kept?(copies, nodes)
        Pruner.new(nodes, :page).call
        return nodes
      end
      return listed_copies(nodes, copies, pruner, page_type, stats) if keep_conditional_cleaning?(pruner, page_type)

      Pruner.new(nodes, :article, conditional: false).call
      nodes
    end

    # Conditional cleaning judges a listing's items one by one, and drops
    # those whose titles and prices make them linky. A thread's posts have
    # rules of their own. The items' titles are not the page's headline.
    # When cleaning took little or nothing from the items, its copies
    # stand.
    def listed_copies(nodes, copies, pruner, page_type, stats)
      items = listed_items(nodes, pruner, page_type, stats)
      return copies if items.empty?

      @unlisted = copies.map(&:dup)
      keys, holders = Listing.keys(items)
      pruner.keep(keys, holders)
      Listing.demote_titles(copies, Listing.titles(items))
      remove_theme_hidden(copies, keys)
      copies
    end

    # Only those the items got back: one cleaning kept, a page's stylesheet
    # may show.
    def remove_theme_hidden(copies, keys)
      kept = @unlisted.flat_map { |root| root.css(THEME_HIDDEN).map { |link| Dom.key(link) } }.to_set
      copies.each do |root|
        root.css(THEME_HIDDEN).each do |link|
          key = Dom.key(link)
          next if !keys.include?(key) || kept.include?(key) || link["style"].to_s.match?(Preprocessor::SHOWN_STYLE)

          link.remove
        end
      end
    end

    def listed_items(nodes, pruner, page_type, stats)
      return [] if pruner.cleaned.empty? || ContentLocator::DISCUSSIONS.include?(page_type)
      least = stats && nodes.sum { |root| stats.text_chars(root) } * Listing::LEAST_REMOVED
      return [] if least && !pruner.removed_beyond?(least)

      touched = ->(items) { Listing.touched?(items, pruner.cleaned, pruner.cleaned_under) }
      items = Listing.items(nodes, stats, &touched)
      return [] if items.empty? || !Listing.thinned?(items, pruner.cleaned, pruner.cleaned_under)

      items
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
