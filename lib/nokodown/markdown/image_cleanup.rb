# frozen_string_literal: true

module Nokodown
  module Markdown
    # The last step of Cleanup: removes redundant images and repeats of an
    # image anywhere on the page. Run earlier, it would leave a heading whose
    # section held only an image for drop_empty_sections to take.
    class ImageCleanup
      # Markup as Inline writes it: "](" in the alt is escaped, and the
      # destination's parentheses are balanced or percent-encoded. One pattern
      # for every image keeps the cost linear on pages with thousands; the
      # rare URL with nested parentheses is not matched, so its image stays.
      IMAGE = /!\[(?:\\.|[^\\\[\]\n]++|\[(?:\\.|[^\\\[\]\n]++)*\])*\]\((?:[^()\s]++|\([^()\s]*\))*\)/.freeze
      DESTINATION = /\]\(((?:[^()\s]++|\([^()\s]*\))*)\)/.freeze
      # An image linked as a whole ("[![alt](src)](href)"), which goes with
      # it; the image is the first group.
      LINKED_IMAGE = /\[(#{IMAGE.source})#{DESTINATION.source}/.freeze
      IMAGE_AT_BYTES = Regexp.new("\\G#{IMAGE.source}".b, Regexp::NOENCODING).freeze
      LINKED_IMAGE_AT_BYTES = Regexp.new("\\G#{LINKED_IMAGE.source}".b, Regexp::NOENCODING).freeze
      BANG_OPEN_BYTES = "![".b.freeze
      DEST_OPEN_BYTES = "](".b.freeze
      NEWLINE_BYTE = "\n".b.freeze
      BACKSLASH_BYTE = "\\".b.freeze
      LBRACKET_BYTE = "[".b.freeze
      RBRACKET_BYTE = "]".b.freeze
      # A line with nothing but list or quote markers, nested lists included.
      BARE_LINE = /\A(?:\s|>|[-*+]|\d+\.)*\z/.freeze
      LIST_MARKER = /\A *(?:[-*+]|\d+\.) /.freeze
      LIST_MARKERS = /\A *(?:(?:[-*+]|\d+\.) )+/.freeze
      # The indentation and markers before a line's text.
      LINE_PREFIX = /\A(?: |>|(?:[-*+]|\d+\.) )*/.freeze
      # Text starts a line with ``` only to open a code span, closed later on
      # the line (Text.escape_line_starts), so a run with no backtick after
      # it is the fence of a code block nested in a list or a quote.
      FENCE = /#{LINE_PREFIX.source}(`{3,})(?=[^`]*\z)/.freeze

      def initialize(images)
        @images = images
        # Image URL => @text_lines when its last copy was written.
        @seen = nil
        @text_lines = 0
      end

      def call(blocks)
        @linked = if @images.each_value.any? { |img| img.redundant && img.targets && !img.targets.empty? }
                    linked_pages(blocks)
                  end
        @seen = {}
        @text_lines = 0
        out = []
        blocks.each do |block|
          if block.kind == :code || !block.text.include?("![")
            @text_lines += 1
            out << block
            next
          end

          text = without_images(block.text)
          if text.equal?(block.text) || text == block.text
            out << block
            next
          end

          block.text = text
          out << block if text.match?(Cleanup::WORD_ALNUM) && !Cleanup.noise?(block)
        end
        out
      end

      private

      # Pages the final Markdown still links to in words: a linked image
      # does not make itself redundant.
      def linked_pages(blocks)
        pages = {}
        blocks.each do |block|
          next if block.kind == :code

          text = block.text
          next unless text.include?("](") && text.include?(")")

          text = text.gsub(LINKED_IMAGE, "") if text.include?("[![")
          enc = text.encoding
          bytes = text.b
          len = bytes.bytesize
          pos = 0
          while (idx = bytes.index(DEST_OPEN_BYTES, pos))
            j = idx + 2
            depth = 0
            ok = false
            hash = nil
            while j < len
              b = bytes.getbyte(j)
              if b == 41
                if depth == 0
                  ok = true
                  break
                end
                depth = 0
              elsif b == 40
                break if depth != 0

                depth = 1
              elsif b == 35 && hash.nil?
                hash = j
              elsif b == 32 || (b >= 9 && b <= 13)
                break
              end
              j += 1
            end
            if ok
              page_end = hash || j
              page_end -= 1 if page_end > idx + 2 && bytes.getbyte(page_end - 1) == 47
              page = bytes.byteslice(idx + 2, page_end - idx - 2)
              page.force_encoding(enc) unless page.encoding == enc
              pages[page] = true
              pos = j + 1
            else
              pos = idx + 2
            end
          end
        end
        pages
      end

      def without_images(text)
        unless text.include?("\n")
          if (img = @images[text]) && standalone_match?(text, img)
            return standalone_image_result(text, img)
          end
          kept = line_without_images(text)
          return "" if kept != text && slice_bare_line?(kept, 0, kept.bytesize) == false

          b0 = kept.getbyte(0)
          return kept if b0 && b0 > 32 && kept.getbyte(-1) > 32

          return kept.strip
        end

        if text.include?("```")
          lines = with_code_flags(text.split("\n")).map do |line, code|
            if code
              @text_lines += 1
              next [line, line, true]
            end
            [line, line_without_images(line), false]
          end
          return squeeze(drop_bare_lines(lines)).strip
        end

        without_images_multiline(text)
      end

      def slice_bare_line?(bytes, pos, lim, in_digits = false)
        return in_digits if pos >= lim

        b = bytes.getbyte(pos)
        return nil if (b >= 65 && b <= 90) || (b >= 97 && b <= 122) || b >= 128

        i = pos
        while i < lim
          b = bytes.getbyte(i)
          if b == 32 || (b >= 9 && b <= 13) || b == 62 || b == 45 || b == 42 || b == 43
            return nil if in_digits

            i += 1
          elsif b >= 48 && b <= 57
            in_digits = true
            i += 1
          elsif b == 46
            return nil unless in_digits

            in_digits = false
            i += 1
          else
            return nil
          end
        end
        in_digits
      end

      def without_images_multiline(text)
        bytes = text.b
        enc = text.encoding
        tlen = bytes.bytesize
        pos = 0
        next_bang = bytes.index(BANG_OPEN_BYTES)
        out = nil
        marker = nil
        last_empty = false
        while pos < tlen
          nl = bytes.index(NEWLINE_BYTE, pos) || tlen
          if next_bang.nil? || next_bang >= nl
            @text_lines += 1 unless slice_bare_line?(bytes, pos, nl) == false
            if out
              if pos == nl
                unless last_empty
                  out << ""
                  last_empty = true
                end
              else
                line = bytes.byteslice(pos, nl - pos)
                line.force_encoding(enc) unless line.encoding == enc
                if marker
                  line = with_marker(line, marker)
                  marker = nil
                end
                out << line
                last_empty = false
              end
            end
          else
            line = bytes.byteslice(pos, nl - pos)
            line.force_encoding(enc) unless line.encoding == enc
            kept = line_without_images(line)
            if !kept.equal?(line) && kept != line
              if out.nil?
                out = []
                p2 = 0
                while p2 < pos
                  n2 = bytes.index(NEWLINE_BYTE, p2) || pos
                  if p2 == n2
                    unless last_empty
                      out << ""
                      last_empty = true
                    end
                  else
                    prev = bytes.byteslice(p2, n2 - p2)
                    prev.force_encoding(enc) unless prev.encoding == enc
                    out << prev
                    last_empty = false
                  end
                  p2 = n2 + 1
                end
              end
              if slice_bare_line?(kept, 0, kept.bytesize) == false
                marker = pending_marker(line, marker)
              elsif kept.empty?
                unless last_empty
                  out << ""
                  last_empty = true
                end
              else
                if marker
                  kept = with_marker(kept, marker)
                  marker = nil
                end
                out << kept
                last_empty = false
              end
            elsif out
              if kept.empty?
                unless last_empty
                  out << ""
                  last_empty = true
                end
              else
                if marker
                  kept = with_marker(kept, marker)
                  marker = nil
                end
                out << kept
                last_empty = false
              end
            end
            next_bang = bytes.index(BANG_OPEN_BYTES, nl + 1) if nl < tlen
          end
          pos = nl + 1
        end
        if out.nil?
          return text.include?("\n\n\n") ? text.gsub(/\n{3,}/, "\n\n").strip : text.strip
        end

        res = out.join("\n")
        res.strip!
        res
      end

      def standalone_image_result(markup, img)
        return "" if redundant?(img)

        seen = @seen[img.url]
        @seen[img.url] = @text_lines
        return "" if seen && (markup.start_with?("![]") || seen == @text_lines)

        markup
      end

      def standalone_match?(markup, img)
        bytes = markup.b
        url = img.url
        if !url.include?("(") && !bytes.include?(BACKSLASH_BYTE) && !bytes.include?(NEWLINE_BYTE) &&
           !bytes.index(LBRACKET_BYTE, 2) &&
           bytes.index(RBRACKET_BYTE, 2) == bytes.bytesize - url.bytesize - 3 &&
           !url.include?(")") && !url.match?(/\s/)
          return true
        end

        match = IMAGE_AT_BYTES.match(bytes, 0)
        !match.nil? && match.end(0) == bytes.bytesize
      end

      # Each line, and whether it belongs to a nested code block, whose lines
      # stay as they are.
      def with_code_flags(lines)
        fence = nil
        lines.map do |line|
          run = line[FENCE, 1]
          if fence
            fence = nil if run && run.length >= fence.length
            next [line, true]
          end
          fence = run
          [line, !run.nil?]
        end
      end

      # Text that followed a removed image can now start the line, where "#"
      # or ">" would turn it into a heading or a quote.
      def line_without_images(line)
        unless line.include?("![")
          @text_lines += 1 unless slice_bare_line?(line, 0, line.bytesize) == false
          return line
        end

        if (img = @images[line]) && standalone_match?(line, img)
          return standalone_image_result(line, img)
        end

        matches, alone = scan_images(line)
        if matches.empty?
          @text_lines += 1
          return line
        end

        content = []
        removed = {}
        matches.each do |_, _, markup, img_obj|
          if redundant?(img_obj)
            removed[markup] = true
          else
            content << markup
          end
        end
        repeats(content).each { |markup| removed[markup] = true } if alone && !content.empty?
        content.each { |markup| @seen[@images[markup].url] = @text_lines }
        @text_lines += 1 unless alone
        return line if removed.empty?

        kept = (+"").force_encoding(Encoding::BINARY)
        bytes = line.b
        last = 0
        matches.each do |mb, me, markup, _|
          next unless removed[markup]

          kept << bytes.byteslice(last, mb - last) << " "
          last = me
        end
        kept << bytes.byteslice(last, bytes.bytesize - last)
        kept.force_encoding(line.encoding)
        prefix = line[LINE_PREFIX]
        prefix + Text.escape_line_starts(kept[prefix.length..].strip.squeeze(" "))
      end

      def scan_images(line)
        matches = []
        in_digits = false
        enc = line.encoding
        bytes = line.b
        len = bytes.bytesize
        pos = 0
        while (bang = bytes.index(BANG_OPEN_BYTES, pos))
          match = bang > pos && bytes.getbyte(bang - 1) == 91 ? LINKED_IMAGE_AT_BYTES.match(bytes, bang - 1) : nil
          match ||= IMAGE_AT_BYTES.match(bytes, bang)
          unless match
            in_digits = nil
            pos = bang + 2
            next
          end
          if !in_digits.nil? && match.begin(0) > pos
            in_digits = slice_bare_line?(bytes, pos, match.begin(0), in_digits)
          end
          image = match[1] || match[0]
          image.force_encoding(enc) unless image.encoding == enc
          if (img_obj = @images[image])
            matches << [match.begin(0), match.end(0), image, img_obj]
          else
            in_digits = nil
          end
          pos = match.end(0)
        end
        if !in_digits.nil? && pos < len
          in_digits = slice_bare_line?(bytes, pos, len, in_digits)
        end
        [matches, in_digits == false]
      end

      # A line with several copies of one image is a count, such as a row of
      # rating stars, and keeps them all. Otherwise a copy without alt text
      # adds nothing. One with alt text can mark its own item (an award, a
      # verified tick), so it goes only when nothing but images came since
      # the last copy, as in a logo strip shown twice.
      def repeats(content)
        urls = content.map { |markup| @images[markup].url }
        return [] if urls.uniq.size < urls.size

        content.select do |markup|
          seen = @seen[@images[markup].url]
          seen && (markup.start_with?("![]") || seen == @text_lines)
        end
      end

      # A thumbnail goes only while the Markdown still links to its page; a
      # card whose title link was dropped keeps its image.
      def redundant?(image)
        return false unless image.redundant
        return true if image.targets.nil? || image.targets.empty?

        image.targets.all? { |target| @linked.include?(target) }
      end

      # Lines left with only markers go. A list item whose first line held
      # only images starts at its next line instead.
      def drop_bare_lines(lines)
        marker = nil
        lines.filter_map do |line, kept, code|
          if kept != line && kept.match?(BARE_LINE)
            marker = pending_marker(line, marker)
            next
          end
          next [kept, code] if kept.empty?

          kept = with_marker(kept, marker) if marker
          marker = nil
          [kept, code]
        end
      end

      # One blank line where dropped lines left several, except in code.
      def squeeze(lines)
        lines.each_with_object([]) do |(line, code), kept|
          kept << line unless !code && line.empty? && kept.last == ""
        end.join("\n")
      end

      # The outermost item still waiting for its text: a bare line nested in
      # it, such as a list of thumbnails, does not take its place.
      def pending_marker(line, marker)
        return marker if marker && line.start_with?(" " * marker[LIST_MARKER].length)

        line[LIST_MARKERS] || marker
      end

      # The markers of the items the line is indented into, not deeper.
      def with_marker(line, marker)
        prefixes = marker.scan(/ *(?:[-*+]|\d+\.) /).each_with_object([]) { |piece, all| all << "#{all.last}#{piece}" }
        prefix = prefixes.reverse.find { |candidate| line.start_with?(" " * candidate.length) && !line[candidate.length..].match?(/\A\s/) }
        prefix ? prefix + line[prefix.length..] : line
      end
    end
  end
end
