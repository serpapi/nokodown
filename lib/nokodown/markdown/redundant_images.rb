# frozen_string_literal: true

module Nokodown
  module Markdown
    # Finds images that cost tokens without telling the reader anything: card
    # thumbnails beside a text link to the same page, and images the page
    # marks as decorative. They are still rendered, and Cleanup removes them
    # last, so a heading whose section held only an image keeps its place.
    class RedundantImages
      MONTHS = "jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|" \
               "aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?"
      # A squashed label that is only a date: "Oct 1, 2026", "1 October".
      DATE = /\A(?:\d+(?:#{MONTHS})\d*|(?:#{MONTHS})\d+)\z/.freeze
      CONTENT_SIZE = 300
      LABEL_SHARE = 0.3
      NON_UNI_ALNUM = /[^\p{L}\p{N}]+/.freeze

      # Where a link destination points, ignoring the fragment and a trailing
      # slash. ImageCleanup reads the links left in the Markdown this way.
      def self.page(destination)
        hash = destination.index("#")
        s = hash ? destination[0, hash] : destination
        s.end_with?("/") ? s.chomp("/") : s
      end

      def initialize(nodes, mode, urls, stats: nil, root_indices: nil)
        @nodes = nodes
        @mode = mode
        @urls = urls
        @stats = stats
        @root_indices = root_indices
        @text_free = {}
        @pages_by_href = {}
      end

      # Dom keys of the images to drop. A thumbnail maps to the page whose
      # text link names it, a decorative image to nil.
      def call
        return call_indexed(@stats) if @stats && @stats.indexed?

        call_dom
      end

      private

      def call_indexed(stats)
        img_idxs = stats.img_indices
        return {} if img_idxs.nil? || img_idxs.empty?

        f_nodes = stats.nodes
        f_names = stats.names_arr
        f_parent = stats.parent_idx
        f_sub_end = stats.subtree_end
        f_rem = stats.removed_arr
        f_chars = stats.chars_arr

        root_idxs = []
        @nodes.each_with_index do |node, r_i|
          idx = -1
          if @root_indices && r_i < @root_indices.size
            ri = @root_indices[r_i]
            idx = ri if ri && ri >= 0 && f_nodes[ri] == node
          end
          if idx < 0
            k = Dom.key(node)
            idx = k ? k.to_i : -1
          end
          return call_dom unless idx >= 0 && f_nodes[idx] == node

          root_idxs << idx
        end

        is_page = (@mode == :page)
        target_pages = {}
        img_anchors = []
        redundant = {}
        ilen = img_idxs.size

        root_idxs.each do |r_idx|
          r_node = f_nodes[r_idx]
          r_end = f_sub_end[r_idx]
          pos = img_idxs.bsearch_index { |ii| ii >= r_idx }
          next unless pos

          first_i = img_idxs[pos]
          next if first_i > r_end

          root_in_fig = !is_page && in_figure?(r_node)

          while pos < ilen
            i = img_idxs[pos]
            break if i > r_end

            pos += 1
            next if f_rem && f_rem[i]

            img = f_nodes[i]
            anchors = nil
            dead = false
            in_a = false
            p = i == r_idx ? -1 : f_parent[i]
            while p >= r_idx
              if f_rem && f_rem[p]
                dead = true
                break
              end
              pnm = f_names[p]
              if !is_page && pnm == "figure"
                anchors = nil
              elsif pnm == "a"
                in_a = true
                unless root_in_fig
                  anode = f_nodes[p]
                  unless image_link?(anode)
                    page = target(anode)
                    if page
                      (anchors ||= []) << page
                      target_pages[page] = true
                    end
                  end
                end
              end
              break if p == r_idx

              p = f_parent[p]
            end
            next if dead

            if anchors
              anchors.reverse! if anchors.size > 1
              img_anchors << [i, img, anchors]
            end
            if (is_page || in_a || img.key?("role")) && decorative_indexed?(i, img, r_idx, f_names, f_parent, f_nodes)
              redundant[i] = nil
            end
          end
        end

        unless img_anchors.empty?
          labels = link_labels_indexed(root_idxs, target_pages, f_nodes, f_names, f_sub_end, f_rem, f_chars,
                                    stats.has_template)
          mark_thumbnails(redundant, img_anchors, labels) unless labels.empty?
        end

        unless redundant.empty?
          redundant.keys.each do |img_idx|
            img = f_nodes[img_idx]
            k = stats.lazy_keys ? (img[Dom::FUSED_KEY] ||= img_idx.to_s) : Dom.key(img)
            redundant[k] = redundant[img_idx] if k
          end
        end

        redundant
      end

      def mark_thumbnails(redundant, img_anchors, labels)
        word_labels = {}
        img_anchors.each do |key, img, pages|
          next if redundant.key?(key) && redundant[key].nil?

          alt = nil
          pages.each do |page|
            page_labels = labels[page]
            next unless page_labels

            alt ||= Dom.squish(img["alt"].to_s)
            if alt.empty?
              redundant[key] = page
            else
              names = (word_labels[page] ||= page_labels.select { |l| l.match?(/\p{L}/) && !l.match?(DATE) })
              if !names.empty? && (@mode == :page || repeats?(alt, names))
                redundant[key] = page
              end
            end
          end
        end
      end

      def call_dom
        imgs = elements("img")
        return {} if imgs.empty?

        single_root = @nodes.size == 1 ? @nodes[0] : nil
        root_set = if @nodes.size > 1
                     map = Dom::NodeMap.new
                     @nodes.each { |n| map[n] = true }
                     map
                   end
        target_pages = {}
        img_anchors = []
        redundant = {}
        imgs.each do |img|
          key = Dom.key(img)
          anchors = image_link_pages(img, single_root, root_set, target_pages)
          img_anchors << [key, img, anchors] if anchors
          redundant[key] = nil if decorative?(img)
        end
        unless img_anchors.empty?
          labels = link_labels(target_pages)
          mark_thumbnails(redundant, img_anchors, labels) unless labels.empty?
        end
        redundant.delete(nil)
        redundant
      end

      def decorative_indexed?(img_idx, img, r_idx, f_names, f_parent, f_nodes)
        return false unless decorative_candidate?(img)

        holder_idx = nil
        holder_node = nil
        p = img_idx == r_idx ? -1 : f_parent[img_idx]
        while p >= r_idx
          pnm = f_names[p]
          return false if pnm == "figure"
          return false if pnm == "a" && image_link?(f_nodes[p])

          holder_idx ||= p if pnm == "p" || pnm == "td" || pnm == "th"
          break if p == r_idx

          p = f_parent[p]
        end
        cur = f_nodes[r_idx].parent
        while cur && cur.type == Stats::ELEMENT_NODE
          nm = cur.name
          return false if nm == "figure"
          return false if nm == "a" && image_link?(cur)

          holder_node ||= cur if holder_idx.nil? && (nm == "p" || nm == "td" || nm == "th")
          cur = cur.parent
        end
        return !text_free_indexed?(holder_idx, f_nodes[holder_idx]) if holder_idx
        return !text_free?(holder_node) if holder_node

        true
      end

      def text_free_indexed?(holder_idx, node)
        cached = @text_free[holder_idx]
        return cached unless cached.nil?

        @text_free[holder_idx] = Dom.text(node).empty?
      end

      def link_labels_indexed(root_idxs, target_pages, f_nodes, f_names, f_sub_end, f_rem, f_chars, has_template)
        labels = {}
        root_idxs.each do |r_idx|
          r_end = f_sub_end[r_idx]
          i = r_idx
          while i <= r_end
            if f_rem && f_rem[i]
              i = f_sub_end[i] + 1
              next
            end
            if f_names[i] == "a" && (has_template || f_chars[i] != 0)
              anchor = f_nodes[i]
              page = target(anchor)
              if page && target_pages[page]
                text = Dom.text(anchor)
                unless text.empty? || Cleanup.link_noise?(text) || Cleanup.boilerplate_text?(text)
                  label = squash(text)
                  (labels[page] ||= []) << label unless label.empty?
                end
              end
            end
            i += 1
          end
        end
        labels
      end

      def in_figure?(node)
        cur = node
        while cur && cur.type == Stats::ELEMENT_NODE
          return true if cur.name == "figure"

          cur = cur.parent
        end
        false
      end

      def elements(name)
        if @nodes.size == 1
          node = @nodes[0]
          list = node.css_impl(name).to_a
          list.unshift(node) if node.name == name
          list
        else
          out = []
          @nodes.each do |node|
            out << node if node.name == name
            out.concat(node.css_impl(name).to_a)
          end
          out
        end
      end

      def image_link_pages(img, single_root, root_set, target_pages)
        anchors = nil
        hit_root = false
        cur = img.parent
        while cur && cur.type == Stats::ELEMENT_NODE
          if hit_root
            return nil if cur.name == "figure"
          else
            cname = cur.name
            if cname == "figure" && @mode != :page
              anchors = nil
            elsif cname == "a" && !image_link?(cur)
              page = target(cur)
              if page
                (anchors ||= []) << page
                target_pages[page] = true
              end
            end
            if (single_root && cur == single_root) || (root_set && root_set[cur])
              hit_root = true
              break if @mode == :page || anchors.nil?
            end
          end
          cur = cur.parent
        end
        anchors.reverse! if anchors && anchors.size > 1
        anchors
      end

      # Link texts by page, squashed for comparison with alt text. "Read
      # more" is not written to the Markdown, and "3 comments" names nothing.
      def link_labels(target_pages)
        elements("a").each_with_object({}) do |anchor, labels|
          page = target(anchor)
          next unless page && target_pages[page]

          text = Dom.text(anchor)
          next if text.empty? || text.match?(Patterns::LINK_NOISE_TEXT) || text.match?(Patterns::BOILERPLATE_TEXT)

          label = squash(text)
          (labels[page] ||= []) << label unless label.empty?
        end
      end

      # An alt of a word or two ("Photo", "Boot") adds nothing either.
      def repeats?(alt, names)
        return true if alt.count(" ") <= 1

        alt = squash(alt)
        names.any? { |name| name.include?(alt) || (alt.include?(name) && name.length >= alt.length * LABEL_SHARE) }
      end

      # The page a link opens, written as the Markdown link would be.
      def target(anchor)
        href = anchor["href"]
        return if href.nil? || href.empty?

        val = @pages_by_href.fetch(href, UrlResolver::MISS)
        return val unless val.equal?(UrlResolver::MISS)

        href.freeze
        url = Inline.link_url(href, @urls)
        @pages_by_href[href] = url ? RedundantImages.page(Text.destination(url)) : nil
      end

      # alt="" and role="presentation" are how HTML marks an image as
      # decorative, but many sites write alt="" on every image. Articles
      # carry their photos in any wrapper, so there only the role counts; on
      # other pages, where an image sits can still make it content. A
      # missing alt says nothing.
      def decorative?(img)
        decorative_candidate?(img) && !placed_as_content?(img)
      end

      def decorative_candidate?(img)
        role = img["role"]
        presentation = false
        if role
          r = role.strip.downcase
          presentation = (r == "presentation" || r == "none")
        end
        unless presentation
          return false unless @mode == :page

          alt = img["alt"]
          return false if alt.nil? || (!alt.empty? && !Dom.squish(alt).empty?)
        end

        !content_sized?(img)
      end

      def content_sized?(img)
        w = img["width"]
        return true if w && Image.pixels(w).to_i >= CONTENT_SIZE

        h = img["height"]
        !h.nil? && Image.pixels(h).to_i >= CONTENT_SIZE
      end

      # In a figure, linked to its full-size file, or in a paragraph or table
      # cell without text (a tick in a comparison table).
      def placed_as_content?(img)
        holder = nil
        cur = img.parent
        while cur && cur.type == Stats::ELEMENT_NODE
          nm = cur.name
          return true if nm == "figure"
          return true if nm == "a" && image_link?(cur)

          holder ||= cur if nm == "p" || nm == "td" || nm == "th"
          cur = cur.parent
        end
        !holder.nil? && text_free?(holder)
      end

      # Memoized: on a table layout one cell holds the whole page and all of
      # its images.
      def text_free?(node)
        key = Dom.key(node)
        return @text_free[key] if key && @text_free.key?(key)

        free = Dom.text(node).empty?
        @text_free[key] = free if key
        free
      end

      def image_link?(node)
        href = node["href"]
        !href.nil? && href.match?(Preprocessor::IMAGE_URL)
      end

      def squash(text)
        if text.ascii_only?
          s = text.downcase
          s.delete!("^a-z0-9")
          s
        else
          text.downcase.gsub(NON_UNI_ALNUM, "")
        end
      end
    end
  end
end
