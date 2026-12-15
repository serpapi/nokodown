# frozen_string_literal: true

module Nokodown
  module Markdown
    RenderedImage = Struct.new(:url, :redundant, :targets, :count)

    # Renders a run of inline nodes (text, emphasis, code, links, images) to
    # one string. Line breaks from <br> are kept as "\n".
    class Inline
      EMPHASIS = { "strong" => "**", "b" => "**", "em" => "*", "i" => "*", "del" => "~~", "s" => "~~", "strike" => "~~" }.freeze
      CODE = Set.new(%w[code kbd samp tt]).freeze
      # What could start a link, an autolink, HTML or code where a URL is
      # written as text.
      MARKUP_IN_URL = /[\[\]<>`\\]/.freeze
      BARE_PREFIX = /\A(?:https?:|www\.|mailto:)/i.freeze
      WEB_URL = %r{\A(?:https?|ftp)://}i.freeze
      BACKSLASH = "\\".ord
      LESS_THAN = "<".ord
      BACKTICK = "`".ord
      EMAIL_LOCAL_BYTES = Set.new((0..127).select { |byte| byte.chr.match?(/[#{Text::EMAIL_LOCAL}]/) }).freeze
      UNSAFE_SCHEME = /\A\s*(?:javascript|vbscript|data|tel|sms):/i.freeze
      FILE_SCHEME = /\A\s*file:/i.freeze
      FOOTNOTE_MARKER = /\A\s*(?:\[[^\]]{1,8}\]|[*†‡§]+)\s*\z/.freeze
      # Exponents are often written with the minus sign "−", not "-".
      SCRIPT_TEXT = /\A[0-9+\-−=()]+(?:,[0-9+\-−=()]+)*\z/.freeze
      SCRIPT_SOURCE = "0123456789+−=()-"
      SUPERSCRIPTS = "⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻⁼⁽⁾⁻"
      SUBSCRIPTS = "₀₁₂₃₄₅₆₇₈₉₊₋₌₍₎₋"
      # A point or a comma only between digits or letters: 10^(2.5), a_(i,j).
      SCRIPT_WORD = %r{\A(?:[\p{L}\p{N}+\-−=/()]|(?<=[\p{L}\p{N}])[.,](?=[\p{L}\p{N}]))+\z}.freeze
      SCRIPT_OPERATOR = %r{[+\-−=/]}.freeze
      GROUPED = /\A(\((?:[^()]|\g<1>)*\))\z/.freeze
      # These have characters of their own (1º, nº, Acme™); a raised o before
      # C or F is a degree (30°C).
      RAISED_LETTERS = { "o" => "º", "TM" => "™", "SM" => "℠" }.freeze
      DEGREE_UNIT = /\A\s?[CF]\b/.freeze
      # English and French endings: 21st, 1er, 2nde, XIXe.
      ORDINAL_SUFFIX = /\A(?:st|nd|rd|th|er|ers|re|res|e|es|ème|eme|nde|a|as|os|ª|do|da|ra|ro|ta|to)\z/i.freeze
      NUMBER_END = /(?:\d|\b[IVXLCDM]+)\z/.freeze
      # French titles: Mme, Mlle, Mgr.
      TITLE_SUFFIX = /\A(?:me|mes|lle|lles|gr)\z/.freeze
      PRICE_END = /(?:\p{Sc}|\b[A-Z]{3})\s?\d[\d,.]*\z/.freeze
      DOT_GROUPED = /\d\.\d{3}\z/.freeze
      MATH_BASE = /(?:\d|(?<![\p{L}\p{N}])\p{L})\z/.freeze
      PRICE_START = /\A\s?\p{Sc}/.freeze
      CENTS = /\A\d\d\z/.freeze
      ATTACHED = /[\p{L}\p{N})\]]\z/.freeze
      WORD_START = /\A[\p{L}\p{N}]/.freeze
      WORD_END = /[\p{L}\p{N}]\z/.freeze
      # ASCII characters that could behave differently when concatenated across
      # multiple text children vs rendered child-by-child.
      LEAF_UNSAFE = /[\\`*_\]<!@]/.freeze
      SPACED_ITEMS = Set.new(%w[a span label small]).freeze
      ITEM_END = /[\p{Latin}\p{Greek}\p{Cyrillic}\p{Nd}]\z/.freeze
      ITEM_START = /\A[\p{Latin}\p{Greek}\p{Cyrillic}\p{Nd}]/.freeze
      NEW_WORD = /\A[\p{Lu}\p{Nd}]/.freeze
      ONE_SMALL_LETTER = /\A\p{Ll}\z/.freeze
      ONE_LETTER = /\A\p{L}\z/.freeze
      ONE_DIGIT = /\A\p{Nd}\z/.freeze
      DIGITS = /\A\p{Nd}+\z/.freeze
      LETTER_END = /\p{L}\z/.freeze
      LETTER_START = /\A\p{L}/.freeze
      RUN_TAGS = Set.new(%w[span label small]).freeze
      RUN_WRAPPERS = 3
      RUN_WORD = /[\p{L}\p{N}]/.freeze
      RUN_EDGE = /\A[[:space:]]|[[:space:]]\z/.freeze
      ASCII_LEAF_SPECIAL = /[\t\n\r\f\v\\`*_\]<!@]|  /.freeze

      # Absolute URL worth linking to, or nil for in-page anchors, links to
      # the page itself, scripts, phone numbers and files on the author's
      # computer. A player may play the page itself or a local file: its
      # link is all that names it.
      def self.link_url(href, urls, player: false)
        urls.link_url(href, player: player)
      end

      # redundant_images: RedundantImages#call.
      def initialize(urls, images:, links:, redundant_images: {})
        @urls = urls
        @images = images
        @links = links
        @redundant_images = redundant_images
        @redundant_has_str = !redundant_images.empty? && redundant_images.each_key.any? { |k| !k.is_a?(Integer) }
        @rendered_images = {}
        @emphasis = Hash.new(0)
        @in_heading = false
        @in_link = false
        @link_images = nil
        @running_children = nil
        @f_names = nil
        @f_sub_end = nil
        @f_removed = nil
        @f_nodes = nil
        @f_chars = nil
        @f_classes = nil
        @f_has_tmpl = false
        @f_lazy_keys = false
      end

      def use_stats(stats)
        @f_nodes = stats.nodes
        @f_names = stats.names_arr
        @f_chars = stats.chars_arr
        @f_classes = stats.classes_arr
        @f_sub_end = stats.subtree_end
        @f_removed = stats.removed_arr
        @f_has_tmpl = stats.has_template
        @f_lazy_keys = stats.lazy_keys
      end

      # Markup of every image written, for Cleanup to drop redundant images
      # and repeats.
      attr_reader :rendered_images, :backslash_fence

      # Notes whether the text ends with code that ends with a backslash, for
      # the element around it (see #append).
      def render(nodes, heading: false)
        return render_one(nodes[0], heading: heading) if nodes.size == 1

        outer = @in_heading
        @in_heading ||= heading
        out = nil
        backslash_fence = false
        i = 0
        len = nodes.size
        while i < len
          piece = node_text(nodes[i])
          unless piece.empty?
            if out.nil?
              out = piece.frozen? ? +piece : piece
            else
              append(out, piece, backslash_fence)
            end
            backslash_fence = @backslash_fence
          end
          i += 1
        end
        @backslash_fence = backslash_fence
        out || +""
      ensure
        @in_heading = outer
      end

      def render_children(parent, heading = false, idx = nil)
        if idx
          se = @f_sub_end[idx]
          return leaf_render_text(parent) if se == idx

          if heading && !@f_has_tmpl
            f_sub_end = @f_sub_end
            f_rem = @f_removed
            k = idx + 1
            k = f_sub_end[k] + 1 while k <= se && f_rem && f_rem[k]
            if k <= se
              nxt = f_sub_end[k] + 1
              nxt = f_sub_end[nxt] + 1 while nxt <= se && f_rem && f_rem[nxt]
              if nxt > se && (@f_chars[k] || 0) == (@f_chars[idx] || 0)
                return render_single_element(k, @f_nodes[k], true)
              end
            end
          end
        end

        child = parent.child
        if child.nil?
          @backslash_fence = false
          return +""
        end
        sib = child.next_sibling
        if sib.nil?
          type = child.type
          if type == Stats::TEXT_NODE || type == Stats::CDATA_NODE
            @backslash_fence = false
            return Text.render_text!(child.content)
          end
          if idx && type == Stats::ELEMENT_NODE
            f_sub_end = @f_sub_end
            f_rem = @f_removed
            k = idx + 1
            k = f_sub_end[k] + 1 while k <= se && f_rem && f_rem[k]
            return render_single_element(k, child, heading)
          end
          if type != Stats::ELEMENT_NODE
            @backslash_fence = false
            return +""
          end
        end
        render_children_nonempty(child, heading, sib, idx, se)
      end

      def element_piece(node, name, idx = nil)
        @backslash_fence = false
        case name
        when "a" then link(node, idx)
        when "span" then render_children(node, false, idx)
        when "strong", "b" then emphasis(node, "**", idx)
        when "em", "i" then emphasis(node, "*", idx)
        when "br" then "\n"
        when "img" then image(node, idx)
        when "code", "kbd", "samp", "tt" then code_span(node)
        when "del", "s", "strike" then emphasis(node, "~~", idx)
        when "sup", "sub" then script(node, idx)
        when "wbr" then ""
        when "video", "audio" then media(node)
        when "q" then "\"#{render_children(node, false, idx)}\""
        when "math" then math(node)
        when "input" then node.key?("checked") ? "[x] " : "[ ] "
        else
          text = render_children(node, false, idx)
          Dom::BLOCK.include?(name) ? " #{text} " : text
        end
      end

      def leaf_render_text(node)
        raw = node.content
        if raw.empty?
          @backslash_fence = false
          return raw
        end
        if raw.ascii_only?
          unless raw.match?(ASCII_LEAF_SPECIAL)
            @backslash_fence = false
            return raw
          end
          unless raw.match?(LEAF_UNSAFE)
            @backslash_fence = false
            raw.tr!(Dom::ASCII_SPACES, " ")
            raw.squeeze!(" ")
            return raw
          end
        elsif !raw.match?(LEAF_UNSAFE)
          @backslash_fence = false
          return Text.collapse!(raw)
        end
        child = node.child
        if child && child.next_sibling.nil?
          type = child.type
          if type == Stats::TEXT_NODE || type == Stats::CDATA_NODE
            @backslash_fence = false
            return Text.render_text!(child.content)
          end
        end
        render_children(node)
      end

      def render_single_element(k, child, heading)
        outer = @in_heading
        @in_heading ||= heading
        piece = element_piece(child, @f_names[k], k)
        piece.frozen? ? +piece : piece
      ensure
        @in_heading = outer
      end

      def link_url(href, player: false)
        Inline.link_url(href, @urls, player: player)
      end

      # Pieces written side by side must not join into Markdown that neither
      # holds: a code span's closing fence and a backtick after it would read
      # as one longer run, so a space goes between them. Text escapes its
      # backticks, so a backtick after a backslash is text and stays next to
      # code, unless it closes code that ends with a backslash ("`C:\\`"),
      # which the string cannot tell apart and is noted instead. A "<" that
      # would open an autolink or a tag, a "!" before "[" and a "]" before
      # "(" are escaped, unless the next piece is a web URL written as text,
      # which "<" and ">" around it mean to link. The string is changed only
      # at its end, in bytes, so a long non-ASCII run is not rescanned.
      def append(out, piece, backslash_fence)
        last = out.getbyte(-1)
        if last == BACKTICK
          out << " " if piece.getbyte(0) == BACKTICK && (backslash_fence || unescaped?(out, out.bytesize - 1))
        elsif last == LESS_THAN
          if piece.match?(Text::AUTOLINK_AFTER) && !piece.match?(WEB_URL) && unescaped?(out, out.bytesize - 1)
            escape_from(out, out.bytesize - 1)
          end
        elsif last == 33
          escape_from(out, out.bytesize - 1) if piece.getbyte(0) == 91 && unescaped?(out, out.bytesize - 1)
        elsif last == 93
          escape_from(out, out.bytesize - 1) if piece.getbyte(0) == 40 && unescaped?(out, out.bytesize - 1)
        end
        escape_email_opener(out) if piece.include?("@") && piece.match?(Text::EMAIL_END)
        out << piece
      end

      def separate_items?(left, left_name, right, name)
        return false unless left_name == name && SPACED_ITEMS.include?(name)

        linked = name == "a" && (href = right["href"]) && (other = left["href"])
        return false if linked && href == other

        unless linked
          classes = right["class"]
          return false if classes.nil? || classes.empty? || classes != left["class"]
        end
        before = left.content
        after = right.content
        return false unless before.match?(ITEM_END) && after.match?(ITEM_START)
        return false if one_word?(before, after, linked)
        return true if linked
        return !one_name_or_number?(before, after) if after.match?(NEW_WORD)

        separate_links?(left, right)
      end

      def running_text?(parent)
        from = nil
        RUN_WRAPPERS.times do
          return false unless parent&.element?

          first, second = running_children(parent)
          return true if second || (first && first != from)
          return false unless Boilerplate::PHRASING.include?(parent.name)

          from = parent
          parent = parent.parent
        end
        false
      end

      def running_children(parent)
        memo = (@running_children ||= Dom::NodeMap.new)
        found = memo.fetch(parent, nil)
        return found if found

        found = []
        child = parent.child
        while child && found.size < 2
          type = child.type
          if type == Stats::TEXT_NODE || type == Stats::CDATA_NODE
            found << child if child.content.match?(RUN_WORD)
          elsif type == Stats::ELEMENT_NODE && RUN_TAGS.include?(child.name)
            content = child.content
            found << child if content.match?(RUN_EDGE) && content.match?(RUN_WORD)
          end
          child = child.next_sibling
        end
        memo[parent] = found
      end

      private

      def render_one(node, heading: false)
        outer = @in_heading
        @in_heading ||= heading
        piece = node_text(node)
        piece.frozen? ? +piece : piece
      ensure
        @in_heading = outer
      end

      def render_children_nonempty(child, heading, first_sib = false, idx = nil, se = nil)
        outer = @in_heading
        @in_heading ||= heading
        if idx
          f_names = @f_names
          f_sub_end = @f_sub_end
          f_rem = @f_removed
          next_k = idx + 1
        end

        out = nil
        backslash_fence = false
        item = nil
        item_name = nil
        running = nil
        name = nil
        use_first_sib = first_sib != false
        while child
          type = child.type
          if type == Stats::TEXT_NODE || type == Stats::CDATA_NODE
            @backslash_fence = false
            piece = Text.render_text!(child.content)
            item = nil
          elsif type == Stats::ELEMENT_NODE
            if idx
              next_k = f_sub_end[next_k] + 1 while next_k <= se && f_rem && f_rem[next_k]
              cur_k = next_k
              next_k = f_sub_end[cur_k] + 1
              name = f_names[cur_k]
              piece = element_piece(child, name, cur_k)
            else
              name = child.name
              piece = element_piece(child, name)
            end
          else
            piece = ""
          end
          unless piece.empty?
            element = type == Stats::ELEMENT_NODE
            if out.nil?
              out = piece.frozen? ? +piece : piece
            else
              if item && element && separate_items?(item, item_name, child, name)
                running = running_text?(child.parent) if running.nil?
                out << " " unless running
              end
              append(out, piece, backslash_fence)
            end
            backslash_fence = @backslash_fence
            item = element ? child : nil
            item_name = name
          end
          item = nil if item && name == "wbr" && type == Stats::ELEMENT_NODE
          if use_first_sib
            child = first_sib
            use_first_sib = false
          else
            child = child.next_sibling
          end
        end
        @backslash_fence = backslash_fence
        out || +""
      ensure
        @in_heading = outer
      end

      def one_word?(before, after, linked)
        return true if before.match?(ONE_SMALL_LETTER) || after.match?(ONE_SMALL_LETTER)
        return false if linked
        return true if after.match?(ONE_DIGIT) && before.match?(LETTER_END)

        before.match?(ONE_DIGIT) && after.match?(LETTER_START)
      end

      def one_name_or_number?(before, after)
        before.match?(ONE_LETTER) || (before.match?(DIGITS) && after.match?(DIGITS))
      end

      def separate_links?(left, right)
        first = only_link(left)
        second = first && only_link(right)
        !second.nil? && first["href"] != second["href"]
      end

      def only_link(item)
        link = item.first_element_child
        link if link && link.name == "a" && link.key?("href") && link.next_element.nil? && link.content == item.content
      end

      def wrap_emphasis(content, marker)
        b0 = content.getbyte(0)
        return content if b0.nil?

        blast = content.getbyte(-1)
        if b0 > 32 && b0 < 128 && blast > 32 && blast < 128
          has_alnum = (b0 >= 65 && b0 <= 90) || (b0 >= 97 && b0 <= 122) || (b0 >= 48 && b0 <= 57)
          return content unless has_alnum || !content.match?(/\A[^\p{L}\p{N}]*\z/)

          return "#{marker}#{content}#{marker}"
        end

        if content.ascii_only?
          len = content.bytesize
          s = 0
          s += 1 while s < len && ((b = content.getbyte(s)) == 32 || (b >= 9 && b <= 13))
          return content if s == len

          e = len
          e -= 1 while e > s && ((b = content.getbyte(e - 1)) == 32 || (b >= 9 && b <= 13))
          if content.getbyte(s) != 0 && content.getbyte(e - 1) != 0
            core = content.byteslice(s, e - s)
            cb0 = core.getbyte(0)
            has_alnum = (cb0 >= 65 && cb0 <= 90) || (cb0 >= 97 && cb0 <= 122) || (cb0 >= 48 && cb0 <= 57)
            return content unless has_alnum || !core.match?(/\A[^\p{L}\p{N}]*\z/)

            lead = s.zero? ? "" : content.byteslice(0, s)
            trail = e == len ? "" : content.byteslice(e, len - e)
            return "#{lead}#{marker}#{core}#{marker}#{trail}"
          end
        end

        core = content.strip
        return content if core.empty? || core.match?(/\A[^\p{L}\p{N}]*\z/)

        "#{content[/\A\s*/]}#{marker}#{core}#{marker}#{content[/\s*\z/]}"
      end

      def format_link(node, content, images)
        b0 = content.getbyte(0)
        if b0.nil?
          leading = ""
          trailing = ""
          text = content
        else
          blast = content.getbyte(-1)
          if b0 > 32 && b0 < 128 && blast > 32 && blast < 128
            leading = ""
            trailing = ""
            text = content.include?("\n") || content.include?("  ") ? Text.single_line!(content) : content
          else
            if content.ascii_only?
              leading = b0 == 32 || (b0 >= 9 && b0 <= 13) ? " " : ""
              trailing = blast == 32 || (blast >= 9 && blast <= 13) ? " " : ""
            else
              leading = content.match?(/\A\s/) ? " " : ""
              trailing = content.match?(/\s\z/) ? " " : ""
            end
            text = Text.single_line!(content)
          end
        end
        if text.empty?
          return "" if images.nil?

          href = node["href"]
          href.freeze if href
          rendered = linked_images(images, href || "")
          return rendered.empty? ? "" : "#{leading}#{rendered}#{trailing}"
        end

        markup = if Cleanup.link_noise?(text)
                   ""
                 elsif !@links || @in_link
                   text
                 else
                   href = node["href"]
                   href.freeze if href
                   url = link_url(href || "")
                   if !url
                     text
                   elsif same_as_url?(text, url) && !url.match?(MARKUP_IN_URL)
                     url
                   else
                     "[#{Text.link_text(text)}](#{Text.destination(url)})"
                   end
                 end
        rendered = if images.nil?
                     markup
                   elsif markup.empty?
                     images.join(" ")
                   else
                     images << markup
                     images.join(" ")
                   end
        return "" if rendered.empty?
        return rendered if leading.empty? && trailing.empty?

        "#{leading}#{rendered}#{trailing}"
      end

      # An email address can run over pieces: "<0" then "`@h.co>`", and over
      # code spans, which it would outrank if it started first. Walks back
      # over its local part only, from fence to fence, so a "<" inside a
      # closed code span, which is literal there, is left as it is.
      def escape_email_opener(out)
        at = out.bytesize - 1
        fence = nil
        while at >= 0
          byte = out.getbyte(at)
          if byte == BACKTICK
            start = at
            start -= 1 while start.positive? && out.getbyte(start - 1) == BACKTICK
            return if fence.nil? && start.positive? && out.getbyte(start - 1) == BACKSLASH

            length = at - start + 1
            fence = fence ? (fence == length ? nil : fence) : length
            at = start - 1
          elsif EMAIL_LOCAL_BYTES.include?(byte)
            at -= 1
          else
            break
          end
        end
        escape_from(out, at) if fence.nil? && at >= 0 && out.getbyte(at) == LESS_THAN && unescaped?(out, at)
      end

      # Whether no backslash escapes the byte at `at`.
      def unescaped?(string, at)
        index = at - 1
        index -= 1 while index >= 0 && string.getbyte(index) == BACKSLASH
        (at - 1 - index).even?
      end

      # A backslash before the ASCII tail that starts at byte `at`.
      def escape_from(out, at)
        tail = out.byteslice(at, out.bytesize - at)
        out.chomp!(tail)
        out << "\\" << tail
      end

      # An element's text ends with the code that ends its last inline text,
      # if any, so the note of the last #render or #code_span in it holds.
      def node_text(node)
        @backslash_fence = false
        type = node.type
        if type == Stats::TEXT_NODE || type == Stats::CDATA_NODE
          Text.render_text!(node.content)
        elsif type == Stats::ELEMENT_NODE
          element_piece(node, node.name)
        else
          ""
        end
      end

      # Headings are bold already; nested emphasis of the same kind is dropped.
      def emphasis(node, marker, idx = nil)
        return render_children(node, false, idx) if @emphasis[marker].positive? || (@in_heading && marker == "**")

        if idx && @f_sub_end[idx] == idx
          content = leaf_render_text(node)
        elsif idx
          @emphasis[marker] += 1
          content = render_children(node, false, idx)
          @emphasis[marker] -= 1
        else
          child = node.child
          sib = child&.next_sibling
          if child && sib.nil? && (child.type == Stats::TEXT_NODE || child.type == Stats::CDATA_NODE)
            @backslash_fence = false
            content = Text.render_text!(child.content)
          else
            @emphasis[marker] += 1
            content = child ? render_children_nonempty(child, false, sib) : +""
            @emphasis[marker] -= 1
          end
        end
        wrap_emphasis(content, marker)
      end

      def code_span(node)
        text = Text.collapse!(node.content)
        b0 = text.getbyte(0)
        return "" if b0.nil?

        blast = text.getbyte(-1)
        if b0 > 32 && b0 < 128 && blast > 32 && blast < 128
          span = Text.code_span(text)
          @backslash_fence = span.getbyte(0) == BACKTICK && span.end_with?("\\`")
          return span
        end

        core = text.strip
        return " " if core.empty?

        span = Text.code_span(core)
        trailing = text[/\s*\z/]
        @backslash_fence = trailing.empty? && span.start_with?("`") && span.end_with?("\\`")
        "#{text[/\A\s*/]}#{span}#{trailing}"
      end

      # Images inside a link with text are written before it rather than
      # inside its text. A link made only of images links each of them.
      def link(node, idx = nil)
        if idx && @f_sub_end[idx] == idx
          content = leaf_render_text(node)
          images = nil
        elsif idx
          outer_images = @link_images
          outer_link = @in_link
          @link_images = nil
          @in_link = true
          content = render_children(node, false, idx)
          images = @link_images
          @link_images = outer_images
          @in_link = outer_link
        else
          child = node.child
          sib = child&.next_sibling
          if child && sib.nil? && (child.type == Stats::TEXT_NODE || child.type == Stats::CDATA_NODE)
            @backslash_fence = false
            content = Text.render_text!(child.content)
            images = nil
          else
            outer_images = @link_images
            outer_link = @in_link
            @link_images = nil
            @in_link = true
            content = child ? render_children_nonempty(child, false, sib) : +""
            images = @link_images
            @link_images = outer_images
            @in_link = outer_link
          end
        end
        format_link(node, content, images)
      end

      def linked_images(images, href)
        url = @links && !@in_link && link_url(href)
        return images.join(" ") unless url

        images.map { |image| "[#{image}](#{Text.destination(url)})" }.join(" ")
      end

      def same_as_url?(text, url)
        unless text.include?("\\")
          # bare() removes at most "https://www.mailto:/" (21 bytes with U+017F).
          td = text.bytesize - url.bytesize
          return false if td > 21 || td < -21
          return false if text.include?(" ") && !url.include?(" ")

          tb = text.getbyte(-1)
          ub = url.getbyte(-1)
          if tb && ub
            ti = tb == 47 ? text.bytesize - 2 : text.bytesize - 1
            ui = ub == 47 ? url.bytesize - 2 : url.bytesize - 1
            if ti >= 21 && ui >= 21
              tb = text.getbyte(ti)
              ub = url.getbyte(ui)
              return false if tb != ub
            end
          end
          return bare(text) == bare(url)
        end
        bare(text.delete("\\")) == bare(url)
      end

      # Most link texts start with none of the prefixes, and one search
      # for all of them spares the three substitutions.
      def bare(url)
        return url.chomp("/") unless url.match?(BARE_PREFIX)

        url.sub(%r{\Ahttps?://}i, "").sub(/\Awww\./i, "").sub(/\Amailto:/i, "").chomp("/")
      end

      def surround_like(original, rendered)
        return rendered if rendered.empty?

        leading = original.match?(/\A\s/) ? " " : ""
        trailing = original.match?(/\s\z/) ? " " : ""
        "#{leading}#{rendered}#{trailing}"
      end

      def image(node, idx = nil)
        raw_alt = node["alt"]
        alt = raw_alt.nil? || raw_alt.empty? ? "" : Dom.squish(raw_alt)
        cls = idx ? @f_classes[idx] : node["class"]
        return Image.tex(alt) if cls && cls.include?("mwe-math-fallback-image")
        return Text.escape(alt) if Image.emoji?(node, alt, cls)
        return "" if !@images || @in_heading

        src = Image.source(node, @urls)
        return "" if src.nil? || Image.decorative?(node, src, alt)

        markup = "![#{Text.link_text(Text.escape(alt))}](#{Text.destination(src)})"
        record(markup, src, node, idx)
        return markup unless @in_link

        (@link_images ||= []) << markup
        ""
      end

      # Players link to the file they play, labelled with their title, which
      # is escaped like any text.
      def media(node)
        url = link_url(node["src"].to_s, player: true)
        return "" if url.nil? || !@links || @in_link

        title = Dom.squish(node["title"].to_s)
        "[#{title.empty? ? node.name.capitalize : Text.label(title)}](#{Text.destination(url)})"
      end

      # An image is redundant only if every copy of it is. Targets are the
      # pages whose text links make its thumbnail copies redundant.
      def record(markup, src, node, idx = nil)
        if @redundant_images.empty?
          image = @rendered_images[markup]
          if image
            image.redundant = false
            image.count += 1
          else
            @rendered_images[markup] = RenderedImage.new(src, false, nil, 1)
          end
          return
        end
        image = @rendered_images[markup]
        if image
          image.count += 1
        else
          image = (@rendered_images[markup] = RenderedImage.new(src, true, nil, 1))
        end
        if idx && @redundant_images.key?(idx)
          target = @redundant_images[idx]
        elsif idx && !@redundant_has_str
          image.redundant = false
          target = nil
        else
          key = @f_lazy_keys ? node[Dom::FUSED_KEY] : Dom.key(node)
          if key && @redundant_images.key?(key)
            target = @redundant_images[key]
          elsif (key = Dom.key(node)) && @redundant_images.key?(key)
            target = @redundant_images[key]
          else
            image.redundant = false
            target = nil
          end
        end
        (image.targets ||= Set.new) << target if target
      end

      # Markdown has no superscript, and "2attempt" is wrong. Digits and signs
      # have Unicode forms (10⁶, H₂O); other raised and lowered words get a
      # caret or an underscore (x^n, a_n). Footnote markers such as [1],
      # symbols such as ® and small print read fine as plain text. The plain
      # text decides, so 2<sup><i>p</i></sup> is 2^p like 2<sup>p</sup>.
      def script(node, idx = nil)
        text = render_children(node, false, idx)
        core = Text.collapse!(node.content)
        core.strip!
        return text if core.empty? || core.match?(FOOTNOTE_MARKER) || node.at_css_impl(":is(a, img, math)")

        before = text_before(node) + text[/\A\s*/]
        after = text[/\s*\z/] + adjacent(node, :next_sibling)&.content.to_s
        return nested_script(node, text, core, before, after) if node.at_css_impl(":is(sup, sub)")

        marked = node.name == "sup" ? superscript(core, before, after, text_before(node, skip_blank: true)) : subscript(node, core, before, after)
        marked ? surround_like(text, marked) : unmarked(text, core, before, after)
      end

      def nested_script(node, text, core, before, after)
        return unmarked(text, core, before, after) unless before.match?(MATH_BASE)

        surround_like(text, "#{node.name == 'sup' ? '^' : subscript_mark(node, before)}(#{text.strip})")
      end

      # Glued on, a raised or lowered word would merge with the words around
      # it: Smitha, b for Smith<sup>a, b</sup>, aNote for <sup>a</sup>Note.
      def unmarked(text, core, before, after)
        leading = before.match?(ATTACHED) && core.match?(WORD_START) ? " " : ""
        trailing = core.match?(WORD_END) && after.match?(WORD_START) ? " " : ""
        "#{leading}#{text}#{trailing}"
      end

      # Text of the node before, with the one before that when it is a bare
      # amount (<sup>$</sup>549<sup>99</sup>).
      def text_before(node, skip_blank: false)
        previous = adjacent(node, :previous_sibling)
        previous = filled(previous) if skip_blank
        before = previous&.content.to_s
        return before unless before.match?(/\A[\d,.]+\z/)

        earlier = adjacent_non_comment(previous, :previous_sibling)
        earlier = filled(earlier) if skip_blank
        "#{earlier&.content}#{before}"
      end

      def filled(node)
        while node && node.text? && node.content.strip.empty?
          prev = adjacent_non_comment(node, :previous_sibling)
          break unless prev

          node = prev
        end
        node
      end

      # The node right before or after this one, looking past inline wrappers
      # that it opens or closes (21<span><sup>st</sup></span>).
      def adjacent(node, direction)
        loop do
          sib = adjacent_non_comment(node, direction)
          return sib if sib
          return nil unless inline_parent?(node)

          node = node.parent
        end
      end

      def adjacent_non_comment(node, direction)
        sib = node.public_send(direction)
        sib = sib.public_send(direction) while sib && sib.type == Stats::COMMENT_NODE
        sib
      end

      def inline_parent?(node)
        parent = node.parent
        parent&.element? && !Dom::BLOCK.include?(parent.name)
      end

      # Cents and ordinals are raised only for looks: $549.99, 21st, XIXe. A
      # badge after a space (Feature <sup>NEW</sup>) is not an exponent.
      def superscript(core, before, after, amount)
        return cents(core, amount) if core.match?(CENTS) && price?(amount, after)
        return core.tr(SCRIPT_SOURCE, SUPERSCRIPTS) if core.match?(SCRIPT_TEXT)
        return core if plain_suffix?(core, before)

        raised_letter(core, after) || ("^#{grouped(core, after)}" if expression?(core) && math_base?(core, before))
      end

      def math_base?(core, before)
        before.match?(MATH_BASE) || (before.match?(/\)\z/) && core.match?(/[\d+\-−=\/]/))
      end

      # A lowered word is an index only when it hangs off the word before it.
      def subscript(node, core, before, after)
        return core.tr(SCRIPT_SOURCE, SUBSCRIPTS) if core.match?(SCRIPT_TEXT)

        return unless expression?(core) && before.match?(ATTACHED)

        "#{subscript_mark(node, before)}#{grouped(core, after)}"
      end

      def subscript_mark(node, before)
        previous = adjacent(node, :previous_sibling)
        marked = previous&.element? && (EMPHASIS.key?(previous.name) || CODE.include?(previous.name))
        before.match?(WORD_END) && !marked ? "_" : "\\_"
      end

      # $549<sup>99</sup>, <sup>$</sup>549<sup>99</sup> and 549<sup>99</sup> €.
      def price?(before, after)
        before.match?(PRICE_END) || (before.match?(/\d,?\z/) && after.match?(PRICE_START))
      end

      # €12,<sup>99</sup> has its decimal comma already.
      def cents(core, before)
        return core if before.end_with?(",")

        before.match?(DOT_GROUPED) ? ",#{core}" : ".#{core}"
      end

      def plain_suffix?(core, before)
        (core.match?(ORDINAL_SUFFIX) && before.match?(NUMBER_END)) || (core.match?(TITLE_SUFFIX) && before.match?(/\bM\z/))
      end

      def raised_letter(core, after)
        return "°" if core == "o" && after.match?(DEGREE_UNIT)

        RAISED_LETTERS[core] || RAISED_LETTERS[core.upcase]
      end

      # Spaces count only around operators (n - 1), so small print is not an
      # expression.
      def expression?(core)
        compact = core.delete(" ")
        compact.match?(SCRIPT_WORD) && (compact == core || compact.match?(SCRIPT_OPERATOR))
      end

      # 2^n-1 would read as 2^n minus 1, 2^2n as 2^2 times n, e^(a)(b) as
      # e^(a) times (b), and x_iy_i as x with the index iy_i.
      def grouped(core, after)
        return core if core.match?(GROUPED)
        return core if (core.length == 1 || core.match?(/\A\p{L}+\z/)) && !after.match?(WORD_START)

        "(#{core})"
      end

      def math(node)
        annotation = node.css("annotation").find { |a| a["encoding"].to_s.include?("tex") }
        tex = (annotation&.content || node["alttext"]).to_s.strip
        return Text.escape(Text.collapse(node.content).strip) if tex.empty?

        tex = Text.tex(tex)
        node["display"] == "block" ? "$$#{tex}$$" : "$#{tex}$"
      end
    end
  end
end
