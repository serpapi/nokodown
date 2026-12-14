# frozen_string_literal: true

module Nokodown
  # Lexbor reads bytes as UTF-8 and ignores <meta charset>, so HTML is
  # transcoded first. Invalid bytes are dropped: they would make every regex
  # downstream raise.
  module Charset
    META_CHARSET = /<meta[^>]+charset\s*=\s*["']?\s*([\w.:-]+)/i.freeze
    XML_ENCODING = /\A\s*<\?xml[^>]+encoding\s*=\s*["']([\w.:-]+)/.freeze
    HEAD_END = %r{</head\s*>|<body[\s>]}i.freeze
    PRESCAN = 32_768
    SAMPLE = 262_144
    SCRIPT_SAMPLE = 65_536
    HIGH_RUN_BEFORE_LETTER = /[\x80-\xFF]+(?=([A-Za-z])?)/n.freeze
    LEAD_BYTE = /\A[\xC2-\xF4]/n.freeze
    HIGH_BYTE = /[\x80-\xFF]/n.freeze
    DOUBLE_BYTE_RUN = /[\x80-\xFF](?:[\x40-\x7E]?[\x80-\xFF])*/n.freeze
    UTF8_RUN = /(?<![\x80-\xFF])[\x80-\xFF]*?[\xC2-\xF4][\x80-\xBF][\x80-\xFF]*/n.freeze
    UTF8_SEQUENCE = /[\xC2-\xDF][\x80-\xBF]|[\xE0-\xEF][\x80-\xBF]{2}|[\xF0-\xF4][\x80-\xBF]{3}/n.freeze
    SINGLE_BYTE_PROBE = "\x81\xA1\xC1\xE1\xF1".b.freeze
    UTF8_BOM = "\xEF\xBB\xBF".b.freeze
    BOM_LEAD = "\xEF".b.freeze
    EURO_BYTE = "\x80".b.freeze
    GB18030_EURO = "€".encode(Encoding::GB18030).freeze
    BIG5_PRIVATE_USE = /[\uF6B1-\uF848]/.freeze
    UTF16_BOMS = { "\xFF\xFE".b => Encoding::UTF_16LE, "\xFE\xFF".b => Encoding::UTF_16BE }.freeze
    BINARY_SIGNATURE = /
      \A\s{0,16}(?:%PDF-|%!PS-Adobe)|
      \A(?:\x89PNG\r\n\x1A\n|GIF8[79]a|\xFF\xD8\xFF|PK\x03\x04|\x1F\x8B\x08|BZh[1-9]1AY&SY|\xFD7zXZ\x00|7z\xBC\xAF\x27\x1C|
      Rar!\x1A\x07|\x7FELF|\xD0\xCF\x11\xE0\xA1\xB1\x1A\xE1|RIFF.{4}(?:WEBP|WAVE|AVI\x20)|OggS\x00|wOF[F2]|\x00\x00\x00.ftyp)
    /mnx.freeze
    # ESC is left out: ISO-2022-JP text shifts with it.
    CONTROL_BYTES = "\x00-\x08\x0E-\x1A\x1C-\x1F".b.freeze
    CONTROL_OR_BOM_BYTES = "\x00-\x08\x0E-\x1A\x1C-\x1F\xEF".b.freeze
    BINARY_SIG_BYTES = 32
    BINARY_SAMPLE = 4096
    BINARY_SHARE = 0.03

    # WHATWG reads these labels as the superset encoding. A <meta> naming
    # UTF-16 is itself proof that the bytes are not UTF-16.
    LABELS = {
      Encoding::Windows_1252 => /\A(?:iso[-_]?8859-1|latin-?1|l1|(?:us-)?ascii|cp819|ibm819|iso-ir-100|x-cp1252)\z/i,
      Encoding::Windows_1254 => /\A(?:iso[-_]?8859-9|latin-?5|l5|iso-ir-148)\z/i,
      Encoding::Windows_874 => /\A(?:tis-620|iso[-_]?8859-11|dos-874)\z/i,
      Encoding::GB18030 => /\A(?:gb[-_]?2312(?:-80)?|(?:x-)?gbk|cp936|ms936|windows-936|chinese|csgb2312|iso-ir-58|euc-cn)\z/i,
      Encoding::Windows_31J => /\A(?:shift[-_]jis|s-?jis|x-sjis|ms932|ms_kanji|csshiftjis)\z/i,
      Encoding::CP949 => /\A(?:euc-kr|ks_c_5601-198[79]|ksc_?5601|korean|windows-949|cseuckr|iso-ir-149)\z/i,
      Encoding::Big5_HKSCS => /\A(?:big5|cn-big5|x-x-big5|csbig5)\z/i,
      Encoding::EUCJP_MS => /\A(?:x-)?euc-jp\z/i,
      Encoding::UTF_8 => /\A(?:utf-?8|unicode-1-1-utf-8|utf-(?:16|32)(?:le|be)?|unicode(?:fffe)?|ucs-2|csunicode)\z/i
    }.freeze

    # The first that reads as its own script wins: CP949 reads Shift_JIS as
    # Hangul, GB18030 reads EUC-KR as Han.
    CJK = /[\p{Han}\u00B7\u2010-\u2027\u3000-\u303F\uFF00-\uFFEF]/.freeze
    COMMON_CYRILLIC = /[оеаинтсрвлОЕАИНТСРВЛ]/.freeze
    CANDIDATES = [
      [Encoding::Windows_31J, /\p{Hiragana}/, 0.03],
      [Encoding::EUCJP_MS, /\p{Hiragana}/, 0.03],
      [Encoding::CP949, /\p{Hangul}/, 0.9],
      [Encoding::GB18030, CJK, 0.8],
      [Encoding::Big5_HKSCS, CJK, 0.8],
      [Encoding::Windows_1251, COMMON_CYRILLIC, 0.4],
      [Encoding::KOI8_R, COMMON_CYRILLIC, 0.4]
    ].freeze
    # Undeclared pages by <html lang>: Windows, or ISO without Windows-only bytes.
    HTML_LANG = /<html\b[^>]*?\s(?:xml:)?lang\s*=\s*["']?([a-z]{2,3})(?![a-z])/in.freeze
    WINDOWS_ONLY = /[\x80-\x9F]/n.freeze
    LANGUAGES = {
      %w[cs sk pl hu sl hr bs ro] => [Encoding::Windows_1250, Encoding::ISO_8859_2],
      %w[el] => [Encoding::Windows_1253, Encoding::ISO_8859_7],
      %w[tr az] => [Encoding::Windows_1254],
      %w[lt lv et] => [Encoding::Windows_1257],
      %w[he yi] => [Encoding::Windows_1255],
      %w[th] => [Encoding::Windows_874]
    }.flat_map { |languages, encodings| languages.map { |language| [language, encodings] } }.to_h.freeze
    MAX_ERRORS = 0.02
    MIN_CHARACTERS = 10
    WESTERN_SHARE = 0.5
    UTF8_SHARE = 0.5
    DECLARED_UTF8_SHARE = 0.9

    # UTF-8 misread as Windows-1252 and saved again ("cafÃ©"). Only lead
    # bytes of common scripts count, each with as many continuations as it
    # leads: "í”" in Vietnamese is two letters.
    SINGLE_BYTES = (0x80..0xFF).each_with_object({}) do |byte, bytes|
      bytes[byte.chr(Encoding::UTF_8)] = byte.chr
      char = byte.chr.force_encoding(Encoding::Windows_1252).encode(Encoding::UTF_8, undef: :replace, replace: "")
      bytes[char] = byte.chr unless char.empty?
    end.freeze
    CONTINUATION = '(?:[\xC2\xC5\xC6\xCB][\x80-\xBF]|\xE2[\x80-\x84][\x80-\xBF]|[\x81\x8D\x8F\x90\x9D])'
    DOUBLE_ENCODED_TAIL = "(?:[\\x82-\\x86\\x8E-\\x91\\x97-\\x9B]#{CONTINUATION}|" \
                          "[\\xA0-\\xAF]#{CONTINUATION}{2}|\\xB0#{CONTINUATION}{3})"
    DOUBLE_ENCODED_CHAR = "\\xC3#{DOUBLE_ENCODED_TAIL}"
    DOUBLE_ENCODED_RUN = /\A(?:#{DOUBLE_ENCODED_CHAR})+\z/n.freeze
    C1_CONTROL = /[\u0080-\u009F]/.freeze
    ONLY_C1_CONTROLS = /\A[\u0080-\u009F]+\z/.freeze
    SINGLE_CHARACTER = /\A[\u00A0-\u017F\u0370-\u04FF\u0600-\u06FF\u2000-\u214F\uFEFF]\z/.freeze
    # Windows-1252 that reads as UTF-8 by chance mostly falls outside these.
    LATIN1 = /\A[\u00A0-\u00FF]\z/.freeze
    WESTERN = /\A[\u00A0-\u024F\u0370-\u04FF\u1E00-\u1EFF\u2000-\u27BF\uFEFF\uFFFD\u{1F000}-\u{1FAFF}]+\z/.freeze

    module_function

    def binary?(html)
      return false unless html.encoding.ascii_compatible?

      bytes = html.b
      b0 = bytes.getbyte(0)
      return false if (b0 == 0xFF && bytes.getbyte(1) == 0xFE) || (b0 == 0xFE && bytes.getbyte(1) == 0xFF)
      return true if b0 && b0 != 60 && bytes.byteslice(0, BINARY_SIG_BYTES).match?(BINARY_SIGNATURE)

      bytes.count(CONTROL_BYTES) > bytes.bytesize * BINARY_SHARE &&
        !utf16?(bytes.byteslice(0, BINARY_SAMPLE))
    end

    def utf16?(sample)
      even = (0...sample.bytesize).step(2).count { |index| sample.getbyte(index).zero? }
      odd = sample.count("\x00") - even
      [even, odd].max > sample.bytesize * 0.4 && [even, odd].min < sample.bytesize * 0.05
    end

    def utf8(html)
      html = decode(html.b) if html.encoding == Encoding::BINARY
      html = transcoded(html) if html.encoding != Encoding::UTF_8
      html = html.scrub("") unless html.valid_encoding?
      bom?(html.b) ? html.delete("\uFEFF") : html
    end

    # Returns UTF-8 HTML, or nil if the bytes look like a binary file.
    def prepare_utf8(html)
      enc = html.encoding
      if enc.ascii_compatible?
        bytes = html.b
        b0 = bytes.getbyte(0)
        unless (b0 == 0xFF && bytes.getbyte(1) == 0xFE) || (b0 == 0xFE && bytes.getbyte(1) == 0xFF)
          return nil if b0 && b0 != 60 && bytes.byteslice(0, BINARY_SIG_BYTES).match?(BINARY_SIGNATURE)

          c = bytes.count(CONTROL_OR_BOM_BYTES)
          if c == 0
            if enc == Encoding::UTF_8
              return html.valid_encoding? ? html : html.scrub("")
            end
          elsif c > bytes.bytesize * BINARY_SHARE &&
                bytes.count(CONTROL_BYTES) > bytes.bytesize * BINARY_SHARE &&
                !utf16?(bytes.byteslice(0, BINARY_SAMPLE))
            return nil
          end
        end
      end
      utf8(html)
    end

    def bom?(bytes)
      pos = 0
      while (s = bytes.index(BOM_LEAD, pos))
        return true if bytes.getbyte(s + 1) == 0xBB && bytes.getbyte(s + 2) == 0xBF

        pos = s + 1
      end
      false
    end

    # GBK's euro sign, 0x80, is not a GB18030 character.
    def transcoded(html)
      html = html.scrub { |bytes| bytes.b == EURO_BYTE ? GB18030_EURO : "" } if html.encoding == Encoding::GB18030 && !html.valid_encoding?
      html.encode(Encoding::UTF_8, invalid: :replace, undef: :replace, replace: "")
    rescue Encoding::ConverterNotFoundError
      html.force_encoding(Encoding::UTF_8)
    end

    # Ruby's Big5-HKSCS changes some Big5 characters ("／"), so it only fills
    # what Big5 lacks.
    def big5(html)
      hkscs = ->(char) { char.force_encoding(Encoding::Big5_HKSCS).encode(Encoding::UTF_8, invalid: :replace, undef: :replace, replace: "") }
      text = html.dup.force_encoding(Encoding::Big5).encode(Encoding::UTF_8, invalid: :replace, replace: "", fallback: hkscs)
      text.gsub(BIG5_PRIVATE_USE) { |char| hkscs.call(char.encode(Encoding::Big5)) }
    end

    # Bytes that read as UTF-8 are UTF-8 whatever the <meta> says.
    def decode(bytes)
      UTF16_BOMS.each { |bom, encoding| return bytes.byteslice(2..).force_encoding(encoding) if bytes.start_with?(bom) }
      utf8 = bytes.delete_prefix(UTF8_BOM).force_encoding(Encoding::UTF_8)
      declared = declared(bytes)
      return utf8 if utf8.valid_encoding? && (!utf8.ascii_only? || declared.nil? || declared.ascii_compatible?)

      declared = nil if declared == Encoding::UTF_8
      return with_strays(bytes, declared) if reads_as_utf8?(bytes, declared ? DECLARED_UTF8_SHARE : UTF8_SHARE)

      encoding = declared || language(bytes) || detected(bytes)
      return big5(bytes) if encoding == Encoding::Big5_HKSCS
      return bytes.force_encoding(encoding) unless encoding.nil? || (encoding == Encoding::Windows_1252 && bytes.match?(UTF8_SEQUENCE))

      mixed(bytes, Encoding::Windows_1252, whole: !encoding.nil?, western: !encoding.nil?)
    end

    def with_strays(bytes, declared)
      legacy = declared if declared && single_byte?(declared)
      mixed(bytes, legacy || Encoding::Windows_1252, whole: !legacy.nil?)
    end

    def single_byte?(encoding)
      probe = SINGLE_BYTE_PROBE.dup.force_encoding(encoding)
      !encoding.dummy? && probe.valid_encoding? && probe.length == probe.bytesize
    end

    def declared(html)
      head = html.byteslice(0, PRESCAN).b.split(HEAD_END, 2).first.to_s
      label = head[META_CHARSET, 1] || head.delete_prefix(UTF8_BOM)[XML_ENCODING, 1]
      return unless label

      LABELS.find { |_, labels| label.match?(labels) }&.first || Encoding.find(label)
    rescue ArgumentError
      nil
    end

    def language(bytes)
      windows, iso = LANGUAGES[bytes.byteslice(0, PRESCAN)[HTML_LANG, 1].to_s.downcase]
      iso && !bytes.match?(WINDOWS_ONLY) ? iso : windows
    end

    # Western text has lone high bytes, or pairs inside a word ("Anotações").
    def detected(bytes)
      start = bytes.index(HIGH_BYTE)
      return unless start

      sample = bytes.byteslice([start - 1, 0].max, SAMPLE)
      runs = []
      sample.scan(DOUBLE_BYTE_RUN) { runs << Regexp.last_match.offset(0) }
      return Encoding::Windows_1252 if runs.count { |from, to| western_run?(sample, from, to) } > runs.size * WESTERN_SHARE

      text = sample.byteslice(0, SCRIPT_SAMPLE)
      found = CANDIDATES.find { |encoding, script, share| reads_as?(text, encoding, script, share) }&.first
      found || (Encoding::Windows_1252 if runs.count { |from, to| to - from <= 2 } > runs.size * WESTERN_SHARE)
    end

    def western_run?(bytes, from, to)
      to - from == 1 || (to - from == 2 && from.positive? && letter?(bytes.getbyte(from - 1)) && letter?(bytes.getbyte(to)))
    end

    def letter?(byte)
      !byte.nil? && (byte | 0x20).between?(0x61, 0x7A)
    end

    def reads_as_utf8?(bytes, share)
      start = bytes.index(HIGH_BYTE)
      return false unless start

      sample = bytes.byteslice(start, SAMPLE)
      high = sample.bytesize - sample.count("\x00-\x7F")
      sample.force_encoding(Encoding::UTF_8).scrub("").bytesize - sample.bytesize + high >= high * share
    end

    def reads_as?(sample, encoding, script, share)
      text = sample.dup.force_encoding(encoding).encode(Encoding::UTF_8, invalid: :replace, undef: :replace)
      chars = text.count("^\x00-\x7F").to_f
      chars >= MIN_CHARACTERS && text.count("\uFFFD") <= chars * MAX_ERRORS && text.scan(script).size >= chars * share
    end

    # Unless the page is known to be legacy, a lone lead byte before a
    # non-letter is a truncated character ("przekaza\xC4...").
    def mixed(bytes, legacy, whole: false, western: false)
      bytes = bytes.delete_prefix(UTF8_BOM)
      return whole_runs(bytes, legacy, western) if whole

      bytes.gsub(HIGH_RUN_BEFORE_LETTER) do |run|
        mixed_run(run, stray?(run, Regexp.last_match(1)) && legacy, western)
      end.force_encoding(Encoding::UTF_8)
    end

    def whole_runs(bytes, legacy, western)
      text = +"".b
      from = 0
      bytes.scan(UTF8_RUN) do
        start, stop = Regexp.last_match.offset(0)
        text << legacy_text(bytes.byteslice(from, start - from), legacy) << mixed_run(bytes.byteslice(start, stop - start), legacy, western)
        from = stop
      end
      (text << legacy_text(bytes.byteslice(from..), legacy)).force_encoding(Encoding::UTF_8)
    end

    def legacy_text(bytes, legacy)
      bytes.force_encoding(legacy).encode(Encoding::UTF_8, undef: :replace, replace: "").b
    end

    def stray?(run, letter)
      run.bytesize == 1 && (letter || !run.match?(LEAD_BYTE))
    end

    def mixed_run(run, legacy, western)
      redecoded = redecoded(run)
      return redecoded if redecoded

      utf8 = run.dup.force_encoding(Encoding::UTF_8)
      return run if utf8.valid_encoding? && (!western || utf8.match?(run.bytesize == 2 ? LATIN1 : WESTERN))
      return utf8.scrub("").b unless legacy

      legacy_text(run, legacy)
    end

    # Undone until it no longer reads back. Only C1 controls means garbage.
    def redecoded(run)
      return unless run.match?(DOUBLE_ENCODED_RUN)

      chars = run.dup.force_encoding(Encoding::UTF_8).each_char
      bytes = chars.map { |char| char.valid_encoding? ? SINGLE_BYTES[char] : char.b }
      return if bytes.include?(nil)

      text = bytes.join.force_encoding(Encoding::UTF_8)
      return unless text.valid_encoding?
      return "".b if text.match?(ONLY_C1_CONTROLS)
      return if text.match?(C1_CONTROL) || (text.length == 1 && !text.match?(SINGLE_CHARACTER))

      redecoded(text.b) || text.b
    end
  end
end
