# frozen_string_literal: true

require "strscan"

module Nokodown
  module Markdown
    module Image
      TRACKING = %r{(?:\A|/)(?:pixel|spacer|blank|transparent|clear|tracking|beacon|1x1|[\w-]*placeholder)\.(?:gif|png|svg|jpe?g|webp)(?:\?|\z)|/(?:pixel|beacon)(?:/|\?)}i.freeze
      TRACKING_BASE = %r{
        \G(?:pixel|spacer|blank|transparent|clear|tracking|beacon|1x1)\.(?:gif|png|svg|jpe?g|webp)(?:\?|\z)
      }ix.freeze
      TRACKING_PLACEHOLDER_HINT = /placeholder\./i.freeze
      TRACKING_PLACEHOLDER = /\G[\w-]*placeholder\.(?:gif|png|svg|jpe?g|webp)(?:\?|\z)/i.freeze
      TRACKING_DIR = %r{/(?:pixel|beacon)(?:/|\?)}i.freeze
      # README status badges: build, version and coverage shields.
      BADGE = %r{//(?:img\.shields\.io|badge\.fury\.io|badgen\.net)/|badge\.svg(?:[?#]|\z)|/badges?/[^?#]*\.svg}i.freeze
      TRACKING_DIR_OR_BADGE = %r{
        /(?:pixel|beacon)(?:/|\?) |
        //(?:img\.shields\.io|badge\.fury\.io|badgen\.net)/ |
        badge\.svg(?:[?#]|\z) |
        /badges?/[^?#]*\.svg
      }ix.freeze
      TRACKING_DIR_OR_BADGE_HINT = /ixel|beacon|hield|badge/i.freeze
      SVG_EXT = /\.svg(?:[?#]|\z)/i.freeze
      # Emoji, including skin-tone modifiers, variation selectors and joiners.
      EMOJI = /\A[\p{So}\p{Sk}\p{Mn}\p{Cf}]+\z/.freeze

      module_function

      def source(node, urls)
        raw = node["src"]
        src = if raw
                b0 = raw.getbyte(0)
                b0 && b0 > 32 && raw.getbyte(-1) > 32 ? raw : raw.strip
              else
                ""
              end
        if src.empty? || src.start_with?("data:")
          srcset = node["srcset"]
          src = srcset && !srcset.empty? ? largest_srcset(srcset) : nil
        end
        return if src.nil? || src.empty? || src.start_with?("data:")

        urls.resolve_image(src)
      end

      # Parsed as browsers do: a URL is a run without spaces, so it may
      # hold commas ("c_fill,w_50"), and its descriptor runs to the next
      # comma, with or without a space after it ("650w,https://…").
      def largest_srcset(srcset)
        scanner = StringScanner.new(srcset)
        best = nil
        best_size = -1.0
        until scanner.skip(/[\s,]*/) && scanner.eos?
          url = scanner.scan(/\S+/)
          size = url.end_with?(",") ? 0.0 : scanner.scan(/[^,]*/).to_f
          url = url.sub(/,+\z/, "")
          best, best_size = url, size if !url.empty? && size > best_size
        end
        best
      end

      # Icons, spacers, tracking pixels, placeholders and badges.
      def decorative?(node, src, alt)
        return true if alt.empty? && src.match?(SVG_EXT)

        raw_w = node["width"]
        width = raw_w ? pixels(raw_w) : nil
        raw_h = node["height"]
        height = raw_h ? pixels(raw_h) : nil
        return true if (width && width <= 2) || (height && height <= 2)
        return true if width && height && width <= 32 && height <= 32

        tracking?(src, true)
      end

      def tracking?(src, include_badge = false)
        if src.ascii_only?
          q = src.index("?")
          if q
            return src.match?(TRACKING) || (include_badge && src.match?(BADGE)) if src.index("/", q)

            sl = src.rindex("/", q)
          else
            sl = src.rindex("/")
          end
          bs = sl ? sl + 1 : 0
          b0 = src.getbyte(bs)
          if b0
            b0_lc = b0 | 32
            return true if (b0_lc == 112 || b0_lc == 115 || b0_lc == 98 || b0_lc == 116 || b0_lc == 99 || b0 == 49) &&
                           src.match?(TRACKING_BASE, bs)
          end
          return true if src.match?(TRACKING_PLACEHOLDER_HINT, bs) && src.match?(TRACKING_PLACEHOLDER, bs)

          if include_badge
            src.match?(TRACKING_DIR_OR_BADGE_HINT) && src.match?(TRACKING_DIR_OR_BADGE)
          else
            src.match?(TRACKING_DIR)
          end
        else
          src.match?(TRACKING) || (include_badge && src.match?(BADGE))
        end
      end

      def pixels(value)
        if value.is_a?(String)
          len = value.bytesize
          return nil if len.zero?

          b0 = value.getbyte(0)
          if b0 >= 48 && b0 <= 57
            blast = value.getbyte(len - 1)
            if blast >= 48 && blast <= 57
              i = 1
              while i < len
                b = value.getbyte(i)
                return nil if b < 48 || b > 57

                i += 1
              end
              return value.to_i
            end
          end
          return value.strip.match?(/\A\d+(?:px)?\z/) ? value.to_i : nil
        end
        value.to_s.strip.match?(/\A\d+(?:px)?\z/) ? value.to_i : nil
      end

      # WordPress and Twitter render emoji as images; the alt is the emoji.
      def emoji?(node, alt, cls = node["class"])
        (cls && cls.match?(/emoji|wp-smiley/)) || (alt.length.between?(1, 8) && alt.match?(EMOJI))
      end

      # Wikipedia's math fallback images carry the TeX source as alt text.
      def tex(alt)
        tex = Text.tex(alt.sub(/\A\{\\displaystyle\s*(.*)\}\z/m, '\1'))
        tex.empty? ? "" : "$#{tex}$"
      end

      def video_page(src)
        id = src[%r{youtube(?:-nocookie)?\.com/embed/([\w-]{6,})}, 1]
        id ? "https://www.youtube.com/watch?v=#{id}" : src
      end
    end
  end
end
