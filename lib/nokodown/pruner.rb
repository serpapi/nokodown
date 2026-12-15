# frozen_string_literal: true

module Nokodown
  # Final cleanup inside the selected content.
  class Pruner
    CLUSTER_CONTAINERS = "ul, ol, menu, dl, div, section, p, td, li, span, table, header, footer"
    TEXT_BLOCKS = "p, div, span, li, h1, h2, h3, h4, h5, h6, small, section, aside, figcaption, b, strong, em, i"
    TEXT_BLOCK_TAGS = TEXT_BLOCKS.split(", ").freeze
    RELATED_LINK_TAGS = %w[p li h2 h3 h4 h5 h6 strong b].freeze
    STRAY_LINE_TAGS = %w[p div span li small time].freeze
    RELATED_LINK_HASH = %w[p li h2 h3 h4 h5 h6 strong b].each_with_object({}) { |k, h| h[k] = true }.freeze
    TEXT_BLOCK_HASH = TEXT_BLOCKS.split(", ").each_with_object({}) { |k, h| h[k] = true }.freeze
    CLUSTER_CONTAINER_HASH = CLUSTER_CONTAINERS.split(", ").each_with_object({}) { |k, h| h[k] = true }.freeze
    CTA_HASH = %w[a span div p].each_with_object({}) { |k, h| h[k] = true }.freeze
    STRAY_LINE_HASH = %w[p div span li small time].each_with_object({}) { |k, h| h[k] = true }.freeze
    BYL_ROLE_SELECTOR = ":is([rel=author], [itemprop*=author], [role=button])"
    ROLE_BTN_SELECTOR = "[role=button]"
    RELATED_RAW_ASCII = Regexp.new(
      '\G(?>(?:read|more|related|see|also|don|recommended|must|watch|trending|popular))'.b,
      Regexp::IGNORECASE | Regexp::NOENCODING
    ).freeze
    RELATED_RAW_UNICODE = /
      \A[\t\n\v\f\r\ \0\u0085\u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000]*
      (?>(?:read|more|related|see|also|don|recommended|must|watch|trending|popular))
    /xi.freeze
    FOLD_CHAR_BYTES = Regexp.new("\xC5\xBF|\xEF\xAC[\x80-\x86]".b, Regexp::NOENCODING)
    B_BF = "\xBF".b.freeze
    B_LIGATURE = "\xEF\xAC".b.freeze
    B_A9 = "\xA9".b.freeze
    B_LP = "(".b.freeze
    B_AMP = "&".b.freeze
    RELATED_ROOT_LITERALS = %w[
      more read see also related don must watch popular recommended trending
    ].map { |w| Regexp.new(w.b, Regexp::IGNORECASE | Regexp::NOENCODING).freeze }.freeze
    RELATED_FIRST_BYTE = begin
      tbl = Array.new(128, false)
      "rmsadwtpRMSADWTP".each_byte { |b| tbl[b] = true }
      tbl.freeze
    end
    STRAY_FIRST_BYTE = begin
      tbl = Array.new(128, false)
      "pulfPULF".each_byte { |b| tbl[b] = true }
      tbl.freeze
    end
    STRAY_PUB_1 = /updated/ni.freeze
    STRAY_PUB_2 = /published/ni.freeze
    STRAY_PUB_3 = /posted/ni.freeze
    ASCII_DIGIT_BYTES = Regexp.new("[0-9]".b, Regexp::NOENCODING)
    STRAY_FOLLOW_PRONOUN_BYTES = Regexp.new(
      'follow[\t\n\v\f\r \0\x80-\xFF]+(?:us|him|her|them|me)'.b,
      Regexp::IGNORECASE | Regexp::NOENCODING
    )
    STRAY_SOCIAL_BYTES = Regexp.new(
      "(?>(?:[tT][wW][iI][tT][tT][eE][rR]|[fF][aA][cC][eE][bB][oO][oO][kK]|" \
      "[iI][nN][sS][tT][aA][gG][rR][aA][mM]|[lL][iI][nN][kK][eE][dD][iI][nN]|" \
      "[tT][hH][rR][eE][aA][dD][sS]|[bB][lL][uU][eE][sS][kK][yY]|" \
      "[xX]|\xC5\xBF|\xE2\x84\xAA))".b,
      Regexp::NOENCODING
    )
    STRAY_FOLLOW = /follow/i.freeze
    STRAY_LINE_BLOCKS = ":is(p, div, li, blockquote, dd):not(:empty)"
    SENTENCE_CLOSE = /[.!?…。！？]["'”’»)\]]*\z/.freeze
    WORD_PAIR = /\p{L}{2}.*[[:space:]].*\p{L}{2}/m.freeze
    STRAY_LEAD_ASCII = Regexp.new(
      '\G(?>(?:published|updated|posted|last|first))'.b,
      Regexp::IGNORECASE | Regexp::NOENCODING
    ).freeze
    STRAY_LEAD_UNICODE = /
      \A[\t\n\v\f\r\ \0\u0085\u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000]*
      (?>(?:published|updated|posted|last|first))
    /xi.freeze
    COPYRIGHT_SIGN_BYTES = Regexp.new("\xC2\xA9".b, Regexp::NOENCODING)
    COPYRIGHT_RIGHTS_BYTES = /rights/ni.freeze
    COPYRIGHT_RESERVED_BYTES = /reserved/ni.freeze
    COPYRIGHT_ANY_BYTES = Regexp.new(
      "(?>(?:\xC2\xA9|\\([cC]\\)|&[cC][oO][pP][yY];|(?<=[rR][iI])[gG][hH][tT][sS]|\xC5\xBF))".b,
      Regexp::NOENCODING
    )
    COPYRIGHT_ANY_ASCII = /(?>(?:\([cC]\)|&[cC][oO][pP][yY];|(?<=[rR][iI])[gG][hH][tT][sS]))/.freeze
    COPYRIGHT_ANY_UTF8 = /(?>(?:©|\([cC]\)|&[cC][oO][pP][yY];|(?<=[rR][iI])[gG][hH][tT][sS]|ſ))/.freeze
    # Per-first-byte ASCII table mirroring Patterns::BOILERPLATE_TEXT for squished ASCII strings.
    BP_ASCII_TRAIL = '[ .:!\t\n\v\f\r>]*\z'
    BP_PER_LETTER = begin
      table = Array.new(128)
      {
        "a" => '(?:ad(?:vert(?:is(?:ement|ing))?|s?)|anzeige|' \
               'add to (?:cart|bag|basket|wish ?list|favou?rites|compare))',
        "b" => 'back to top',
        "c" => '(?:click to expand|continue reading|copy link|copied|' \
               'compare products?(?: \(\d+\))?|choose options|comments?)',
        "d" => 'direct link to this (?:heading|section)',
        "e" => '(?:email(?: this)?|enlarge this image)',
        "f" => 'filter (?:&|and) sort',
        "h" => 'hide caption',
        "i" => 'image \d+ (?:of|/) \d+',
        "j" => 'jump to (?:main )?content',
        "l" => '(?:load(?:ing(?: [a-z]+){1,2}(?= *\.{3})|ing| (?:more|less))|' \
               'link (?:copied|to this (?:heading|section)))',
        "m" => 'more options',
        "p" => '(?:paid content|permalink|photo \d+ (?:of|/) \d+|picture \d+ (?:of|/) \d+|pin it|' \
               'please enable javascript.*|print(?: this)?(?: (?:article|page))?|' \
               'pub(?:licite|licidad|blicita))',
        "q" => 'quick (?:shop|view|add)',
        "r" => 'read (?:more|less)',
        "s" => '(?:scroll to top|see (?:more|less)|select options|' \
               'share(?: on \w+|(?: this)?(?: (?:article|story|post|page))?)|' \
               'show (?:more|less|caption)|skip to (?:main )?(?:content|navigation)|' \
               'slide \d+ (?:of|/) \d+|sort by|sponsored(?: content)?)',
        "t" => '(?:this \w+ requires javascript.*|toggle caption|tweet(?: this)?)',
        "v" => 'view (?:more|less|options)',
        "w" => 'werbung',
        "y" => 'you need to enable javascript.*'
      }.each do |ch, pat|
        re = Regexp.new("\\A#{pat}#{BP_ASCII_TRAIL}".b, Regexp::IGNORECASE | Regexp::NOENCODING).freeze
        table[ch.ord] = re
        table[ch.upcase.ord] = re
      end
      digit_re = Regexp.new("\\A\\d+ ?comments?#{BP_ASCII_TRAIL}".b, Regexp::IGNORECASE | Regexp::NOENCODING).freeze
      ("0".."9").each { |d| table[d.ord] = digit_re }
      table.freeze
    end
    # First-byte class table for Patterns::BOILERPLATE_TEXT ASCII precheck:
    # 0=impossible ASCII, 1=ASCII whitespace/NUL, 2=possible letter, 3=digit, 4=non-ASCII.
    BP_B0 = begin
      t = Array.new(256, 0)
      [0, 9, 10, 11, 12, 13, 32].each { |b| t[b] = 1 }
      "abcdefhijlmpqrstvwyABCDEFHIJLMPQRSTVWY".each_byte { |b| t[b] = 2 }
      ("0".ord.."9".ord).each { |b| t[b] = 3 }
      (128..255).each { |b| t[b] = 4 }
      t.freeze
    end
    BP_FOUR_ALPHA = begin
      h = {}
      %w[
        adve anze back clic cont copy copi comp choo comm dire emai enla filt hide imag jump
        load link more paid perm phot pict plea prin publ pubb quic read scro sele shar show
        skip slid sort spon this togg twee view werb
      ].each { |w| h[(w.getbyte(0) << 24) | (w.getbyte(1) << 16) | (w.getbyte(2) << 8) | w.getbyte(3)] = true }
      h.freeze
    end
    BP_THREE_END = begin
      h = {}
      %w[ads add pin see you].each { |w| h[(w.getbyte(0) << 16) | (w.getbyte(1) << 8) | w.getbyte(2)] = true }
      " .:!\t\n\v\f\r\0>".each_byte { |b2| h[(97 << 16) | (100 << 8) | b2] = true }
      h.freeze
    end
    ASCII_WS_BYTE = begin
      t = Array.new(256, false)
      [0, 9, 10, 11, 12, 13, 32].each { |b| t[b] = true }
      t.freeze
    end
    BYLINE = /byline|author|dateline|writtenby|p-author/.freeze
    SHARE = /(?<![a-z])(?:share|sharedaddy)(?![a-z])/.freeze
    BYL_SHR_UTF8 = /
      (?>
        w(?=rittenby)|
        y(?<=by)line|
        h(?:(?<=auth)or|(?<![a-z]sh)(?<=sh)are(?:daddy)?(?![a-z]))|
        d(?=ateline)
      )
    /x.freeze
    BYL_SHR_ASCII = Regexp.new(BYL_SHR_UTF8.source.b, Regexp::NOENCODING | Regexp::EXTENDED).freeze
    # A class names a button when that is its last word, before a modifier,
    # a size or a rank: "btn", "c-button", "hero-cta", "btn--ghost",
    # "btn_medium", "button-primary". "button-text" and
    # "btn-view-author-options" name something else, and Bootstrap's
    # "btn-link" is a button that looks like a link.
    BUTTON_CLASS = /
      (?:\A|[-_])(?:btn|btns|button|buttons|cta|ctas)\d*
      (?:--[\w-]+|[-_](?:primary|secondary|tertiary|default|small|medium|large|sm|md|lg))?\z
    /x.freeze
    # Matched case-insensitively against the class and the id; no Unicode
    # letter folds to these, so it answers as downcasing first would.
    BUTTON_WORD = /btn|button|cta/i.freeze
    BUTTON_WORD_UTF8 = /(?>[bB](?:[tT][nN]|[uU][tT][tT][oO][nN])|[cC][tT][aA])/.freeze
    BUTTON_WORD_ASCII = Regexp.new(BUTTON_WORD_UTF8.source.b, Regexp::NOENCODING).freeze
    LINK_STYLED_BUTTON = /\A(?:btn|button)-link\z/.freeze
    OUTER_TABLES = "descendant::table[not(ancestor::table)]"
    LINKS_XPATH = "descendant::a[@href]"
    CARD_KEYS = 8
    CardLinks = Struct.new(:links, :keys, :read)
    CALL_TO_ACTION_PARTS = "img, picture, h1, h2, h3, h4, h5, h6, table, ul, ol, p"
    CALL_TO_ACTION_PART_NAMES = Set.new(CALL_TO_ACTION_PARTS.split(", ")).freeze
    # Inside these a button is a title, a term or a footnote marker.
    LABEL_HOLDERS = %w[h1 h2 h3 h4 h5 h6 dt th sup label summary].freeze
    LABEL_HOLDER_NAMES = Set.new(LABEL_HOLDERS).freeze
    MIN_INDEX_LENGTH = 80
    MIN_LEFT = 200
    SENTENCE_TEXT = 20
    MAX_LABEL = 40
    # A CJK character says about as much as a short word.
    WIDE = /[\p{Han}\p{Hiragana}\p{Katakana}\p{Hangul}]/.freeze
    LETTER = /\p{L}/.freeze
    CONTROLS = "input, select, textarea"
    DOWNLOAD = /\.(?:pdf|zip|docx?|xlsx?|pptx?|csv|epub|mp3|mp4|dmg|exe|msi|apk|tar|gz)\z/i.freeze

    attr_reader :initial_text_length, :any_removed, :undo_log, :saved_counts, :index_dirty

    def initialize(nodes, mode, conditional: true, urls: nil, unique_keys: false,
                   stats: nil, has_thread: true, record_undo: false, min_conditional_share: nil,
                   root_indices: nil, doc_numbered: false, streamed_placed: false, streamed_parents: nil,
                   unnumbered_nodes: false, article_page: false)
      @nodes = nodes
      @mode = mode
      @article_page = article_page
      @related_cut = 0
      @spared_line = nil
      @conditional = conditional
      @urls = urls
      @unique_keys = unique_keys
      @stats = stats
      @has_thread = has_thread
      @record_undo = record_undo
      @min_conditional_share = min_conditional_share
      @root_indices = root_indices
      @init_doc_numbered = doc_numbered
      @init_streamed_placed = streamed_placed
      @init_streamed_parents = streamed_parents
      @init_unnumbered_nodes = unnumbered_nodes
      @conditional_share_proved = nil
      @undo_log = record_undo ? [] : nil
      @saved_counts = record_undo ? {} : nil
      @any_removed = false
      @conditional_seen = 0
      @conditional_kept = 0
      @conditional_cut = 0
      @conditional_removed_links = 0
      @conditional_removed_link_nodes = nil
      @initial_text_length = 0
      @all_strict_indexed = false
      @kept_lower_bound = 0
      @furn_cl_flags = nil
      @index_dirty = false
      @stats_stale = false
      @orig_stats = nil
      @lazy_seq = 0
      @streamed_by_root = nil
    end

    def call
      indexed_ok = @stats && @stats.indexed?
      @kept_lower_bound = 0
      @all_strict_indexed = indexed_ok
      @orig_stats = @stats
      @nodes.each_with_index do |root, root_i|
        @removed = false
        @stats_stale = false
        @root_raw_bytes = nil
        @root_bytes_dirty = true
        @root_has_fold_chars = nil
        @root_idx = nil
        @root_end = nil
        @root_in_code = false
        @strict_ws = false
        @cta_candidates = nil
        @role_btn_candidates = nil
        @cta_btn_proved = nil
        @tree_headings = nil
        @tree_has_table = nil
        @root_has_thread = nil
        @root_streamed = nil
        @stats = @orig_stats
        if indexed_ok
          idx = -1
          if @root_indices && root_i < @root_indices.size
            ri = @root_indices[root_i]
            idx = ri if ri && ri >= 0 && @stats.nodes[ri] == root
          end
          if idx < 0
            k = Dom.key(root)
            idx = k ? k.to_i : -1
          end
          if idx >= 0 && @stats.nodes[idx] == root
            @root_idx = idx
            @root_end = @stats.subtree_end[idx]
            @root_in_code = Dom.in_code?(root)
          end
        end
        unless @root_idx
          @all_strict_indexed = false
          @stats = Stats.new(root, indexed: true)
          if @orig_stats
            @stats.streamed_placed = @orig_stats.streamed_placed
            @stats.streamed_parents = @orig_stats.streamed_parents
            @stats.doc_numbered = @orig_stats.doc_numbered
            @stats.unnumbered_nodes = @orig_stats.unnumbered_nodes
          else
            @stats.streamed_placed = @init_streamed_placed
            @stats.streamed_parents = @init_streamed_parents
            @stats.doc_numbered = @init_doc_numbered
            @stats.unnumbered_nodes = @init_unnumbered_nodes
          end
          @root_idx = 0
          @root_end = @stats.subtree_end[0]
          @root_in_code = Dom.in_code?(root)
        end
        if @mode == :article
          prune_article(root)
          refresh_stats_if_stale!(root)
          remove_boilerplate_text_in_index(root)
          refresh_stats_if_stale!(root)
          remove_calls_to_action_in_index(root)
          if @strict_ws && !@index_dirty && @stats.equal?(@orig_stats)
            @kept_lower_bound += @stats.chars_arr[@root_idx] || 0
          else
            @all_strict_indexed = false
          end
        else
          rb = root_bytes_for(root)
          has_tmpl = @stats.has_template && !root.at_css_impl("template").nil?
          @strict_ws = !Dom.has_rare_ws_bytes?(rb) && !has_tmpl
          remove_related_sections(root)
          remove_link_clusters(root)
          refresh_stats_if_stale!(root)
          remove_boilerplate_text_in_index(root)
          refresh_stats_if_stale!(root)
          remove_calls_to_action_in_index(root)
        end
      end
      @stats = @orig_stats
      self
    end

    def kept_at_least?(min_chars)
      @all_strict_indexed && @kept_lower_bound >= min_chars
    end

    def conditional_share_at_least?(min_share)
      !@conditional_share_proved.nil? && @conditional_share_proved >= min_share
    end

    # Share of the text conditional cleaning was given that it kept.
    def conditional_share
      seen = @conditional_seen + @conditional_cut
      seen.zero? ? 1.0 : @conditional_kept.fdiv(seen)
    end

    def conditional_share_without_cut
      @conditional_seen.zero? ? 1.0 : @conditional_kept.fdiv(@conditional_seen)
    end

    # Share of the text conditional cleaning removed that was link text.
    def removed_link_share
      removed = @conditional_seen - @conditional_kept
      return 0.0 if removed.zero?

      if @conditional_removed_link_nodes
        @conditional_removed_link_nodes.each do |node|
          @conditional_removed_links += link_text_length(node)
        end
        @conditional_removed_link_nodes = nil
      end
      @conditional_removed_links.fdiv(removed)
    end

    private

    def prune_article(root)
      raw = root.content
      @root_raw_bytes = raw.b
      @root_bytes_dirty = false
      has_tmpl = @stats.has_template && !root.at_css_impl("template").nil?
      has_rare = Dom.has_rare_ws_bytes?(@root_raw_bytes)
      @strict_ws = !has_rare && !has_tmpl
      content_length = (has_rare ? Dom.squish!(raw) : Dom.squish_no_rare!(raw)).length
      @initial_text_length += content_length
      @related_cut = 0
      remove_furniture_passes(root, content_length)
      remove_related_sections(root)
      remove_related_links_in_index(root)
      refresh_stats_if_stale!(root)
      remove_stray_lines_in_index(root)
      refresh_stats_if_stale!(root)
      clean_conditionally(root, content_length, !@removed)
      refresh_stats_if_stale!(root)
      remove_negative_headings(root)
    end

    # Boxes of links to other stories placed inside the body: "READ MORE:
    # <link>", a "More:" label over a list of headlines, a paragraph of links.
    # "More:" or "DON'T MISS" on its own.
    def related_label?(text)
      text.length <= 30 && text.match?(Patterns::RELATED_LABEL) && text.sub(Patterns::RELATED_LABEL, "").empty?
    end

    def link_density(node, text_length = Dom.text(node).length)
      return 0.0 if text_length.zero?

      link_text_length(node).fdiv(text_length)
    end

    def link_text_length(node)
      node.css_impl("a[href]").to_a.sum { |link| Dom.text(link).length }
    end

    def root_bytes_for(root)
      return @root_raw_bytes if !@root_bytes_dirty && @root_raw_bytes

      c = root.content
      c.force_encoding(Encoding::BINARY)
      @root_bytes_dirty = false
      @root_has_fold_chars = nil
      @root_raw_bytes = c
    end

    # Cached root bytes, even after removals: dropping elements can only remove
    # bytes, so a negative match against earlier bytes still holds.
    def root_superset_bytes(root)
      @root_raw_bytes || root_bytes_for(root)
    end

    def root_has_fold_chars?(bytes)
      if bytes.equal?(@root_raw_bytes)
        return @root_has_fold_chars unless @root_has_fold_chars.nil?

        return @root_has_fold_chars = fold_chars_in?(bytes)
      end
      fold_chars_in?(bytes)
    end

    def fold_chars_in?(bytes)
      (bytes.include?(B_BF) || bytes.include?(B_LIGATURE)) && bytes.match?(FOLD_CHAR_BYTES)
    end

    def has_related_words?(bytes)
      return true if root_has_fold_chars?(bytes)

      RELATED_ROOT_LITERALS.any? { |re| bytes.match?(re) }
    end

    def has_stray_pub?(bytes, has_fold_chars)
      has_fold_chars || bytes.match?(STRAY_PUB_1) || bytes.match?(STRAY_PUB_2) || bytes.match?(STRAY_PUB_3)
    end

    def has_stray_follow?(bytes, has_fold_chars)
      has_fold_chars || bytes.match?(STRAY_FOLLOW_PRONOUN_BYTES)
    end

    def has_copyright_bytes?(bytes)
      return true if root_has_fold_chars?(bytes)
      return true if bytes.include?(B_A9) && bytes.match?(COPYRIGHT_SIGN_BYTES)
      return true if bytes.match?(COPYRIGHT_RESERVED_BYTES) && bytes.match?(COPYRIGHT_RIGHTS_BYTES)

      pos = bytes.index(B_LP)
      while pos
        b1 = bytes.getbyte(pos + 1)
        return true if (b1 == 99 || b1 == 67) && bytes.getbyte(pos + 2) == 41

        pos = bytes.index(B_LP, pos + 1)
      end

      pos = bytes.index(B_AMP)
      while pos
        b1 = bytes.getbyte(pos + 1)
        if (b1 == 99 || b1 == 67) &&
           ((b2 = bytes.getbyte(pos + 2)) == 111 || b2 == 79) &&
           ((b3 = bytes.getbyte(pos + 3)) == 112 || b3 == 80) &&
           ((b4 = bytes.getbyte(pos + 4)) == 121 || b4 == 89) &&
           bytes.getbyte(pos + 5) == 59
          return true
        end

        pos = bytes.index(B_AMP, pos + 1)
      end
      false
    end

    # Turned off, it still drops unlabeled navigation, as page pruning does.
    def clean_conditionally(root, content_length, unchanged = false)
      return remove_link_clusters(root) unless @conditional

      can_prove = !@min_conditional_share.nil? && @nodes.size == 1 && @root_idx && @strict_ws && !@stats_stale
      c0 = -1
      if can_prove
        c0 = @stats.chars_arr[@root_idx] || -1
      end
      # Removing nodes cannot increase text length, so when c0 already meets
      # the threshold and removals can be undone, defer reading root.content
      # unless the remaining text falls short.
      defer_before = can_prove && !unchanged && @undo_log && c0 >= @min_conditional_share * content_length
      undo_mark = defer_before ? @undo_log.size : nil

      lazy_before = !unchanged && @nodes.size == 1 && !defer_before
      text_before =
        if unchanged
          content_length
        elsif !lazy_before && !defer_before
          raw = root.content
          @root_raw_bytes = raw.b
          @root_bytes_dirty = false
          @root_has_fold_chars = nil
          Dom.squish!(raw).length
        end
      links_before = nil
      lazy_nodes = nil
      removed_any = remove_suspicious_containers(root, content_length) do |node, inside_a|
        if lazy_before && text_before.nil?
          raw = root.content
          @root_raw_bytes = raw.b
          @root_bytes_dirty = false
          @root_has_fold_chars = nil
          text_before = Dom.squish!(raw).length
        end
        if inside_a || !links_before.nil?
          links_before ||= link_text_length(root)
        elsif node
          (lazy_nodes ||= []) << node
        else
          links_before ||= link_text_length(root)
        end
      end
      if removed_any
        if can_prove && !@stats_stale
          c1 = @stats.chars_arr[@root_idx] || -1
          bound_before = text_before ? text_before + @related_cut : content_length
          if c1 >= @min_conditional_share * bound_before
            @conditional_share_proved = @min_conditional_share
            return
          end
        end
        raw = root.content
        @root_raw_bytes = raw.b
        @root_bytes_dirty = false
        @root_has_fold_chars = nil
        text_after = Dom.squish!(raw).length
        if defer_before && text_before.nil?
          if text_after >= @min_conditional_share * content_length
            @conditional_share_proved = @min_conditional_share
            return
          end
          text_before = measure_text_before_undo_mark(root, undo_mark)
        end
        @conditional_seen += text_before
        @conditional_cut += @related_cut
        @conditional_kept += text_after
        @conditional_removed_links += links_before - link_text_length(root) if links_before
        (@conditional_removed_link_nodes ||= []).concat(lazy_nodes) if lazy_nodes
      elsif text_before
        @conditional_seen += text_before
        @conditional_kept += text_before
      end
    end

    # Temporarily reattaches the nodes removed during conditional cleaning to
    # measure the exact text length before cleaning.
    def measure_text_before_undo_mark(root, undo_mark)
      log = @undo_log
      j = log.size - 4
      while j >= undo_mark
        node = log[j + 1]
        parent = log[j + 2]
        next_s = log[j + 3]
        if parent
          next_s && next_s.parent == parent ? next_s.add_previous_sibling(node) : parent.add_child(node)
        end
        j -= 4
      end
      raw = root.content
      text_before = Dom.squish!(raw).length
      j = undo_mark
      while j < log.size
        log[j + 1].remove
        j += 4
      end
      text_before
    end

    # Innermost containers first, so an outer one is judged on what is left.
    def remove_suspicious_containers(root, content_length, &before_remove)
      removed_any = false
      has_thread = @root_has_thread.nil? ? @has_thread : @root_has_thread
      use_tree = @root_idx && !@stats.outer_ancestor_keys && !(@stats.has_keyless && @stats.shared_groups.nil?)
      tree = use_tree ? ContainerCheck::TreeIndex.build(root, @root_idx, @stats, has_thread: has_thread) : nil
      if tree
        @tree_headings = tree.headings || [] if @root_idx
        @tree_has_table = tree.root_has_table
        checker = ContainerCheck::IndexedChecker.new(
          root, content_length, tree, stats: @stats, strict_ws: @strict_ws
        )
        flags = tree.cand_flags
        nodes = tree.cand_nodes
        node_idx = tree.cand_node_idx
        forms = tree.forms
        if forms.size > 1 && (root_streamed?(root) || selector_order?)
          forms = order_cand_ids_by_css(root, forms, nodes, selector_order?)
        end
        [forms, tree.tables, tree.uls, tree.divs].each do |list|
          idx = list.length - 1
          while idx >= 0
            id = list[idx]
            idx -= 1
            fl = flags[id]
            next if (fl & ContainerCheck::TreeIndex::F_IS_PARA) != 0 || !tree.live?(id)
            next unless checker.remove?(id)

            node = nodes[id]
            before_remove&.call(node, (fl & ContainerCheck::TreeIndex::F_IN_A) != 0)
            notify_remove!
            checker.forget(id)
            remove_pruned_at(node_idx[id], node)
            removed_any = true
          end
        end
        return removed_any
      end

      if @stats && @stats.lazy_keys
        @stats.ensure_all_keys!
      end
      paragraph_keys = Dom.paragraph_keys(root)
      memo = { root: root }
      ["form, fieldset", "table", "ul", "div"].each do |selector|
        nodes = if selector == "form, fieldset" && selector_order?
                  %w[form fieldset].flat_map { |tag| root.css_impl(tag).to_a }
                else
                  root.css(selector).to_a
                end
        nodes.reverse_each do |node|
          next if paragraph_keys.include?(Dom.key(node))
          next unless ContainerCheck.new(node, content_length, paragraph_keys, memo).remove?

          before_remove&.call(nil, true)
          ContainerCheck.forget(memo, node)
          removed_any = true if remove(node)
        end
      end
      removed_any
    end

    def connected_to_root?(node, root, thread_attr)
      ancestor = node.parent
      while ancestor
        return true if ancestor == root
        return false unless ancestor[thread_attr].nil?

        ancestor = ancestor.parent
      end
      false
    end

    # Every rule removes through here: nothing inside code is furniture.
    def remove(node)
      return false if Dom.in_code?(node)

      notify_remove!
      @undo_log << nil << node << node.parent << node.next_sibling if @undo_log
      @index_dirty = true
      @stats_stale = true
      node.remove
      true
    end

    def notify_remove!
      @any_removed = true
      @removed = true
      @root_bytes_dirty = true
    end

    def remove_at(idx, node)
      return false if in_code_at?(idx)

      notify_remove!
      remove_pruned_at(idx, node)
      true
    end

    def remove_pruned_at(idx, node)
      if @stats.equal?(@orig_stats)
        @stats.remove_pruned(idx, node, @root_idx, undo_log: @undo_log, saved_counts: @saved_counts)
      else
        rem = @stats.removed_arr
        return if rem && rem[idx]

        @undo_log.push(nil, node, node.parent, node.next_sibling) if @undo_log
        @stats.remove_pruned(idx, node, @root_idx)
      end
    end

    def refresh_stats_if_stale!(root)
      return unless @stats_stale

      prev_stats = @stats
      prev_stats.ensure_all_keys! if prev_stats && prev_stats.lazy_keys
      @stats = Stats.new(root, indexed: true, has_template: prev_stats&.has_template)
      @stats.doc_numbered = prev_stats.doc_numbered if prev_stats
      @stats.has_anchors = prev_stats.has_anchors if prev_stats
      @stats.streamed_placed = prev_stats.streamed_placed if prev_stats
      @stats.streamed_parents = prev_stats.streamed_parents if prev_stats
      @stats.unnumbered_nodes = prev_stats.unnumbered_nodes if prev_stats
      @root_idx = 0
      @root_end = @stats.subtree_end[0]
      @root_in_code = Dom.in_code?(root)
      @cta_candidates = @role_btn_candidates = @cta_btn_proved = nil
      @tree_headings = @tree_has_table = @root_has_thread = nil
      @stats_stale = false
    end

    def selector_order?
      @mode == :article && @conditional && !@stats.doc_numbered
    end

    def unnumbered_detached?
      @mode == :article && @conditional && @stats && @stats.unnumbered_nodes
    end

    def root_streamed?(root)
      return false unless @stats && @stats.streamed_placed
      return @root_streamed unless @root_streamed.nil?

      parents = @stats.streamed_parents
      return @root_streamed = true if parents.nil?

      by_root = (@streamed_by_root ||= build_streamed_by_root(parents))
      sps = by_root[root.object_id]
      return @root_streamed = false if sps.nil?
      return @root_streamed = true unless @any_removed

      @root_streamed = any_live_under_root?(sps, root)
    end

    def build_streamed_by_root(parents)
      @stats.ensure_all_keys! if @stats && @stats.lazy_keys
      root_by_node = Dom::NodeMap.new
      @nodes.each do |node|
        existing = root_by_node[node]
        if existing.nil?
          root_by_node[node] = [node]
        else
          existing << node
        end
      end
      by_root = {}
      memo = Dom::NodeMap.new
      not_found = Object.new
      parents.each do |parent_node|
        path = []
        inherited = nil
        cur = parent_node
        fast = parent_node.parent
        while cur
          hit = memo.fetch(cur, not_found)
          unless hit.equal?(not_found)
            inherited = hit
            break
          end
          path << cur
          cur = cur.parent
          if fast
            fast = fast.parent
            fast = fast.parent if fast
            break if fast && fast == cur
          end
        end
        roots = inherited
        idx = path.size - 1
        while idx >= 0
          node = path[idx]
          matched = root_by_node[node]
          if matched
            roots = roots ? roots + matched : matched.dup
          end
          memo[node] = roots
          idx -= 1
        end
        roots&.each { |root| (by_root[root.object_id] ||= []) << parent_node }
      end
      by_root
    end

    def any_live_under_root?(streamed_parents, root)
      dead = Dom::NodeMap.new
      streamed_parents.each do |parent_node|
        cur = parent_node
        from_child = false
        while cur
          return true if cur == root

          nxt = cur.parent
          break unless nxt
          break if from_child && !dead.add?(cur)

          cur = nxt
          from_child = true
        end
      end
      false
    end

    def order_cand_ids_by_css(root, ids, cand_nodes, sel_order)
      @stats.ensure_all_keys! if @stats && @stats.lazy_keys
      css_nodes = if sel_order
                    %w[form fieldset].flat_map { |tag| root.css_impl(tag).to_a }
                  else
                    root.css("form, fieldset").to_a
                  end
      by_node = Dom::NodeMap.new
      ids.each do |id|
        by_node[cand_nodes[id]] = id
      end
      ordered = []
      css_nodes.each do |node|
        id = by_node[node]
        ordered << id if id
      end
      ordered
    end

    def in_code_at?(idx)
      return true if @root_in_code

      names = @stats.names_arr
      nodes = @stats.nodes
      parent_idx = @stats.parent_idx
      root_idx = @root_idx
      cur = idx
      while cur > root_idx
        nm = names[cur] || (names[cur] = nodes[cur].name)
        return true if nm == "code" || nm == "pre"

        cur = parent_idx[cur]
      end
      false
    end

    def live_at?(idx, root_idx)
      removed_arr = @stats.removed_arr
      return true unless removed_arr

      parent_idx = @stats.parent_idx
      cur = idx
      while cur > root_idx
        return false if removed_arr[cur]

        cur = parent_idx[cur]
      end
      true
    end

    def text_within_at?(idx, node, max_len, inclusive = true)
      c = @stats.chars_arr[idx] || -1
      bound = inclusive ? max_len.floor : max_len - 1
      return false if @strict_ws && c > bound
      return true if c >= 0 && (c == 0 || (2 * c - 1) <= bound)

      content = node.content
      !Dom.squishes_longer?(content, bound) && Dom.squish!(content).length <= bound
    end


    def each_live_index
      stats = @stats
      se = stats.subtree_end
      i = @root_idx + 1
      root_end = @root_end
      while i <= root_end
        rem = stats.removed_arr
        if rem && rem[i]
          i = se[i] + 1
          next
        end
        yield i
        i += 1
      end
    end

    def with_indexed_root(root)
      return yield if @root_idx && @stats && @stats.nodes[@root_idx] == root

      prev = [@stats, @root_idx, @root_end, @root_in_code, @root_raw_bytes, @root_bytes_dirty, @root_has_fold_chars]
      prev_stats = @stats
      @stats = Stats.new(root, indexed: true)
      if prev_stats
        @stats.doc_numbered = prev_stats.doc_numbered
        @stats.streamed_placed = prev_stats.streamed_placed
        @stats.streamed_parents = prev_stats.streamed_parents
        @stats.unnumbered_nodes = prev_stats.unnumbered_nodes
      end
      @root_idx = 0
      @root_end = @stats.subtree_end[0]
      @root_in_code = Dom.in_code?(root)
      @root_raw_bytes = nil
      @root_bytes_dirty = true
      @root_has_fold_chars = nil
      yield
    ensure
      if prev
        @stats, @root_idx, @root_end, @root_in_code, @root_raw_bytes, @root_bytes_dirty, @root_has_fold_chars = prev
      end
    end

  end
end
