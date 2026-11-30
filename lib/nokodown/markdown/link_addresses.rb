# frozen_string_literal: true

require "strscan"

module Nokodown
  module Markdown
    # A page links one name to one address again and again: an author under
    # each post, a store beside each of its products. The address is written
    # at the first of those links, and the later ones keep only their text.
    # A link with other text keeps its address, and so does a text the page
    # links to another address anywhere ("Official site"). A link stays
    # where its text alone would read otherwise: beside another link, run
    # into the text around it, opening its line like a block marker, or
    # holding brackets or a URL, and where a block of nothing else would
    # read as noise. A text a table, figure, caption or gallery links keeps
    # its links, and so does content found inside one or right below an
    # image or a table; code is left as it is.
    module LinkAddresses
      LINK_TEXT = /(?:[^\\\[\]\n]++|\\.|\[(?:[^\\\[\]\n]++|\\.)*+\])*+/.freeze
      DESTINATION = /(?:[^()\s]++|\([^()\s]*+\))*+/.freeze
      LINK = /\[(#{LINK_TEXT.source})\]\((#{DESTINATION.source})\)/.freeze
      # Escapes, images and code spans are text: no link is read in them.
      IMAGE = /!\[#{LINK_TEXT.source}\]\(#{DESTINATION.source}\)/.freeze
      PLAIN = /\\.|!\[|[^\\!\[`]+/.freeze
      CODE_SPAN = /(`+)(?>[^`]+|(?!\1(?!`))`+)*+\1(?!`)/.freeze
      TEXT_MARKUP = /[\\`]|!\[/.freeze
      INLINE_MARKUP = /[\[\\*~`]/.freeze
      MARKUP = /[[:space:]*`~\\]+/.freeze
      # Text that GFM links to itself: a URL or an email address.
      URL = %r{://|\bwww\.|@[\w-]+\.\w}i.freeze
      GAP = /\A[ *_~]*\z/.freeze
      BEFORE = /(?:\A|[\s(“"'‘«])[*_~]*\z/.freeze
      AFTER = /\A[*_~]*(?:\z|[\s.,;:!?)”"'’»])/.freeze
      DELIMITER_END = /[*_~]\z/.freeze
      DELIMITER_START = /\A[*_~]/.freeze
      OPENING = /\A *(?:(?:[-*+]|\d+[.)]|>) +)*\z/.freeze
      LINKS = %w[a video audio iframe].freeze
      LINKS_XPATH = ".//a|.//video|.//audio|.//iframe"
      # Asciidoctor titles its blocks with a .title; Doxygen (.fragment) and coqdoc (div.code) write a
      # source listing as lines of text rather than as preformatted code; API docs write each member's
      # declaration as a signature (rustdoc .code-header, Sphinx .sig, Javadoc and TypeDoc *signature,
      # doc-gen4 *decl*), which a reader jumps to on its own.
      TABLES = "table, caption, figure, figcaption, [class*=caption i], [class*=gallery i], [class*=figure i], " \
               ".title, .fragment, div.code, .code-header, .sig, [class*=signature i], [class*=decl i]"
      CAPTION_CLASS = /
        caption|gallery|figure|signature|decl|(?:\A|\s)(?:title|fragment|code-header|sig)(?:\s|\z)
      /ix.freeze
      TABLE_LINKS = ".//a|ancestor-or-self::a[1]"
      SKIPPED = %i[code table].freeze
      IMAGE_ONLY = /\A\[?!\[[^\n]*\)\z/.freeze
      TABLE_ROW = /\A(?: |>|(?:[-*+]|-?\d+\.) )*\|/.freeze
      # A text without letters ("5", "†") names nothing without its address, as a citation number.
      LETTER = /\p{L}/.freeze
      # A line that reads as a declaration ("get(TemporalField field)", "decode :: ByteString -> Text",
      # "Nat.rec {motive : Nat → Sort u}"):
      # a reader jumps to it on its own, whatever generator wrote it.
      DECLARATION = /[\p{L}\p{N}_]\(|::|->|=>|[→⇒]/.freeze
      BLOCK_START = /\A(?:[-+*=_#>~`|]|\d{1,9}[.)](?:\s|\z))/.freeze

      module_function

      # Whether the content links a text, without spaces or markup, to more
      # than one address. Read from the HTML, so that a render cut short
      # knows the links after the cut, and only once a text repeats.
      def ambiguous(nodes, urls)
        hrefs = nil
        Hash.new do |known, text|
          hrefs ||= link_hrefs(nodes)
          known[text] = several_addresses?(hrefs[text], urls)
        end
      end

      # Each link text => its href, or all of its hrefs once there are two.
      # A player's text ("Video" or its title) => true: the file it plays is
      # the content, so each player keeps its link. So does the text of a
      # link in or around a table, a figure, a caption or a gallery (by tag
      # or class word), which are read on their own, even where a table is
      # written as paragraphs.
      def link_hrefs(nodes)
        hrefs = {}
        nodes.each do |node|
          (LINKS.include?(node.name) ? [node] : node.xpath(LINKS_XPATH)).each do |link|
            next hrefs[key(player_text(link))] = true unless link.name == "a"

            href = link["href"].to_s
            texts(link).each { |text| add_href(hrefs, key(text), href) }
          end
          tabled = Hash.new { |seen, id| seen[id] = [] }
          (table?(node) ? [node] : node.css(TABLES)).each do |table|
            table.xpath(TABLE_LINKS).each do |link|
              id = Dom.key(link)
              next if id && tabled[id].any? { |other| other == link }

              tabled[id] << link if id
              texts(link).each { |text| hrefs[key(text)] = true }
            end
          end
        end
        hrefs
      end

      def key(text)
        text = text.downcase
        text.ascii_only? ? text.delete(" \t\n\v\f\r*`~\\") : text.gsub(MARKUP, "")
      end

      def add_href(hrefs, text, href)
        known = hrefs[text]
        if known.nil? then hrefs[text] = href
        elsif known.is_a?(String) then hrefs[text] = [known, href] unless known == href
        elsif known.is_a?(Array) then known << href
        end
      end

      def table?(node)
        %w[table caption figure figcaption].include?(node.name) || node["class"].to_s.match?(CAPTION_CLASS)
      end

      # The texts a link is written with: a link around blocks is written on
      # one of them, a heading or a paragraph, as Renderer#linked_blocks does.
      def texts(link)
        around_blocks?(link) ? block_texts(link) << link.content : [link.content]
      end

      # A link around blocks is written on one of them, a heading or a
      # paragraph, as Renderer#linked_blocks does.
      def around_blocks?(node)
        child = node.first_element_child
        while child
          name = child.name
          return true if Dom::BLOCK.include?(name) || Renderer::MEDIA.include?(name) || around_blocks?(child)

          child = child.next_element
        end
        false
      end

      # The text of each block in node, and of each run between them.
      def block_texts(node, texts = [+""])
        node.children.each do |child|
          if child.text? then texts[-1] << child.content
          elsif !child.element? then next
          elsif Dom::BLOCK.include?(child.name)
            texts << +""
            block_texts(child, texts)
            texts << +""
          else block_texts(child, texts)
          end
        end
        texts
      end

      def player_text(player)
        title = player["title"].to_s.strip
        return title unless title.empty?

        player.name == "audio" ? "Audio" : "Video"
      end

      def several_addresses?(hrefs, urls)
        return hrefs == true unless hrefs.is_a?(Array)

        hrefs.uniq.filter_map { |href| Inline.link_url(href, urls) }.uniq.size > 1
      end

      # ambiguous: LinkAddresses.ambiguous. limit: blocks after the first
      # limit characters stay as they are.
      def call(blocks, ambiguous, limit: nil)
        addresses = {}
        length = 0
        blocks.each_with_index do |block, index|
          break if limit && length >= limit

          if !SKIPPED.include?(block.kind) && block.text.include?("](") && !beside_media?(blocks, index)
            linked = block.text
            block.text = unlinked(linked, ambiguous, addresses)
            block.text = linked if !block.text.equal?(linked) && Cleanup.noise?(block)
          end
          length += block.text.length + 2
        end
        blocks
      end

      # A block right below an image or a table reads on its own, as a caption
      # or a credit does, whatever its markup.
      def beside_media?(blocks, index)
        before = blocks[index - 1] if index.positive?
        !before.nil? && (before.kind == :table || before.text.match?(IMAGE_ONLY))
      end

      # addresses: each link text so far => its address, or nil once the
      # page has linked it to two. A line without escapes, code or images
      # has a link wherever LINK matches.
      def unlinked(text, ambiguous, addresses)
        lines = text.split("\n", -1)
        code = text.include?("`") ? ImageCleanup.code_lines(lines) : []
        repeats = {}
        lines.each_with_index do |line, index|
          next if code[index] || !line.include?("](") || line.match?(TABLE_ROW) || declaration?(line)

          links = line.match?(TEXT_MARKUP) ? split(line).last : line.scan(LINK)
          found = links.each_index.select { |link| repeat?(*links[link], ambiguous, addresses) }
          repeats[index] = found unless found.empty?
        end
        return text if repeats.empty?

        repeats.each { |index, links| lines[index] = unlinked_line(lines[index], links) }
        lines.join("\n")
      end

      def declaration?(line)
        Text.unlink(line.gsub(CODE_SPAN, "")).delete("*_~\\").match?(DECLARATION)
      end

      def unlinked_line(line, repeats)
        parts, links = split(line)
        repeats.each do |link|
          segment = (link * 2) + 1
          text = links[link].first
          parts[segment] = text if alone?(parts, segment, text)
        end
        parts.join
      end

      # Text and links in turn, and each link's text and destination.
      def split(line)
        scanner = StringScanner.new(line)
        parts = [+""]
        links = []
        until scanner.eos?
          if scanner.scan(LINK)
            links << [scanner[1], scanner[2]]
            parts << scanner.matched << +""
          else
            parts[-1] << (scanner.scan(IMAGE) || scanner.scan(PLAIN) || scanner.scan(CODE_SPAN) || scanner.getch)
          end
        end
        [parts, links]
      end

      def repeat?(text, destination, ambiguous, addresses)
        return false if text.include?("[") || text.include?("]")

        key = (text.match?(INLINE_MARKUP) ? Text.plain(text) : text.strip).downcase
        return false unless key.match?(LETTER)

        unless addresses.key?(key)
          addresses[key] = destination
          return false
        end
        return true if addresses[key] == destination && !ambiguous[key.gsub(MARKUP, "")]

        addresses[key] = nil
        false
      end

      def alone?(parts, segment, text)
        before = parts[segment - 1]
        after = parts[segment + 1]
        return false if text.match?(URL)
        return false if (segment > 1 && before.match?(GAP)) || (segment + 2 < parts.size && after.match?(GAP))
        return false unless before.match?(BEFORE) && after.match?(AFTER)
        return false if before.match?(DELIMITER_END) && text.match?(DELIMITER_START)
        return false if text.match?(DELIMITER_END) && after.match?(DELIMITER_START)

        !(segment == 1 && before.match?(OPENING) && text.match?(BLOCK_START))
      end
    end
  end
end
