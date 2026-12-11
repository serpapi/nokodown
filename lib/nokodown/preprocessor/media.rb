# frozen_string_literal: true

module Nokodown
  class Preprocessor
    module Media
      def clean_picture_images_and_source(picture)
        picture.css_impl("img").each { |img| restore_and_clean_image(img) }
        restore_picture_source(picture)
      end

      # Loaders mark their images with a "lazy" class or with nothing but the
      # attribute, so the attributes win over any src: a spacer, a
      # placeholder or a low-quality thumbnail. Amazon lists its sizes in
      # data-a-dynamic-image, of which the largest wins after the
      # high-resolution names. A lazy srcset gives its largest image, after
      # the plain attributes.
      def restore_and_clean_image(img, cached_class = false)
        keys = img.keys
        has_src = false
        has_alt = false
        has_class = false
        has_srcset = false
        lazy_one = nil
        lazy_list = nil
        lazy_prio = LAZY_PRIO
        idx = 0
        len = keys.size
        while idx < len
          attr_name = keys[idx]
          if attr_name == "src"
            has_src = true
          elsif attr_name == "alt"
            has_alt = true
          elsif attr_name == "class"
            has_class = true
          elsif attr_name == "srcset"
            has_srcset = true
          elsif lazy_prio[attr_name]
            if lazy_one.nil?
              lazy_one = attr_name
            else
              lazy_list = [lazy_one] if lazy_list.nil?
              lazy_list << attr_name
            end
          end
          idx += 1
        end

        src_empty = true
        if has_src
          raw = img["src"]
          raw_src = !raw.empty? && raw.getbyte(0) > 32 && raw.getbyte(-1) > 32 ? raw : raw.strip
          if !raw_src.empty?
            if placeholder_src_str?(img, raw_src, keys)
              img.remove_attribute("src")
            else
              src_empty = false
            end
          end
        end
        if src_empty || lazy_one
          cl = cached_class == false ? (has_class ? img["class"] : nil) : cached_class
          marked = src_empty || (!cl.nil? && cl.downcase.include?("lazy"))
          source = nil
          if lazy_one
            if lazy_list.nil?
              source = resolve_lazy_attr(img, lazy_one, marked, src_empty)
            else
              lazy_list.sort_by! { |k| lazy_prio[k] }
              lazy_list.each do |k|
                source = resolve_lazy_attr(img, k, marked, src_empty)
                break if source
              end
            end
          end
          if source
            img["src"] = source
            src_empty = source.strip.empty?
          end
          if marked && src_empty && !has_srcset
            non_basic = len - (has_src ? 1 : 0) - (has_alt ? 1 : 0)
            restore_from_keys(img, keys, len) if non_basic > 0
          end
        end

        if has_alt
          alt = img["alt"]
          LeakedMarkup.clean_alt(img) if alt && alt.include?("<")
        end
      end

      def resolve_lazy_attr(img, attr_name, marked, src_empty)
        return nil if !marked && LAZY_MARKED_ONLY[attr_name]
        return dynamic_image(img[attr_name]) if attr_name == "data-a-dynamic-image"

        val = img[attr_name]
        return nil unless val

        if LAZY_SRCSET_SET[attr_name]
          url = Markdown::Image.largest_srcset(val.strip)
          return nil unless url

          url = url.strip
          lazy_location?(url, marked, src_empty) ? url : nil
        else
          val = val.strip
          lazy_location?(val, marked, src_empty) ? val : nil
        end
      end

      def restore_from_keys(img, keys, len)
        j = 0
        while j < len
          an = keys[j]
          if an != "src" && an != "srcset" && an != "alt"
            value = img[an]
            if value && !value.empty?
              if value.match?(IMAGE_SRCSET)
                img["srcset"] = value
              elsif value.match?(IMAGE_URL) && !value.include?(" ")
                img["src"] = value
              end
            end
          end
          j += 1
        end
      end

      # The largest of the image URLs mapped to [width, height].
      def dynamic_image(value)
        return unless value.to_s.lstrip.start_with?("{")

        sizes = JSON.parse(value)
        return unless sizes.is_a?(Hash)

        urls = sizes.select { |url, _| lazy_candidate?(url.strip) && image_location?(url.strip) }
        urls.max_by { |_, size| size.is_a?(Array) && size[0].is_a?(Numeric) && size[1].is_a?(Numeric) ? size[0] * size[1] : 0 }&.first&.strip
      rescue JSON::ParserError
        nil
      end

      # Accepts a path, file name or query on a marked image (or a bare word when
      # there is no src to fall back on); an unmarked image requires a path, query
      # or file name.
      def lazy_location?(value, marked, src_empty)
        return false unless lazy_candidate?(value)
        return image_location?(value) unless marked
        return !value.match?(NO_VALUE) if src_empty

        value.match?(%r{[/.?]})
      end

      def lazy_candidate?(value)
        return false if value.empty? || value.start_with?("#") || value.match?(/[{}<>]/)
        return false if value.match?(/\A[a-z][a-z\d+.-]*:/i) && !value.match?(%r{\Ahttps?://}i)

        !value.match?(Markdown::Image::TRACKING)
      end

      # A path, a query or a file name with an extension, without spaces: not
      # a word ("Facebook", "X (formerly Twitter)"), an ID or a number ("1.5").
      def image_location?(value)
        !value.match?(/\s/) && value.match?(%r{[/?]|\.[a-z][a-z\d]{1,4}(?:[?#]|\z)}i)
      end

      def placeholder_src_str?(img, src, keys = nil)
        return false if src.empty?
        if src.start_with?("data:")
          return false if src.start_with?("data:image/svg+xml") && src.length > 200

          return true if src.length < 300

          if keys
            return keys.any? { |an| an != "src" && (v = img[an]) && v.match?(IMAGE_URL) }
          end
          return img.attribute_nodes.any? { |a| a.name != "src" && a.value.to_s.match?(IMAGE_URL) }
        end

        Markdown::Image.tracking?(src)
      end

      # A player is kept as an empty element with the file it plays, for the
      # renderer to link to. Muted videos are autoplaying backgrounds. One
      # inside a link is a preview of the page it links to: its file is not
      # content, but a thumbnail it holds for browsers without video stays in
      # its place, inside the link. Fallback text only says the player failed.
      # A hidden one goes with its thumbnail, which would otherwise lose the
      # attributes that hide it. Only its own children are read: a search of
      # each nested player's subtree would take quadratic time.
      def keep_playable(media)
        src = playable_source(media)
        return media.remove if src.nil? || media.key?("muted")
        return keep_thumbnails(media) unless standalone_player?(media)

        media.children.remove
        media["src"] = src
      end

      private

      # The lazy copy sits just before the <noscript>, or just after it when it
      # loads the same file. Otherwise both copies would be rendered.
      def lazy_copy(noscript, image)
        following = lone_image(noscript.next_element)
        return following if following && same_source?(following, image)

        lone_image(noscript.previous_element)
      end

      def lone_image(node)
        return unless node
        return node if node.name == "img"

        images = node.css("img")
        images.first if images.size == 1 && Dom.text(node).empty?
      end

      def same_source?(img, image)
        src = image["src"].to_s.strip
        !src.empty? && ["src", *LAZY_SRC].any? { |name| img[name].to_s.strip == src }
      end

      def keep_thumbnails(media)
        return media.remove if hidden_player?(media)

        media.replace(Nokolexbor::NodeSet.new(media.document, media.element_children.select { |child| %w[img picture].include?(child.name) }))
      end

      # Its src, or that of a <source> in it. Blob URLs exist only in the
      # browser that made them.
      def playable_source(media)
        return media["src"].strip if playable?(media["src"])

        source = media.element_children.find { |child| child.name == "source" && playable?(child["src"]) }
        source && source["src"].strip
      end

      def playable?(src)
        src = src.to_s.strip
        !src.empty? && !src.match?(/\A(?:blob|data):/i)
      end

      # Not in a link, and within MAX_DEPTH levels of <body>: a deeper player
      # would become plain text, and walking up from each player of a deep
      # nest to the top would take quadratic time. One whose outer player was
      # emptied first has no way up at all.
      def standalone_player?(media)
        node = media.parent
        MAX_DEPTH.times do
          return false if node.nil? || node.name == "a"
          return true if node == @body

          node = node.parent
        end
        false
      end

      def restore_picture_source(picture)
        img = picture.at_css("img")
        return if img.nil? || img["src"] || img["srcset"]

        source = picture.css("source").find { |s| s["srcset"] || s["data-srcset"] }
        img["srcset"] = source["srcset"] || source["data-srcset"] if source
      end
    end
    include Media
  end
end
