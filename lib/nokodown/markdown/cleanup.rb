# frozen_string_literal: true

module Nokodown
  module Markdown
    # Block-level tidying after rendering: repeated blocks, stray rules,
    # punctuation-only lines, section headings left without a section, and
    # redundant or repeated images. Converting the whole page (full), or a
    # selection of it, keeps everything but punctuation-only lines: what
    # repeats, boilerplate lines, symbols such as rating stars, rules and
    # headings without a section can all be what was selected.
    module Cleanup
      DEDUPE_WINDOW = 4
      IMAGE_ONLY = /\A!\[([^\]]*)\]\([^)]*\)\z/.freeze
      LINKED_HEADING = /\A#+ \[.*\]\(.*\)\z/.freeze
      TITLE_LIST_MIN = 3
      QUOTE_GRAM = 6
      REPEATED_BLOCK_MIN = 100
      REPEATED_RUN_MIN = 2
      REPEATED_QUOTE_SHARE = 0.5
      QUOTE_OPENING = 12
      QUOTE_SEARCH_BUDGET = 25_000_000
      # Not before a lowercase word or a number, as after "e.g." or "v.".
      # Matched from the first mark of a run and without backtracking, so a long
      # run of dots is not rescanned from each one on Ruby 2.7.
      SENTENCE_END = /(?<![.!?…])[.!?…]++["'”’)\]*_]*+(?=\s+[^\p{Ll}\p{N}]|\s*\z)/.freeze
      # From where the last sentence ended through the end of the next one.
      SENTENCE = /\G.*?#{SENTENCE_END}/m.freeze
      # What makes a line more than stray punctuation when converting the
      # whole page: a letter, a digit or a symbol such as a rating star.
      WORD_OR_SYMBOL = /[\p{L}\p{N}\p{So}]/.freeze
      WORD_ALNUM = /[\p{L}\p{N}]/.freeze
      EMPH_STR = "*~`_"
      TR_ASCII_NON_WORD = "\x00-/:-@[-^`{-\x7F"
      TR_ASCII_FOLD_FROM = "A-Z\x00-/:-@[-^`{-\x7F"
      TR_ASCII_FOLD_TO = "a-z "
      TR_COMMON_NON_WORD = "\x00-/:-@[-^`{-\x7F\u00A0\u2013\u2014\u2018\u2019\u201C\u201D\u2026\u2022\u00AB\u00BB"
      NON_WORD_UNI = /[^[:word:]]+/.freeze
      BP_LEAD = Array.new(256, false).tap do |a|
        %w[a b c d e f h i j l m p q r s t v w y].each do |ch|
          a[ch.getbyte(0)] = true
          a[ch.upcase.getbyte(0)] = true
        end
        (48..57).each { |b| a[b] = true }
        [9, 10, 11, 12, 13, 32].each { |b| a[b] = true }
        (128..255).each { |b| a[b] = true }
      end.freeze
      LN_LEAD = Array.new(256, false).tap do |a|
        %w[r v s l c p e R V S L C P E #].each { |ch| a[ch.getbyte(0)] = true }
        (128..255).each { |b| a[b] = true }
      end.freeze

      module_function

      def boilerplate_text?(text)
        b0 = text.getbyte(0)
        !b0.nil? && BP_LEAD[b0] && text.match?(Patterns::BOILERPLATE_TEXT)
      end

      def link_noise?(text)
        b0 = text.getbyte(0)
        !b0.nil? && LN_LEAD[b0] && text.match?(Patterns::LINK_NOISE_TEXT)
      end

      # images: the Renderer's rendered_images. more: the blocks are only the
      # start of the content, and only those that also start the whole
      # content's cleaned blocks are kept: a repeat at the end can still be
      # the first of a run, and headings and rules at the end can still get
      # a section or lose it.
      def call(blocks, images = {}, full: false, more: false)
        return blocks.reject { |block| punctuation?(block) } if full

        blocks = filter_and_dedupe(blocks)
        blocks = drop_repeated_runs(blocks, more)
        blocks = shorten_repeated_quotes(blocks)
        blocks = without_open_end(blocks) if more
        blocks = trim_rules(blocks)
        blocks = drop_empty_sections(blocks)
        return blocks if images.empty?

        ImageCleanup.new(images).call(blocks)
      end

      # Separators and stray marks ("•", "...", a zero-width joiner).
      def punctuation?(block)
        block.kind == :paragraph && !block.text.match?(WORD_OR_SYMBOL) && !block.text.include?("](")
      end

      def noise?(block)
        return false unless block.kind == :paragraph

        text = block.text
        b0 = text.getbyte(0)
        return true if b0.nil?

        has_alnum = (b0 >= 65 && b0 <= 90) || (b0 >= 97 && b0 <= 122) || (b0 >= 48 && b0 <= 57)
        return true unless has_alnum || text.match?(WORD_ALNUM) || text.include?("](")

        blast = text.getbyte(-1)
        trimmed = b0 > 32 && b0 < 128 && blast > 32 && blast < 128
        if trimmed && text.ascii_only? && text.bytesize > 80 && !text.include?("*") &&
           !text.include?("_") && !text.include?("`") && !text.include?("~")
          return false
        end

        len = text.length
        emph = text.count(EMPH_STR)
        if emph.zero?
          return false if trimmed && len > 80
          return boilerplate_text?(text) if trimmed

          stripped = text.strip
          return stripped.length <= 80 && boilerplate_text?(stripped)
        end

        if len - emph > 80
          if trimmed && b0 != 42 && b0 != 95 && b0 != 96 && b0 != 126 &&
             blast != 42 && blast != 95 && blast != 96 && blast != 126
            return false
          end
        end

        plain = text.delete(EMPH_STR)
        plain.strip!
        plain.length <= 80 && boilerplate_text?(plain)
      end

      # Responsive and "enlarge" variants repeat an image (and its caption) a
      # block or two later, within the same section. Dropping the image makes
      # the captions adjacent.
      def filter_and_dedupe(blocks)
        kept = []
        i = 0
        len = blocks.size
        while i < len
          block = blocks[i]
          if block.kind == :paragraph && noise?(block)
            i += 1
            next
          end
          text = block.text
          b0 = text.getbyte(0)
          if b0 == 33 && text.getbyte(1) == 91 && (alt = image_only_alt(text))
            id = alt.length >= 10 ? "image:#{alt}" : text
            id_b0 = id.getbyte(0)
            klen = kept.size
            start = klen > DEDUPE_WINDOW ? klen - DEDUPE_WINDOW : 0
            j = klen - 1
            j -= 1 while j >= start && kept[j].kind != :heading
            win_start = j >= start ? j + 1 : start
            dup_found = false
            j = win_start
            while j < klen
              kt = kept[j].text
              kb0 = kt.getbyte(0)
              if kb0 == 33 && kt.getbyte(1) == 91
                if identity_text(kt) == id
                  dup_found = true
                  break
                end
              elsif kb0 == id_b0 && kt == id
                dup_found = true
                break
              end
              j += 1
            end
            kept << block unless dup_found
          else
            prev = kept[-1]
            if prev.nil?
              kept << block
            else
              pt = prev.text
              pb0 = pt.getbyte(0)
              if pb0 == 33 && pt.getbyte(1) == 91
                if b0 == 33 || b0 == 105
                  kept << block if identity_text(pt) != text
                else
                  kept << block
                end
              elsif pb0 != b0 || pt != text
                kept << block
              end
            end
          end
          i += 1
        end
        kept
      end

      def drop_repeated_runs(blocks, more = false)
        len = blocks.size
        return blocks if len < 2

        seen_len = nil
        seen_str = nil
        repeated = nil
        i = 0
        while i < len
          b = blocks[i]
          t = b.text
          bs = t.bytesize
          if bs >= REPEATED_BLOCK_MIN && b.kind != :heading && b.kind != :code &&
             (t.ascii_only? || t.length >= REPEATED_BLOCK_MIN)
            seen_len ||= {}
            prev = seen_len[bs]
            if prev.nil?
              seen_len[bs] = i
            elsif prev >= 0
              if blocks[prev].text == t
                repeated ||= Array.new(len, false)
                repeated[i] = true
              else
                seen_str ||= {}
                seen_str[blocks[prev].text] = true
                seen_str[t] = true
                seen_len[bs] = -1
              end
            elsif seen_str.key?(t)
              repeated ||= Array.new(len, false)
              repeated[i] = true
            else
              seen_str[t] = true
            end
          end
          i += 1
        end
        return blocks if repeated.nil?

        if more
          cut = len
          cut -= 1 while cut.positive? && repeated[cut - 1]
          if cut < len
            blocks = blocks.first(cut)
            len = cut
          end
        end

        has_run = false
        i = 0
        while i < len - 1
          if repeated[i] && repeated[i + 1]
            has_run = true
            break
          end
          i += 1
        end
        return blocks unless has_run

        out = []
        i = 0
        while i < len
          if repeated[i]
            j = i + 1
            j += 1 while j < len && repeated[j]
            out << blocks[i] if j - i < REPEATED_RUN_MIN
            i = j
          else
            out << blocks[i]
            i += 1
          end
        end
        out
      end

      # A reply that quotes a post shown earlier keeps the quote's opening, so
      # the reader still sees which point it answers. Only posts count as the
      # source: a quote like an earlier quote is the page's own repetition.
      def shorten_repeated_quotes(blocks)
        last_quote = blocks.rindex { |block| block.kind == :quote }
        return blocks unless last_quote && last_quote.positive?

        quotes = nil
        max_valid_q = 0
        total_q_grams = 0
        i = 1
        while i <= last_quote
          block = blocks[i]
          if block.kind == :quote && block.text.length >= 11
            pair = quote_str_and_starts(quote_words_string(block.text))
            if pair
              (quotes ||= {})[i] = pair
              max_valid_q = i
              total_q_grams += pair[1].size - QUOTE_GRAM + 1
            end
          end
          i += 1
        end
        return blocks unless quotes

        est_corpus_bytes = 0
        i = 0
        while i < max_valid_q
          block = blocks[i]
          est_corpus_bytes += block.text.bytesize if block.kind != :quote
          i += 1
        end
        if total_q_grams * est_corpus_bytes <= QUOTE_SEARCH_BUDGET
          return shorten_repeated_quotes_scan(blocks, quotes, max_valid_q)
        end

        shorten_repeated_quotes_indexed(blocks, quotes, max_valid_q)
      end

      def shorten_repeated_quotes_scan(blocks, quotes, max_valid_q)
        corpus = (+"|").force_encoding(Encoding::BINARY)
        out = nil
        i = 0
        while i <= max_valid_q
          block = blocks[i]
          if block.kind == :quote
            pair = quotes[i]
            if pair && corpus.bytesize > 1 && quote_repeated_in_corpus?(pair[0], pair[1], corpus)
              out ||= blocks.dup
              out[i] = quote_opening(block, pair[1].size)
            end
          else
            t = block.text
            if t.bytesize >= 11 && (t.ascii_only? || t.length >= 11) &&
               (!t.ascii_only? || t.count(TR_ASCII_NON_WORD) >= 5)
              s = quote_words_string(t)
              s.force_encoding(Encoding::BINARY)
              corpus << " " << s << " |"
            end
          end
          i += 1
        end
        out || blocks
      end

      def shorten_repeated_quotes_indexed(blocks, raw_quotes, max_valid_q)
        word_set = {}
        quotes = {}
        raw_quotes.each do |qi, pair|
          ws = pair[0].dup.force_encoding(blocks[qi].text.encoding).split(" ")
          ws.each { |w| word_set[w] = true }
          quotes[qi] = ws
        end

        q_grams = nil
        q_gram_lists = nil
        out = nil
        any_seen = false
        i = 0
        while i <= max_valid_q
          block = blocks[i]
          if block.kind == :quote
            ws = quotes[i]
            if ws && any_seen
              grams = q_gram_lists[i]
              if quote_grams_repeated?(grams, q_grams)
                out ||= blocks.dup
                out[i] = quote_opening(block, ws.size)
              end
            end
          else
            t = block.text
            if t.bytesize >= 11 && (t.ascii_only? || t.length >= 11) &&
               (!t.ascii_only? || t.count(TR_ASCII_NON_WORD) >= 5)
              ws = quote_words(t)
              if ws.size >= QUOTE_GRAM
                q_grams, q_gram_lists, any_seen =
                  mark_corpus_grams(ws, word_set, quotes, q_grams, q_gram_lists, any_seen)
              end
            end
          end
          i += 1
        end
        out || blocks
      end

      def quote_words_string(text)
        if text.ascii_only?
          unless text.include?("](") || text.include?("\\") || text.include?("*") ||
                 text.include?("`") || text.include?("~~")
            s = text.tr(TR_ASCII_FOLD_FROM, TR_ASCII_FOLD_TO)
            s.squeeze!(" ")
            return s
          end
          s = text.downcase
          s.gsub!(Text::UNLINK_IMG, "") if s.include?("![")
          s.gsub!(Text::UNLINK_LINK, '\1') if s.include?("](")
          s.gsub!(Text::PLAIN_UNESC, '\1') if s.include?("\\")
          s.gsub!(Text::PLAIN_EMPH, "") if s.include?("*") || s.include?("`") || s.include?("~~")
          s.tr_s!(TR_ASCII_NON_WORD, " ")
          return s
        end
        s = text.downcase
        s.gsub!(Text::UNLINK_IMG, "") if s.include?("![")
        s.gsub!(Text::UNLINK_LINK, '\1') if s.include?("](")
        s.gsub!(Text::PLAIN_UNESC, '\1') if s.include?("\\")
        s.gsub!(Text::PLAIN_EMPH, "") if s.include?("*") || s.include?("`") || s.include?("~~")
        s.tr_s!(TR_COMMON_NON_WORD, " ")
        s.gsub!(NON_WORD_UNI, " ") unless s.ascii_only?
        s
      end

      def quote_str_and_starts(s)
        s.force_encoding(Encoding::BINARY)
        len = s.bytesize
        i = 0
        i += 1 while i < len && s.getbyte(i) == 32
        e = len
        e -= 1 while e > i && s.getbyte(e - 1) == 32
        return nil if i >= e

        qstr = (+" ").force_encoding(Encoding::BINARY)
        qstr << (i.zero? && e == len ? s : s.byteslice(i, e - i)) << " "
        qlen = qstr.bytesize
        starts = [0]
        pos = 1
        while (sp = qstr.index(" ", pos))
          break if sp + 1 >= qlen

          starts << sp
          pos = sp + 1
        end
        return nil if starts.size < QUOTE_GRAM

        [qstr, starts]
      end

      def bytes_eq?(a, ao, b, bo, len)
        return false if ao < 0 || ao + len > a.bytesize

        i = 0
        while i < len
          return false if a.getbyte(ao + i) != b.getbyte(bo + i)

          i += 1
        end
        true
      end

      def quote_repeated_in_corpus?(qstr, starts, corpus)
        wlen = starts.size
        total = wlen - QUOTE_GRAM + 1
        needed = total * REPEATED_QUOTE_SHARE
        ends_at = qstr.bytesize
        hits = 0
        j = 0
        last_pos = nil
        while j < total
          break if hits + (total - j) < needed

          g_start = starts[j]
          g_end = j + QUOTE_GRAM < wlen ? starts[j + QUOTE_GRAM] + 1 : ends_at
          gram_len = g_end - g_start
          if last_pos
            expected = last_pos + (starts[j] - starts[j - 1])
            prev_end = starts[j + QUOTE_GRAM - 1] + 1
            tail_off = prev_end - g_start
            tail_len = g_end - prev_end
            if bytes_eq?(corpus, expected + tail_off, qstr, prev_end, tail_len)
              hits += 1
              last_pos = expected
              return true if hits >= needed

              j += 1
              next
            end
            last_pos = nil
          end
          if j + 4 < total
            p_start = starts[j + 4]
            p_pos = corpus.index(qstr.byteslice(p_start, g_end - p_start))
            if p_pos.nil?
              j += 5
              next
            end
            cand = p_pos - (p_start - g_start)
            if bytes_eq?(corpus, cand, qstr, g_start, p_start - g_start)
              hits += 1
              last_pos = cand
              return true if hits >= needed

              j += 1
              next
            end
            gram = qstr.byteslice(g_start, gram_len)
            pos = corpus.index(gram, cand.positive? ? cand + 1 : 0)
          else
            gram = qstr.byteslice(g_start, gram_len)
            pos = corpus.index(gram)
          end
          if pos
            hits += 1
            last_pos = pos
            return true if hits >= needed
          end
          j += 1
        end
        hits >= needed
      end

      def quote_words(text)
        if text.ascii_only?
          unless text.include?("](") || text.include?("\\") || text.include?("*") ||
                 text.include?("`") || text.include?("~~")
            return text.tr(TR_ASCII_FOLD_FROM, TR_ASCII_FOLD_TO).split(" ")
          end
          s = text.downcase
          s.gsub!(Text::UNLINK_IMG, "") if s.include?("![")
          s.gsub!(Text::UNLINK_LINK, '\1') if s.include?("](")
          s.gsub!(Text::PLAIN_UNESC, '\1') if s.include?("\\")
          s.gsub!(Text::PLAIN_EMPH, "") if s.include?("*") || s.include?("`") || s.include?("~~")
          s.tr!(TR_ASCII_NON_WORD, " ")
          return s.split(" ")
        end
        s = text.downcase
        s.gsub!(Text::UNLINK_IMG, "") if s.include?("![")
        s.gsub!(Text::UNLINK_LINK, '\1') if s.include?("](")
        s.gsub!(Text::PLAIN_UNESC, '\1') if s.include?("\\")
        s.gsub!(Text::PLAIN_EMPH, "") if s.include?("*") || s.include?("`") || s.include?("~~")
        s.tr!(TR_COMMON_NON_WORD, " ")
        s.gsub!(NON_WORD_UNI, " ") unless s.ascii_only?
        s.split(" ")
      end

      def quote_grams_repeated?(grams, q_grams)
        total = grams.size
        needed = total * REPEATED_QUOTE_SHARE
        hits = 0
        j = 0
        while j < total
          break if hits + (total - j) < needed

          if q_grams[grams[j]]
            hits += 1
            return true if hits >= needed
          end
          j += 1
        end
        false
      end

      def build_quote_grams(quotes)
        q_grams = {}
        q_gram_lists = {}
        quotes.each do |qi, qws|
          qt = qws.size - QUOTE_GRAM + 1
          list = Array.new(qt)
          qk = 0
          while qk < qt
            g = "#{qws[qk]} #{qws[qk + 1]} #{qws[qk + 2]} #{qws[qk + 3]} #{qws[qk + 4]} #{qws[qk + 5]}"
            list[qk] = g
            q_grams[g] = false
            qk += 1
          end
          q_gram_lists[qi] = list
        end
        [q_grams, q_gram_lists]
      end

      # Scans a corpus block's words in linear time, only checking 6-grams
      # inside runs of words that appear in at least one quote.
      def mark_corpus_grams(ws, word_set, quotes, q_grams, q_gram_lists, any_seen)
        wlen = ws.size
        k = QUOTE_GRAM - 1
        while k < wlen
          if word_set[ws[k]]
            s = k - 1
            min_s = k - QUOTE_GRAM + 1
            s -= 1 while s >= min_s && word_set[ws[s]]
            start = s + 1
            e = k + 1
            e += 1 while e < wlen && word_set[ws[e]]
            if e - start >= QUOTE_GRAM
              q_grams, q_gram_lists = build_quote_grams(quotes) unless q_grams
              p = start
              lim = e - QUOTE_GRAM + 1
              while p < lim
                g = "#{ws[p]} #{ws[p + 1]} #{ws[p + 2]} #{ws[p + 3]} #{ws[p + 4]} #{ws[p + 5]}"
                if q_grams.key?(g)
                  q_grams[g] = true
                  any_seen = true
                end
                p += 1
              end
            end
            k = e + QUOTE_GRAM
          else
            k += QUOTE_GRAM
          end
        end
        [q_grams, q_gram_lists, any_seen]
      end

      # A quote with fewer than QUOTE_OPENING words beyond its opening is cheap
      # context and stays whole. The opening drops links and images: the post
      # above has them.
      def quote_opening(block, total_words = nil)
        own = []
        block.text.split("\n").each do |line|
          line = if line.getbyte(0) == 62
                   line.getbyte(1) == 32 ? line.byteslice(2, line.bytesize - 2) : line.byteslice(1, line.bytesize - 1)
                 else
                   line
                 end
          next if line.getbyte(0) == 62
          break if line.match?(/\A(?:`{3,}[^`]*|~~~.*)\z/)

          own << Text.unlink(line).strip
        end
        opening = squeeze_blank(opening_lines(own))
        total_words ||= words(block.text).size
        return block if opening.empty? || total_words - words(opening.join(" ")).size < QUOTE_OPENING

        opening[-1] += " …"
        Block.new(:quote, opening.map { |line| line.empty? ? ">" : "> #{line}" }.join("\n"))
      end

      # The quoter's own lines up to the sentence that reaches QUOTE_OPENING
      # words, or to the end of a paragraph that brings it to half of that.
      # Lead-in lines ("Sam said:") do not count.
      def opening_lines(lines)
        count = 0
        lines.each_with_object([]) do |line, opening|
          sentence = line.match?(SENTENCE_END)
          next opening << line if line.end_with?(":") && !sentence

          size = words(line).size
          break opening << sentence_head(line, QUOTE_OPENING - count) if count + size >= QUOTE_OPENING
          break opening << line if sentence && count + size >= QUOTE_OPENING / 2

          opening << line
          count += size
        end
      end

      def squeeze_blank(lines)
        lines = lines.chunk_while { |a, b| a.empty? && b.empty? }.map(&:first)
        lines.shift while lines.first&.empty?
        lines.pop while lines.last&.empty?
        lines
      end

      # The line up to the first sentence end after `needed` words, never
      # inside brackets or code, closing bold it cuts; the whole line when
      # there is none. The head grows a sentence at a time, so a line of many
      # short sentences is read once rather than once per sentence.
      def sentence_head(line, needed)
        head = +""
        uncounted = +""
        size = open_brackets = ticks = 0
        line.scan(SENTENCE) do |sentence|
          head << sentence
          uncounted << sentence
          open_brackets += sentence.count("[") - sentence.count("]")
          ticks += sentence.count("`")
          next unless open_brackets.zero? && ticks.even?

          # Counted once its brackets close, so a link that spans sentences is read whole.
          size += words(uncounted).size
          uncounted.clear
          next if size < needed

          return head.scan("**").size.odd? ? "#{head}**" : head
        end
        line
      end

      def words(text)
        Text.plain(text).scan(/[[:word:]]+/)
      end

      def image_only_alt(text)
        return nil unless text.getbyte(0) == 33 && text.getbyte(1) == 91 && text.getbyte(-1) == 41

        if text.ascii_only? && !text.include?("\n")
          rb = text.index("]", 2)
          return nil unless rb && text.getbyte(rb + 1) == 40
          return nil unless text.index(")", rb + 2) == text.bytesize - 1

          return text.byteslice(2, rb - 2)
        end
        text[IMAGE_ONLY, 1]
      end

      def identity_text(text)
        alt = image_only_alt(text)
        alt && alt.length >= 10 ? "image:#{alt}" : text
      end

      def trim_rules(blocks)
        kept = []
        i = 0
        len = blocks.size
        while i < len
          block = blocks[i]
          if block.kind == :rule
            last = kept[-1]
            kept << block if last && last.kind != :rule && last.kind != :heading
          else
            kept << block
          end
          i += 1
        end
        kept.pop while !kept.empty? && kept[-1].kind == :rule
        kept
      end

      # Headings and rules that end the start of the content.
      def without_open_end(blocks)
        blocks.first((blocks.rindex { |block| block.kind != :heading && block.kind != :rule } || -1) + 1)
      end

      # A heading followed by nothing, or by a heading at the same or a higher
      # level, lost its section during extraction. Title lists are content in
      # their own right, and a page that is only its headline keeps it.
      def drop_empty_sections(blocks)
        len = blocks.size
        i = 0
        has_cand = false
        while i < len
          b = blocks[i]
          if b.kind == :heading
            j = i + 1
            j += 1 while j < len && blocks[j].kind == :rule
            if j >= len || (blocks[j].kind == :heading && blocks[j].level <= b.level)
              has_cand = true
              break
            end
          end
          i += 1
        end
        return blocks unless has_cand

        titles = title_list_indexes(blocks)
        kept = []
        i = 0
        while i < len
          b = blocks[i]
          drop = false
          if b.kind == :heading && (titles.nil? || !titles[i])
            j = i + 1
            j += 1 while j < len && blocks[j].kind == :rule
            if j >= len
              drop = true
            else
              following = blocks[j]
              if following.kind == :heading && following.level <= b.level
                drop = heading_text(b).match?(Patterns::NOISE_HEADING)
              end
            end
          end
          kept << i unless drop
          i += 1
        end
        kept.pop while !kept.empty? && blocks[kept[-1]].kind == :heading && (titles.nil? || !titles[kept[-1]])
        return kept.map { |idx| blocks[idx] } unless kept.empty?

        h1 = blocks.find { |block| block.kind == :heading && block.level == 1 }
        return [] if h1.nil?

        # A page of nothing but headings under its headline is its outline.
        blocks.all? { |block| block.kind == :heading } ? blocks : [h1]
      end

      # Same-level headings in a row, mostly links, are the titles of cards
      # whose details were removed (products, related guides), not sections.
      # A "Trending" or "Related" heading among them is still a section label.
      def title_list_indexes(blocks)
        titles = nil
        len = blocks.size
        run = nil
        run_level = nil
        i = 0
        while i < len
          b = blocks[i]
          if b.kind == :rule
            i += 1
            next
          end
          if b.kind == :heading && b.level == run_level
            run << i
          else
            titles = record_title_run(blocks, run, titles) if run && run.size >= TITLE_LIST_MIN
            if b.kind == :heading
              run = [i]
              run_level = b.level
            else
              run = nil
              run_level = nil
            end
          end
          i += 1
        end
        titles = record_title_run(blocks, run, titles) if run && run.size >= TITLE_LIST_MIN
        titles
      end

      def record_title_run(blocks, run, titles)
        linked = 0
        run.each { |idx| linked += 1 if blocks[idx].text.match?(LINKED_HEADING) }
        return titles unless linked * 2 > run.size

        titles ||= {}
        run.each do |idx|
          titles[idx] = true unless heading_text(blocks[idx]).match?(Patterns::NOISE_HEADING)
        end
        titles
      end

      def heading_text(block)
        block.text.sub(/\A#+\s*/, "").gsub(/\[([^\]]*)\]\([^)]*\)/, '\1').gsub(/[*_`]/, "")
      end
    end
  end
end
