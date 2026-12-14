# frozen_string_literal: true

module Nokodown
  # Removes customer reviews, ratings and Q&A widgets from product pages.
  # Shoppers' prose easily outweighs a product description, so it would win
  # the content scoring or, in page mode, bury the description. On other
  # pages a reviews section is usually the content itself (a review article,
  # a service's testimonials), so only product pages are cleaned.
  class ProductReviews
    # Shops that declare no page type in JSON-LD or Open Graph. Form controls
    # are gone once the body is cleaned, so this is checked on the raw
    # document.
    PRODUCT_MARKUP = "[itemtype*='schema.org/Product'], form[action*='/cart/add']"

    # Testimonials and a book's editorial reviews are the seller's own words.
    SELLER_CONTENT = /testimonial|editorial/.freeze

    ITEMPROP = /\Areviews?\z/i.freeze

    # With less text than this left, the reviews are what the page is about.
    MIN_REMAINING_CHARS = 200

    # Review articles embed affiliate product boxes and quick-add forms too,
    # so the markup only counts on a page that declares no type.
    def self.product_page?(doc, page_type)
      return page_type == :product unless page_type.nil?

      !doc.at_css(PRODUCT_MARKUP).nil?
    end

    def initialize(body, stats: nil)
      @body = body
      @stats = stats
    end

    def call
      if @stats && @stats.indexed?
        run(@stats, false)
      else
        indexed_stats = Stats.new(@body, assign_keys: true, indexed: true, overwrite_keys: true)
        if @stats
          indexed_stats.doc_numbered = @stats.doc_numbered
          indexed_stats.streamed_placed = @stats.streamed_placed
          indexed_stats.streamed_parents = @stats.streamed_parents
          indexed_stats.unnumbered_nodes = @stats.unnumbered_nodes
        end
        run(indexed_stats, true)
        @stats.doc_numbered = true if @stats && indexed_stats.doc_numbered
        @stats.unnumbered_nodes = indexed_stats.unnumbered_nodes if @stats
      end
    end

    private

    def itemprop_review?(ip)
      !ip.nil? && ip.match?(ITEMPROP)
    end

    def itemprop_description?(ip)
      !ip.nil? && ip.include?("description") && ip.split(Dom::HTML_WS).include?("description")
    end

    def run(stats, temp_stats)
      nodes = stats.nodes
      classes_arr = stats.classes_arr
      subtree_end = stats.subtree_end
      chars_arr = stats.chars_arr
      removed_arr = stats.removed_arr
      parent_idx = stats.parent_idx
      names_arr = (stats.names_arr ||= Array.new(nodes.size))
      ids_arr = (stats.ids_arr ||= Array.new(nodes.size))
      len = nodes.size

      has_ip = !@body.at_css_impl("[itemprop]").nil?
      protected_int = nil
      each_h1(stats, names_arr, subtree_end, removed_arr) do |hi|
        stats.doc_numbered = true
        next if has_ip && inside_review_item?(hi, nodes, parent_idx)

        protected_int = mark_ancestors(protected_int, hi, parent_idx)
      end

      itemprop_review = nil
      if has_ip
        review_end = -1
        i = 1
        while i < len
          if removed_arr && removed_arr[i]
            i = subtree_end[i] + 1
            next
          end
          ip = nodes[i]["itemprop"]
          if ip
            if itemprop_review?(ip)
              (itemprop_review ||= {})[i] = true
              se = subtree_end[i]
              review_end = se if se > review_end
            elsif itemprop_description?(ip)
              stats.doc_numbered = true
              protected_int = mark_ancestors(protected_int, i, parent_idx) if i > review_end
            end
          end
          i += 1
        end
      end
      if protected_int && (sg = stats.shared_groups)
        sg.each_value do |members|
          members.each { |c| protected_int[c] = true } if members.any? { |c| protected_int[c] }
        end
      end
      if protected_int && (outer_matched = stats.outer_ancestor_matched_indices)
        outer_matched.each_key { |oi| protected_int[oi] = true }
      end
      if protected_int && (keyless = stats.keyless_idxs)
        keyless.each_key { |c| protected_int.delete(c) }
      end

      class_state = {}.compare_by_identity
      widget_indices = []
      widgets = []
      i = 1
      while i < len
        if removed_arr && removed_arr[i]
          i = subtree_end[i] + 1
          next
        end

        node = nodes[i]
        cl = classes_arr[i]
        id = ids_arr[i]
        if id.nil?
          id = node["id"]
          ids_arr[i] = id || false
        elsif id == false
          id = nil
        end

        cl_state =
          if cl
            cached = class_state[cl]
            if cached.nil?
              class_state[cl] =
                if !Patterns.might_be_review_raw?(cl)
                  false
                else
                  classify_review_sig(Dom.class_signature(cl))
                end
            else
              cached
            end
          else
            false
          end

        state =
          if cl_state == :seller || id.nil?
            cl_state
          elsif !Patterns.might_be_review_raw?(id)
            cl_state
          elsif node.key?(Dom::ANCHOR)
            cl_state
          else
            id_state = classify_review_sig(Dom.signature_of(id))
            if id_state == :seller then :seller
            elsif cl_state == :desc || id_state == :desc then :desc
            elsif cl_state == :review || id_state == :review then :review
            else false
            end
          end

        if state == :seller
          i = subtree_end[i] + 1
          next
        end
        if state != :desc && (state == :review || (itemprop_review && itemprop_review[i]))
          name = names_arr[i] || (names_arr[i] = node.name)
          unless (protected_int && protected_int[i]) || Boilerplate::PHRASING.include?(name)
            widget_indices << i
            widgets << node
            i = subtree_end[i] + 1
            next
          end
        end
        i += 1
      end
      return if widgets.empty?

      body_chars = stats.chars_at(0)
      rem_chars = 0.0
      widget_indices.each do |idx|
        rem_chars += stats.chars_at(idx)
      end
      return unless body_chars - rem_chars >= MIN_REMAINING_CHARS

      if temp_stats
        @stats ? @stats.remove(widgets) : widgets.each(&:remove)
      else
        stats.remove_indexed(widget_indices, widgets)
      end
    end

    def classify_review_sig(sig)
      if sig.match?(SELLER_CONTENT) then :seller
      elsif sig.include?("description") then :desc
      elsif Patterns.reviews?(sig) then :review
      else false
      end
    end

    def inside_review_item?(idx, nodes, parent_idx)
      cur = parent_idx[idx]
      while cur >= 0
        ip = nodes[cur]["itemprop"]
        return true if ip && ip.match?(ITEMPROP)

        cur = parent_idx[cur]
      end
      false
    end

    def each_h1(stats, names_arr, subtree_end, removed_arr)
      nodes = stats.nodes
      if (h_idxs = stats.heading_indices)
        h_idxs.each do |hi|
          yield hi if stats.live_index?(hi) && (names_arr[hi] || (names_arr[hi] = nodes[hi].name)) == "h1"
        end
      else
        i = 1
        len = nodes.size
        while i < len
          if removed_arr && removed_arr[i]
            i = subtree_end[i] + 1
            next
          end
          yield i if (names_arr[i] || (names_arr[i] = nodes[i].name)) == "h1"
          i += 1
        end
      end
    end

    def mark_ancestors(set, idx, parent_idx)
      set ||= {}
      cur = idx
      while cur >= 0
        break if set[cur]

        set[cur] = true
        cur = parent_idx[cur]
      end
      set
    end
  end
end
