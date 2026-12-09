# frozen_string_literal: true

module Nokodown
  module Patterns
    # Every branch of REVIEWS matches this pattern first.
    REVIEWS_PIVOT = /
      (?>
        v(?:(?<=rev)iew|(?<=bv)-|(?<=rv)w-)|
        q(?:uestion|na|-?and-?a)|
        j(?:dgm|udgeme|unip-)|
        z(?<=baz)aarvoice|
        y(?=otpo)|
        k(?:(?<=ok)endo|(?<=ruk)_)|
        x(?<=loox)|
        p(?:(?<=stamp)ed-|(?<=trustp)ilot|r-(?:review|rd|snippet))|
        g(?<=rating)
      )
    /x.freeze

    def self.reviews?(sig)
      sig.match?(REVIEWS_PIVOT) && sig.match?(REVIEWS)
    end


    FURNITURE_SUB_PATTERNS = %w[
      advert adsbygoogle adsense also-?like breadcrumb chat-?widget consent cookie
      didomi doubleclick editsection flyout gdpr intercom interstitial livechat more-?stories
      newsletter off-?canvas onetrust outbrain pagination pop-?up popover
      read-?next recirc recommend related revcontent sidebar snackbar social sponsor subscribe
      taboola tooltip usercentrics was-?this-?helpful you-?may-?like zergnet
    ].freeze

    FURNITURE_AD_WORDS = %w[slot unit container wrapper wrap box banner block label zone space]
                         .flat_map { |word| ["ad-?#{word}", "ad-?#{word}s"] }.freeze

    FURNITURE_WORD_PATTERNS = %w[
      ccpa colophon copyright crumbs d-print-none drawer feedback follow-?us
      global-?nav left-?rail log-?in main-?nav masthead mega-?menu menubar modal
      nav nav-?bar nav-?links nav-?menu navigation no-?print opt-?in pager promoted right-?rail
      search-?bar search-?box search-?form share sharedaddy sharethis
      share-?bar share-?button share-?buttons share-?tools shares sharing
      side-?nav sign-?in sign-?up site-?nav skip skip-?link skip-?links skip-?to-?content
      table-?of-?contents toast toc toolbar top-?bar
    ].freeze

    FURNITURE_PANEL_PATTERNS = %w[
      author-?pane message-user poster-?info postprofile
      user-?details user-?extras user-?info user-?stats
    ].freeze

    def self.expand_hyphens(list)
      list.flat_map do |pattern|
        parts = pattern.split("-?")
        parts.reduce([""]) do |acc, part|
          acc.first.empty? ? [part] : acc.flat_map { |prefix| ["#{prefix}-#{part}", "#{prefix}#{part}"] }
        end
      end.uniq
    end

    def self.pivot_boundary(word, index, kind)
      escaped = Regexp.escape(word)
      lookbehind = index.zero? ? "" : "(?<=#{escaped})"
      case kind
      when :sub then lookbehind
      when :word then "(?![a-z])#{lookbehind}(?<![a-z]#{escaped})"
      when :panel then "(?![\\w-])#{lookbehind}(?<![a-z]#{escaped})"
      when :disclaimer
        "(?![a-z])#{lookbehind}(?<![a-z]#{escaped})(?<!category-#{escaped})(?<!tag-#{escaped})(?<!has-#{escaped})"
      when :signature then "(?![\\w-])#{lookbehind}(?<![a-z]#{escaped})(?<!has-#{escaped})(?<!with-#{escaped})"
      end
    end

    def self.pivot_suffix_tree(entries)
      by_next = entries.group_by { |word, _idx, _kind, pos| word[pos] }
      has_nil = by_next.key?(nil)
      non_nil_chars = by_next.keys.compact
      branches = by_next.sort_by { |ch, group| ch.nil? ? 1 : -group.size }.map do |ch, group|
        if ch.nil?
          checks = group.map { |word, idx, kind, _| pivot_boundary(word, idx, kind) }.uniq
          checks.size == 1 ? checks.first : "(?:#{checks.join("|")})"
        elsif group.size == 1
          word, idx, kind, pos = group.first
          "#{Regexp.escape(word[pos..])}#{pivot_boundary(word, idx, kind)}"
        else
          "#{Regexp.escape(ch)}#{pivot_suffix_tree(group.map { |word, idx, kind, pos| [word, idx, kind, pos + 1] })}"
        end
      end
      body = branches.size == 1 ? branches.first : "(?:#{branches.join("|")})"
      if !has_nil && non_nil_chars.size >= 2
        cc = non_nil_chars.map { |ch| ch == "-" ? "\\-" : Regexp.escape(ch) }.join
        "(?=[#{cc}])#{body}"
      else
        body
      end
    end

    def self.build_furniture_match
      sub_words = expand_hyphens(FURNITURE_SUB_PATTERNS)
      word_words = expand_hyphens(FURNITURE_WORD_PATTERNS + ["addthis"] + FURNITURE_AD_WORDS)
      panel_words = expand_hyphens(FURNITURE_PANEL_PATTERNS)
      pivots = %w[v k b f g p d s c]
      rank = pivots.each_with_index.to_h
      items = sub_words.map { |word| [word, :sub] } + word_words.map { |word| [word, :word] } +
              panel_words.map { |word| [word, :panel] } +
              %w[disclaimer disclaimers disclosures].map { |word| [word, :disclaimer] } +
              [["signature", :signature]]
      groups = Hash.new { |hash, key| hash[key] = [] }
      items.each do |word, kind|
        cands = []
        word.each_char.with_index do |ch, i|
          next unless rank.key?(ch)

          cands << [[i == word.length - 1 ? 1 : 0, rank[ch], i], ch, i]
        end
        _, pivot, idx = cands.min_by(&:first)
        groups[pivot] << [word, idx, kind]
      end
      footer_prefixes = %w[app c g global l main o page site].flat_map { |p| [p, "#{p}-"] }
                                                             .map { |p| "(?<=#{p}footer)(?<![\\w-]#{p}footer)" }
      footer_prefixes.unshift("(?<![\\w-]footer)")
      footer_tail = "ooter(?:#{footer_prefixes.join("|")})" \
                    "(?:-(?:bottom|container|inner|links|main|menu|nav|top|wrapper))?(?![\\w-])"
      parts = pivots.reverse.map do |pivot|
        words = groups[pivot]
        next if words.empty? && pivot != "f" && pivot != "d"

        non_end = words.select { |w, idx, _| idx + 1 < w.length }
        at_end = words.select { |w, idx, _| idx + 1 == w.length }
        sub_parts = []
        if pivot == "f"
          body_ne = non_end.empty? ? nil : pivot_suffix_tree(non_end.map { |w, idx, k| [w, idx, k, idx + 1] })
          chars = (non_end.map { |w, idx, _| w[idx + 1] } + ["o"]).uniq
          cc = chars.map { |ch| ch == "-" ? "\\-" : Regexp.escape(ch) }.join
          inner = body_ne ? "(?:#{body_ne}|#{footer_tail})" : footer_tail
          sub_parts << "(?=[#{cc}])#{inner}"
        elsif pivot == "d"
          body_ne = non_end.empty? ? nil : pivot_suffix_tree(non_end.map { |w, idx, k| [w, idx, k, idx + 1] })
          dfp_part = "fp(?<![a-z\\d]dfp)(?:\\d+(?:x\\d+)?)?(?![a-z\\d])"
          chars = (non_end.map { |w, idx, _| w[idx + 1] } + ["f"]).uniq
          cc = chars.map { |ch| ch == "-" ? "\\-" : Regexp.escape(ch) }.join
          inner = body_ne ? "(?:#{body_ne}|#{dfp_part})" : dfp_part
          sub_parts << "(?=[#{cc}])#{inner}"
          # "gpt-ad" is covered by the standalone "ad" branch since "-" is a boundary.
          ad_only = "(?<=ad)(?<![a-z\\d]ad)s?(?:\\d+(?:x\\d+)?)?(?![a-z\\d])"
          end_checks = at_end.map { |w, idx, k| pivot_boundary(w, idx, k) } + [ad_only]
          prev_chars = (at_end.map { |w, idx, _| w[idx - 1] } + ["a"]).uniq
          pcc = prev_chars.map { |ch| ch == "-" ? "\\-" : Regexp.escape(ch) }.join
          sub_parts << "(?<=[#{pcc}]d)(?:#{end_checks.join("|")})"
        else
          sub_parts << pivot_suffix_tree(non_end.map { |w, idx, k| [w, idx, k, idx + 1] }) unless non_end.empty?
          unless at_end.empty?
            end_checks = at_end.map { |w, idx, k| pivot_boundary(w, idx, k) }.uniq
            if at_end.all? { |_, idx, _| idx > 0 }
              prev_chars = at_end.map { |w, idx, _| w[idx - 1] }.uniq
              pcc = prev_chars.map { |ch| ch == "-" ? "\\-" : Regexp.escape(ch) }.join
              sub_parts << "(?<=[#{pcc}]#{Regexp.escape(pivot)})(?:#{end_checks.join("|")})"
            else
              sub_parts << end_checks.join("|")
            end
          end
        end
        joined = sub_parts.size == 1 ? sub_parts.first : "(?:#{sub_parts.join("|")})"
        "#{Regexp.escape(pivot)}#{joined}"
      end.compact
      Regexp.new("(?>#{parts.join("|")})").freeze
    end
    private_class_method :expand_hyphens, :pivot_boundary, :pivot_suffix_tree, :build_furniture_match

    # Equivalent to PAGE_FURNITURE, grouped by rare letters so non-matches reject early.
    FURNITURE_MATCH = build_furniture_match
    FURNITURE_MATCH_ASCII = Regexp.new(FURNITURE_MATCH.source.b, Regexp::NOENCODING).freeze

    ASCII_FOLD = Array.new(256) { |b| b >= 65 && b <= 90 ? b + 32 : b }.freeze
    ASCII_ALPHA = Array.new(256, false).tap do |a|
      (65..90).each { |b| a[b] = true }
      (97..122).each { |b| a[b] = true }
    end.freeze
    # Lowercase letters after "ad" that cannot begin any ad* furniture word
    # (advert, adsbygoogle and adsense have their own anchors).
    AD_SKIP_LOWER = Array.new(256, false).tap do |a|
      %w[a e f g h i j k m n o p q r t v x y].each { |ch| a[ch.ord] = true }
    end.freeze
    PREFILTER_BIT_NEXT = Array.new(256, 0).tap do |a|
      ("a".."z").each_with_index { |ch, i| a[ch.ord] = a[ch.upcase.ord] = 1 << i }
      a["-".ord] = 1 << 26
    end.freeze
    PREFILTER_BIT_PREV = Array.new(256, 0).tap do |a|
      ("a".."z").each_with_index { |ch, i| a[ch.ord] = a[ch.upcase.ord] = 1 << (i + 27) }
      a["-".ord] = 1 << 53
    end.freeze
    PF_AD_EVEN = 1 << 54
    PF_D_EVEN = 1 << 55
    PF_HAS3 = 1 << 56
    PF_HAS4 = 1 << 57
    PF_HAS5 = 1 << 58
    PF_FALLBACK = 1 << 59

    def self.build_furniture_prefilter
      sub_words = expand_hyphens(FURNITURE_SUB_PATTERNS)
      word_words = expand_hyphens(FURNITURE_WORD_PATTERNS)
      panel_words = expand_hyphens(FURNITURE_PANEL_PATTERNS)
      all_words = (sub_words + word_words + panel_words +
                   %w[disclaimer disclaimers disclosures signature footer dfp header menu]).uniq
      min_words = all_words.reject { |w| all_words.any? { |other| other != w && w.include?(other) } }
      rarity = "zqxjkvbwypfgmhdcuoltrinsae-".each_char.with_index.to_h

      anchors = {}
      min_words.each do |word|
        # Include hyphen-removed forms because camelCase splits into hyphens.
        variants = if word.include?("-")
                     parts = word.split("-")
                     parts[1..].reduce([parts[0]]) { |acc, p| acc.flat_map { |r| ["#{r}-#{p}", "#{r}#{p}"] } }
                   else
                     [word]
                   end
        variants.each do |v|
          if v.length <= 5
            anchors[v] = true
          else
            best = (0..(v.length - 6)).map { |i| v[i, 6] }
                                      .min_by { |g| [rarity[g[0]] + (2 * rarity[g[1]]) + rarity[g[2]], g] }
            anchors[best] = true
          end
        end
      end

      s2 = Array.new(128 * 128, nil)
      h3 = {}
      h4 = {}
      h5 = {}
      h6 = {}
      anchors.each_key do |g|
        b0 = g.getbyte(0)
        b1 = g.getbyte(1)
        b2 = g.getbyte(2)
        st0 = (b0 << 7) | b1
        st1 = (b1 << 7) | b2
        m0 = (s2[st0] || 0) | PREFILTER_BIT_NEXT[b2]
        m1 = (s2[st1] || 0) | PREFILTER_BIT_PREV[b0]
        case g.bytesize
        when 3
          m0 |= PF_HAS3
          m1 |= PF_HAS3
          h3[(st0 << 7) | b2] = true
        when 4
          m0 |= PF_HAS4
          m1 |= PF_HAS4
          h4[(st0 << 14) | (b2 << 7) | g.getbyte(3)] = true
        when 5
          m0 |= PF_HAS5
          m1 |= PF_HAS5
          h5[(st0 << 21) | (b2 << 14) | (g.getbyte(3) << 7) | g.getbyte(4)] = true
        else
          h6[(st0 << 28) | (b2 << 21) | (g.getbyte(3) << 14) | (g.getbyte(4) << 7) | g.getbyte(5)] = true
        end
        s2[st0] = m0
        s2[st1] = m1
      end
      s2[(97 << 7) | 100] = (s2[(97 << 7) | 100] || 0) | PF_AD_EVEN
      128.times do |x|
        st_d = (100 << 7) | x
        s2[st_d] = (s2[st_d] || 0) | PF_D_EVEN
        st_b1 = (91 << 7) | x
        s2[st_b1] = (s2[st_b1] || 0) | PF_FALLBACK
        st_b2 = (x << 7) | 91
        s2[st_b2] = (s2[st_b2] || 0) | PF_FALLBACK
      end
      [fold_bigram_table(s2), h3.freeze, h4.freeze, h5.freeze, h6.freeze]
    end

    def self.fold_bigram_table(table)
      folded = Array.new(128 * 128, nil)
      128.times do |b0|
        f0 = ASCII_FOLD[b0]
        128.times do |b1|
          val = table[(f0 << 7) | ASCII_FOLD[b1]]
          folded[(b0 << 7) | b1] = val if val
        end
      end
      folded.freeze
    end

    def self.build_trigram_prefilter(trigrams, extra_bigrams: nil)
      # Two-byte lookup table checking for any of the given 3-grams or 2-grams
      # case-insensitively. "[" falls back to full normalization so Tailwind
      # arbitrary values cannot hide a word.
      s2 = Array.new(128 * 128, nil)
      trigrams.each do |w|
        b0 = w.getbyte(0)
        b1 = w.getbyte(1)
        b2 = w.getbyte(2)
        st0 = (b0 << 7) | b1
        st1 = (b1 << 7) | b2
        s2[st0] = (s2[st0] || 0) | PREFILTER_BIT_NEXT[b2]
        s2[st1] = (s2[st1] || 0) | PREFILTER_BIT_PREV[b0]
      end
      if extra_bigrams
        extra_bigrams.each do |bg|
          b0 = bg.getbyte(0)
          b1 = bg.getbyte(1)
          st = (b0 << 7) | b1
          s2[st] = (s2[st] || 0) | PF_FALLBACK
          128.times do |x|
            st_odd = (x << 7) | b0
            s2[st_odd] = (s2[st_odd] || 0) | PREFILTER_BIT_NEXT[b1]
          end
        end
      end
      128.times do |x|
        st_b1 = (91 << 7) | x
        s2[st_b1] = (s2[st_b1] || 0) | PF_FALLBACK
        st_b2 = (x << 7) | 91
        s2[st_b2] = (s2[st_b2] || 0) | PF_FALLBACK
      end
      fold_bigram_table(s2)
    end

    def self.build_weight_prefilter
      # Every branch of POSITIVE or NEGATIVE contains one of these 4-grams or "hid".
      grams = %w[
        text ntry stor body blog main page pagi post ticl nten
        foot bann ombx tbra utbo deba gdpr tags dget romo yscr nsor oppi
        sthe shar omme com- edia meta -ad- elat ntac scro
      ]
      s2 = Array.new(128 * 128, nil)
      h4 = {}
      grams.each do |g|
        b0 = g.getbyte(0)
        b1 = g.getbyte(1)
        b2 = g.getbyte(2)
        st0 = (b0 << 7) | b1
        st1 = (b1 << 7) | b2
        s2[st0] = (s2[st0] || 0) | PREFILTER_BIT_NEXT[b2]
        s2[st1] = (s2[st1] || 0) | PREFILTER_BIT_PREV[b0]
        h4[(st0 << 14) | (b2 << 7) | g.getbyte(3)] = true
      end
      s2[(104 << 7) | 105] = (s2[(104 << 7) | 105] || 0) | PF_AD_EVEN
      s2[(105 << 7) | 100] = (s2[(105 << 7) | 100] || 0) | PF_D_EVEN
      [fold_bigram_table(s2), h4.freeze]
    end
    private_class_method :fold_bigram_table, :build_furniture_prefilter,
                         :build_trigram_prefilter, :build_weight_prefilter

    PF_FURN_S2, PF_FURN_H3, PF_FURN_H4, PF_FURN_H5, PF_FURN_H6 = build_furniture_prefilter
    PF_SEC_S2 = build_trigram_prefilter(%w[omm squ spo epl opu ndi t-r tre iew bio bou rss tag])
    PF_PRUNER_FURN_S2 = build_trigram_prefilter(
      %w[omm squ spo epl opu ndi t-r tre iew bio bou rss tag yli tho tel tte har btn tto cta]
    )
    PF_WEIGHT_S2, PF_WEIGHT_H4 = build_weight_prefilter
    PF_REVIEW_S2 = build_trigram_prefilter(
      %w[mon ito ipt iew tin que qna q-a qan yot zaa jdg udg oke mpe oox pil r-r prr nip jun rvw ruk],
      extra_bigrams: %w[bv]
    )
    PF_AUTHOR_S2 = build_trigram_prefilter(%w[ern r-n uth ost eat])
    PF_PANEL_S2 = build_trigram_prefilter(%w[rof inf uth use])

    def self.scan_trigram_raw?(raw, table, check_tail = false)
      return true unless raw.ascii_only?

      len = raw.bytesize
      return false if len < 3

      bn = PREFILTER_BIT_NEXT
      bp = PREFILTER_BIT_PREV
      i = 0
      lim = len - 1
      prev_b = 0
      while i < lim
        b0 = raw.getbyte(i)
        b1 = raw.getbyte(i + 1)
        if (m = table[(b0 << 7) | b1])
          return true if (m & PF_FALLBACK) != 0
          return true if i + 2 < len && (m & bn[raw.getbyte(i + 2)]) != 0
          return true if i > 0 && (m & bp[prev_b]) != 0
        end
        prev_b = b1
        i += 2
      end
      if check_tail && i < len
        b0 = raw.getbyte(i)
        return true if b0 == 91
        if (m = table[(prev_b << 7) | b0])
          return true if (m & PF_FALLBACK) != 0
          return true if i >= 2 && (m & bp[raw.getbyte(i - 2)]) != 0
        end
      end
      false
    end
    private_class_method :scan_trigram_raw?

    def self.might_be_noise_raw?(raw)
      return true unless raw.ascii_only?

      len = raw.bytesize
      return false if len < 2

      t = PF_FURN_S2
      bn = PREFILTER_BIT_NEXT
      bp = PREFILTER_BIT_PREV
      fold = ASCII_FOLD
      alpha = ASCII_ALPHA
      adskip = AD_SKIP_LOWER
      h3 = PF_FURN_H3
      h4 = PF_FURN_H4
      h5 = PF_FURN_H5
      h6 = PF_FURN_H6
      i = 0
      lim = len - 1
      prev_b = 0
      while i < lim
        b0 = raw.getbyte(i)
        b1 = raw.getbyte(i + 1)
        if (m = t[(b0 << 7) | b1])
          return true if (m & PF_FALLBACK) != 0

          if (m & PF_AD_EVEN) != 0 &&
             (i == 0 || b0 == 65 || !alpha[prev_b] || (len >= 38 && fold[prev_b] <= 102)) &&
             (i + 2 >= len || !adskip[raw.getbyte(i + 2)] || len >= 38)
            return true
          end
          if (m & PF_D_EVEN) != 0 && i > 0 && (prev_b == 97 || prev_b == 65) &&
             (i == 1 || prev_b == 65 || !alpha[raw.getbyte(i - 2)] || (len >= 38 && fold[raw.getbyte(i - 2)] <= 102)) &&
             (!adskip[b1] || len >= 38)
            return true
          end
          if i + 2 < len
            b2 = raw.getbyte(i + 2)
            if (m & bn[b2]) != 0
              k3 = (fold[b0] << 14) | (fold[b1] << 7) | fold[b2]
              return true if (m & PF_HAS3) != 0 && h3[k3]

              if i + 3 < len
                k4 = (k3 << 7) | fold[raw.getbyte(i + 3)]
                return true if (m & PF_HAS4) != 0 && h4[k4]

                if i + 4 < len
                  k5 = (k4 << 7) | fold[raw.getbyte(i + 4)]
                  return true if (m & PF_HAS5) != 0 && h5[k5]
                  return true if i + 5 < len && h6[(k5 << 7) | fold[raw.getbyte(i + 5)]]
                end
              end
            end
          end
          if i > 0 && (m & bp[prev_b]) != 0
            k3 = (fold[prev_b] << 14) | (fold[b0] << 7) | fold[b1]
            return true if (m & PF_HAS3) != 0 && h3[k3]

            if i + 2 < len
              k4 = (k3 << 7) | fold[raw.getbyte(i + 2)]
              return true if (m & PF_HAS4) != 0 && h4[k4]

              if i + 3 < len
                k5 = (k4 << 7) | fold[raw.getbyte(i + 3)]
                return true if (m & PF_HAS5) != 0 && h5[k5]
                return true if i + 4 < len && h6[(k5 << 7) | fold[raw.getbyte(i + 4)]]
              end
            end
          end
        end
        prev_b = b1
        i += 2
      end
      if i < len
        last = raw.getbyte(i)
        if (last == 100 || last == 68) && (prev_b == 97 || prev_b == 65) &&
           (i == 1 || prev_b == 65 || !alpha[raw.getbyte(i - 2)] || (len >= 38 && fold[raw.getbyte(i - 2)] <= 102))
          return true
        end
      end
      false
    end

    def self.might_be_secondary_raw?(raw)
      scan_trigram_raw?(raw, PF_SEC_S2)
    end

    def self.might_be_pruner_furn_raw?(raw)
      scan_trigram_raw?(raw, PF_PRUNER_FURN_S2)
    end

    def self.might_be_review_raw?(raw)
      scan_trigram_raw?(raw, PF_REVIEW_S2, true)
    end

    def self.might_be_author_raw?(raw)
      scan_trigram_raw?(raw, PF_AUTHOR_S2)
    end

    def self.might_be_panel_raw?(raw)
      scan_trigram_raw?(raw, PF_PANEL_S2)
    end

    def self.might_weigh_raw?(raw)
      return true unless raw.ascii_only?

      len = raw.bytesize
      return false if len < 3

      t = PF_WEIGHT_S2
      bn = PREFILTER_BIT_NEXT
      bp = PREFILTER_BIT_PREV
      fold = ASCII_FOLD
      h4 = PF_WEIGHT_H4
      i = 0
      lim = len - 1
      prev_b = 0
      while i < lim
        b0 = raw.getbyte(i)
        b1 = raw.getbyte(i + 1)
        if (m = t[(b0 << 7) | b1])
          if i + 2 < len
            b2 = raw.getbyte(i + 2)
            return true if (m & PF_AD_EVEN) != 0 && (b2 == 100 || b2 == 68)
            if (m & bn[b2]) != 0 && i + 3 < len &&
               h4[(fold[b0] << 21) | (fold[b1] << 14) | (fold[b2] << 7) | fold[raw.getbyte(i + 3)]]
              return true
            end
          end
          if i > 0
            return true if (m & PF_D_EVEN) != 0 && (prev_b == 104 || prev_b == 72)
            if (m & bp[prev_b]) != 0 && i + 2 < len &&
               h4[(fold[prev_b] << 21) | (fold[b0] << 14) | (fold[b1] << 7) | fold[raw.getbyte(i + 2)]]
              return true
            end
          end
        end
        prev_b = b1
        i += 2
      end
      false
    end

    # Equivalent to SECONDARY, grouped by rare letters so non-matches reject early.
    SECONDARY_MATCH = /
      (?>
        q(?<=disq)us|
        g(?:(?<=trending)|(?<=tag)(?:(?<![\w-]tag)|(?<=post-tag)(?<![\w-]post-tag)|
          (?<=entry-tag)(?<![\w-]entry-tag)|(?<=article-tag)(?<![\w-]article-tag))
          s?(?:-?(?:cloud|list|links))?(?![\w-]))|
        b(?:(?<=ab)out-?the-?author|io(?:(?<=author-bio)|(?<=authorbio)))|
        p(?:opular|ond(?<=respond)(?<![a-z]respond)(?![a-z])|
          l(?:ies(?<=replies)(?<![a-z]replies)|y(?<=reply)(?<![a-z]reply))(?![a-z]))|
        s(?:(?<=rs)s(?<![a-z]rss)(?![a-z])|t(?<=most)-?(?:read|viewed))|
        c(?:omment(?!s?[-_]?(?:open|closed|enabled|disabled)))
      )
    /x.freeze
    SECONDARY_MATCH_ASCII = Regexp.new(
      SECONDARY_MATCH.source.b,
      Regexp::NOENCODING | Regexp::EXTENDED
    ).freeze

  end
end
