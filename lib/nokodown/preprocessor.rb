# frozen_string_literal: true

require "json"

module Nokodown
  # Removes everything that can never be content: scripts, invisible elements,
  # form controls, embeds. Lazy-loaded images are restored first so their
  # placeholders are not mistaken for decoration.
  class Preprocessor
    BLANK = /\A[[:space:]]*\z/.freeze
    TWO_LETTERS = /\p{L}[^\p{L}]*\p{L}/m.freeze
    TWO_WORDS = /[\p{L}\p{N}][^[:space:]]*[[:space:]]+(?:[^[:space:]]+[[:space:]]+)*[^[:space:]]*[\p{L}\p{N}]/.freeze
    SENTENCE_END = /[.!?…。！？]/.freeze
    SENTENCE_CLOSES = /\A[[:space:]]*[,;:.!?)\]”’"']/.freeze
    SENTENCE_GOES_ON = /\A[[:space:]]*\p{Ll}/.freeze
    SENTENCE_REACH = 200
    ROW_GAP = /\A[[:space:]]*[,;\/|&·•]?[[:space:]]*\z/.freeze
    WORD_END = /[\p{L}\p{N}]\z/.freeze
    WORD_START = /\A[\p{L}\p{N}]/.freeze
    BUTTON_NEIGHBOURS = 3
    CODE_HOLDERS = %w[pre code].freeze
    CODE_REACH = 3
    JUNK = %w[
      script style noscript template link meta base object embed applet param canvas map area svg
      source track select option optgroup datalist progress meter keygen frame frameset portal slot
    ].join(",").freeze
    # The same set in one :is(), which Lexbor finds in less than half the
    # time. A ".//tag" XPath union is faster still, but its streaming
    # evaluation stops 10,000 levels down, and these run before deep
    # elements are flattened.
    JUNK_SELECTOR = ":is(#{JUNK})".freeze
    JUNK_TAGS = JUNK.split(",").map(&:freeze).freeze
    # XPath lists the same links in the same order as css("a"), in half the
    # time. The axis is spelled out because ".//a" stops 10,000 levels down.
    LINKS_XPATH = "descendant::a"
    EMPTY_HREF_CANDIDATES = "a:not([href^='h'], [href^='/'], [href^='#'])"
    CONTROLS = "dialog, textarea, output"
    FULL_CONTROLS = "dialog:not([open])"
    LINE_NUMBER_PRE_CSS = ":is([class*=line i], [class*=gutter i], [class*=ln-num i])"
    LINE_NUMBER_TD_CSS = "td:is([class*=line i], [class*=gutter i], [class*=ln-num i])"
    UTILITY_INPUT_TYPES = Set.new(%w[search email password]).freeze
    UTILITY_ACTION = /search|subscribe|newsletter|login|sign-?in|sign-?up/i.freeze
    DIGIT = /\d/.freeze

    # Webflow shows a sent form's message by setting its display.
    FORM_MESSAGES = Set.new(%w[w-form-done w-form-fail]).freeze
    SHOWN_STYLE = /(?:\A|;)\s*display\s*:\s*(?!none\b)[a-z]/i.freeze

    HIDDEN_CLASSES = Set.new(%w[
      hidden hide d-none is-hidden u-hidden visually-hidden visuallyhidden sr-only screen-reader-text
      screen-reader-only screenreader-only a11y-hidden offscreen invisible element-invisible
      print-only visible-print d-print-block show-for-sr w-condition-invisible
    ]).freeze

    # Found by Lexbor's selector engine, so the checks below only run on
    # elements that could be hidden. Lexbor walks the tree once for each
    # selector of a list, but once for :is() of them; the results and their
    # document order are the same.
    HIDDEN_SELECTORS = (%w[[hidden] [aria-hidden=true] [style]] +
                        (HIDDEN_CLASSES + FORM_MESSAGES).map { |name| ".#{name}" }).freeze
    HIDDEN_CANDIDATES = ":is(#{HIDDEN_SELECTORS.join(", ")})".freeze
    ATTR_HIDDEN_AND_LANDMARKS_CSS = ":is([role=main], [itemprop~=articleBody], " \
                                    "[hidden], [aria-hidden=true]:not(svg), " \
                                    "[style]:is([style*=display i][style*=none i], " \
                                    "[style*=visibility i][style*=hidden i]))"
    FUSED_PRESCAN_CSS = ":is(noscript, [role=main], [itemprop~=articleBody], " \
                        "[hidden], [aria-hidden=true]:not(svg), " \
                        "[style]:is([style*=display i][style*=none i], [style*=visibility i][style*=hidden i]))"
    FUSED_PRESCAN_NO_AB_CSS = ":is(noscript, [role=main], " \
                              "[hidden], [aria-hidden=true]:not(svg), " \
                              "[style]:is([style*=display i][style*=none i], [style*=visibility i][style*=hidden i]))"
    NON_VOID_JUNK_AND_MEDIA_CSS = ":is(script,style,noscript,template,object,embed,applet,canvas,map,svg," \
                                  "select,option,optgroup,datalist,progress,meter,keygen,frame,frameset," \
                                  "portal,slot,dialog,textarea,output,iframe,video,audio,pre,table[class])".freeze
    CONTROL_DOC_NUM_CSS = ":is(video, audio, #{JUNK}, #{CONTROLS}, " \
                          "pre [class], table[class] td[class], #{HIDDEN_SELECTORS.join(", ")})".freeze
    HIDDEN_CLASS_MAP = HIDDEN_CLASSES.each_with_object({}) { |k, h| h[k] = 1 }.merge(
      FORM_MESSAGES.each_with_object({}) { |k, h| h[k] = 2 }
    ).freeze
    TAG_JUNK = 1
    TAG_META = 2
    TAG_IFRAME = 3
    TAG_MEDIA = 4
    TAG_PICTURE = 5
    TAG_IMG = 6
    TAG_LINK = 7
    TAG_PRE = 8
    TAG_TABLE = 9
    TAG_FORM = 10
    TAG_INPUT = 11
    TAG_BUTTON = 12
    TAG_LABEL = 13
    TAG_HEADING = 14
    TAG_VOID_BREAK = 15
    TAG_FORMATTING = 16
    TAG_MAIN = 17
    TAG_ARTICLE = 18
    FUSED_TAG_DISPATCH = {}.tap do |h|
      JUNK_TAGS.each { |t| h[t] = TAG_JUNK }
      %w[dialog textarea output].each { |t| h[t] = TAG_JUNK }
      h["meta"] = TAG_META
      h["iframe"] = TAG_IFRAME
      h["video"] = TAG_MEDIA
      h["audio"] = TAG_MEDIA
      h["picture"] = TAG_PICTURE
      h["img"] = TAG_IMG
      h["a"] = TAG_LINK
      h["pre"] = TAG_PRE
      h["table"] = TAG_TABLE
      h["form"] = TAG_FORM
      h["input"] = TAG_INPUT
      h["button"] = TAG_BUTTON
      h["label"] = TAG_LABEL
      %w[h1 h2 h3 h4 h5 h6].each { |t| h[t] = TAG_HEADING }
      h["br"] = TAG_VOID_BREAK
      h["hr"] = TAG_VOID_BREAK
      %w[b big code em font i nobr s small strike strong tt u].each { |t| h[t] = TAG_FORMATTING }
      h["main"] = TAG_MAIN
      h["article"] = TAG_ARTICLE
    end.freeze
    # Maps common HTML tag names to a shared frozen name and its fused dispatch code.
    FUSED_TAG_INFO = {}.tap do |h|
      %w[
        div a li span p ul img strong h3 br h2 input td label section h4 em i figure tr b time nav button
        article ol header footer main aside table tbody thead th form h1 h5 h6 blockquote pre code small
        figcaption hr dl dt dd iframe picture source video audio svg script style template noscript meta
        link select textarea option fieldset legend canvas map area wbr col colgroup caption sup sub u s
        del ins mark abbr cite q dfn kbd samp var address details summary dialog menu
      ].each { |t| h[t.freeze] = [t.freeze, FUSED_TAG_DISPATCH[t]].freeze }
      FUSED_TAG_DISPATCH.each { |t, tc| h[t.freeze] ||= [t.freeze, tc].freeze }
    end.freeze

    # Utility classes that make a "hidden" element visible again at some breakpoint.
    RESPONSIVE_SHOW = /\A(?:(?:sm|md|lg|xl|2xl):(?:block|flex|grid|inline|inline-block|inline-flex|table|contents)|d-(?:sm|md|lg|xl|xxl)-(?:block|flex|grid|inline|inline-block|inline-flex|table))\z/.freeze

    STREAMED_LINK_SHARE = 0.5
    SUSPENSE_OPEN = %w[$ $? $!].freeze
    # The site's home page, maybe for one language ("/en/").
    HOME_LINK = %r{\A(?:(?:https?:)?//[^/?#]+)?(?:/(?:[a-z]{2}(?:[-_][a-z]{2})?/?)?(?:index\.\w+)?)?\z}i.freeze

    HIDDEN_STYLE = /(?:\A|;)\s*(?:display\s*:\s*none|visibility\s*:\s*hidden)/i.freeze

    LINE_NUMBERS = /(?<![a-z])(?:line-?numbers?(?:-rows)?|linenos?|lineno|gutter|hljs-ln-numbers|ln-num)(?![a-z])/.freeze

    # A player page on a video host: an http(s) or scheme-relative URL whose
    # host is the provider's and which has a path, not a mention of the host
    # anywhere in another URL ("mailto:x//player.vimeo.com/…").
    VIDEO_HOSTS = %r{\A(?:https?:)?//(?:www\.)?(?:(?:(?:dailymotion|youtube|youtube-nocookie|player\.vimeo|v\.qq|bilibili|live\.bilibili)\.com|
                     (?:archive|upload\.wikimedia)\.org|player\.twitch\.tv|fast\.wistia\.(?:net|com)|play\.vidyard\.com)(?::\d+)?/[^/?#\s]|
                     loom\.com/embed/)}ix.freeze

    IMAGE_URL = /\.(?:jpe?g|png|webp|gif|avif)(?:[?#]\S*)?\s*\z/i.freeze
    IMAGE_SRCSET = /\.(?:jpe?g|png|webp|gif|avif)(?:\?\S*)?\s+\d/i.freeze
    # Where lazy loaders keep the real image: high-resolution names, then
    # other loaders' names, thumbnails last.
    HIGH_RES_SRC = %w[
      data-a-hires data-src-hq data-client-src-hq data-hi-res-src data-large-src data-original data-full-src
      data-original-src data-orig-src
    ].freeze
    OTHER_LAZY_SRC = %w[
      data-src data-lazy-src data-lazy data-lazysrc data-bsrc data-iurl data-image data-img data-a-image-source
      data-fallback-src data-actualsrc data-thumb data-url data-echo data-img-src
    ].freeze
    LAZY_SRC = (HIGH_RES_SRC + OTHER_LAZY_SRC).freeze
    LAZY_SRCSET = %w[data-srcset data-lazy-srcset data-original-set].freeze
    LAZY_MARKED_ONLY = { "data-url" => true, "data-echo" => true, "data-img-src" => true }.freeze
    LAZY_SRCSET_SET = { "data-srcset" => true, "data-lazy-srcset" => true, "data-original-set" => true }.freeze
    LAZY_PRIO = {}.tap do |h|
      idx = 0
      HIGH_RES_SRC.each { |a| h[a] = (idx += 1) }
      h["data-a-dynamic-image"] = (idx += 1)
      OTHER_LAZY_SRC.each { |a| h[a] = (idx += 1) }
      LAZY_SRCSET.each { |a| h[a] = (idx += 1) }
    end.freeze
    # What a template writes for a missing value.
    NO_VALUE = /\A(?:false|true|null|nil|none|undefined|NaN)\z/i.freeze

    # Where script-driven links keep their target when they have no href.
    LINK_TARGETS = %w[data-href data-url data-target-url data-delayed-url data-fallback-url ourl rl-link-href].freeze

    # Below this many levels under <body>, elements become plain text. Page
    # analysis and rendering recurse once per level, and a thread's stack
    # (Puma serves requests in threads) runs out after a few hundred; real
    # pages nest about 20 levels deep, rarely more than 50.
    MAX_DEPTH = 64

    # Elements whose renderer reads only certain children, and the wrapper
    # their flattened text needs so it is not dropped.
    TEXT_WRAPPERS = {
      "table" => %w[tr td], "thead" => %w[tr td], "tbody" => %w[tr td], "tfoot" => %w[tr td],
      "tr" => %w[td], "dl" => %w[dd]
    }.freeze

    def self.sentence_button!(button)
      return false unless button.first_element_child.nil? && next_in_row(button).nil?

      previous = text_beside(button, :previous_sibling)
      return false unless previous

      following = text_beside(button, :next_sibling)
      return false unless following

      after = following.content
      after = after[0, SENTENCE_REACH] if after.length > SENTENCE_REACH
      return false unless after.match?(SENTENCE_CLOSES) || (after.match?(SENTENCE_GOES_ON) && after.match?(TWO_WORDS))

      before = previous.content
      before = before[-SENTENCE_REACH, SENTENCE_REACH] if before.length > SENTENCE_REACH
      opened = before.rindex(SENTENCE_END)
      return false unless (opened ? before[(opened + 1)..] : before).match?(TWO_WORDS)

      label = button.content
      return false unless label.match?(TWO_LETTERS) && !control_label?(label) && !in_code?(button)

      set_apart(button, before, label, after)
      true
    end

    def self.next_in_row(button)
      node = button
      BUTTON_NEIGHBOURS.times do
        node = node.next_sibling
        return nil if node.nil?
        return (node if node.name == "button") if node.element?
        return nil unless node.comment? || (node.text? && node.content.match?(ROW_GAP))
      end
      nil
    end

    def self.text_beside(button, direction)
      node = button
      BUTTON_NEIGHBOURS.times do
        node = node.public_send(direction)
        return nil if node.nil? || node.element?
        next if node.comment?
        return nil unless node.text?
        return node unless node.content.match?(BLANK)
      end
      nil
    end

    def self.control_label?(label)
      text = Dom.squish(label)
      text.match?(Patterns::CONTROL_LABEL) || text.match?(Patterns::BOILERPLATE_TEXT) || text.match?(Patterns::LINK_NOISE_TEXT)
    end

    def self.in_code?(button)
      node = button.parent
      CODE_REACH.times do
        return false unless node&.element?
        return true if CODE_HOLDERS.include?(node.name)

        node = node.parent
      end
      false
    end

    def self.set_apart(button, before, label, after)
      opening = before.match?(WORD_END) && label.match?(WORD_START)
      closing = after.match?(WORD_START) && label.match?(WORD_END)
      return unless opening || closing

      pieces = button.children.select(&:text?)
      first = pieces.first
      last = pieces.last
      first.content = " #{first.content}" if opening && first
      last.content = "#{last.content} " if closing && last
    end
    private_class_method :text_beside, :control_label?, :in_code?, :set_apart

    def self.video_embed?(src)
      UrlResolver.normalize(src).match?(VIDEO_HOSTS)
    end

    attr_reader :prescan_hidden, :prescan_landmarks, :marked_likes, :streamed_placed, :streamed_parents, :noscript_mutated
    attr_reader :prescan_hidden_tags, :prescan_hidden_codes, :may_have_chrome_itemtype, :doc_numbered

    # full: the whole page, or a selection of it, is converted, so only what
    # a reader cannot see goes; forms, buttons, labels and open dialogs stay.
    def initialize(body, full: false, assign_keys: true, mark_anchors: true,
                   article_body_nodes: nil, body_h1s: nil, prescan: nil)
      @body = body
      @full = full
      @assign_keys = assign_keys
      @mark_anchors = mark_anchors
      @article_body_nodes = article_body_nodes
      @initial_body_h1s = body_h1s
      @prescan = prescan
      @streamed_placed = false
      @streamed_parents = nil
      @noscript_mutated = false
      @doc_numbered = false
    end

    def call
      place_streamed_segments
      @body.xpath(".//comment()").to_a.each(&:remove)
      unwrap_noscript
      run_dom_passes
      if @assign_keys
        elements = Dom.elements(@body)
        HeadingAnchors.mark(@body, elements) if @mark_anchors
        Dom.assign_keys(@body, elements)
      elsif @mark_anchors
        HeadingAnchors.mark(@body)
      end
      self
    end

    # Runs the steps that must happen before Stats' fused cleaning walk: places
    # streamed segments, unwraps qualifying <noscript> nodes, and records the
    # prescan hits needed during the walk.
    def call_before_hidden
      @prescan_hidden = nil
      @prescan_hidden_tags = nil
      @prescan_hidden_codes = nil
      @prescan_landmarks = nil
      @body_h1s = @initial_body_h1s ? @initial_body_h1s.dup : nil
      @h1s_pre_walk = !@body_h1s.nil?
      @body_h1_logo = nil
      @body_h1_checked = nil
      @may_have_chrome_itemtype = false
      @streamed_placed = false
      @streamed_parents = nil
      @noscript_mutated = false
      @doc_numbered = false

      if @prescan
        segments = @prescan.prescan_segments
        noscripts = @prescan.prescan_noscripts
        hidden = @prescan.prescan_hidden
        hidden_tags = @prescan.prescan_hidden_tags
        hidden_codes = @prescan.prescan_hidden_codes
        landmarks = @prescan.prescan_landmarks
      else
        ab_known = !@article_body_nodes.nil?
        hits = @body.css_impl(ab_known ? FUSED_PRESCAN_NO_AB_CSS : FUSED_PRESCAN_CSS)
        if hits.empty?
          @prescan_landmarks = @article_body_nodes if ab_known && !@article_body_nodes.empty?
          return true
        end

        landmarks = ab_known && !@article_body_nodes.empty? ? @article_body_nodes.dup : nil
        segments, noscripts, hidden, hidden_tags, hidden_codes, landmarks =
          classify_prescan_nodes(hits.to_a, landmarks: landmarks, check_ab: !ab_known, collect_early: true)
      end

      full_rescan = false
      if segments
        place_streamed_segments_list(segments)
        full_rescan = true
      end
      inserted_imgs = nil
      if noscripts
        inserted_imgs = []
        if unwrap_noscript_list(noscripts, inserted_imgs)
          @noscript_mutated = true
          full_rescan = true
        elsif !inserted_imgs.empty?
          @noscript_mutated = true
        end
      end
      if full_rescan
        @may_have_chrome_itemtype = true
        @body_h1s = nil
        @h1s_pre_walk = false
        @body_h1_logo = nil
        @body_h1_checked = nil
        unless @streamed_placed && @noscript_mutated
          _, _, hidden, hidden_tags, hidden_codes, landmarks =
            classify_prescan_nodes(@body.css_impl(ATTR_HIDDEN_AND_LANDMARKS_CSS).to_a, check_ab: true)
        end
      elsif inserted_imgs && !inserted_imgs.empty?
        @may_have_chrome_itemtype = inserted_imgs.any? { |img| img.key?("itemtype") }
        _, _, hidden, hidden_tags, hidden_codes, landmarks =
          classify_prescan_nodes(inserted_imgs, hidden: hidden, hidden_tags: hidden_tags,
                                                hidden_codes: hidden_codes, landmarks: landmarks,
                                                check_ab: true)
      end
      @prescan_hidden = hidden
      @prescan_hidden_tags = hidden_tags
      @prescan_hidden_codes = hidden_codes
      @prescan_landmarks = landmarks
      true
    end

    # Completes preprocessing when the fused walk stops for pre-keyed or deep markup.
    def finish_from_deep_abort(removed_hidden = nil, removed_controls = nil, pre_total = nil, kept_hidden = nil,
                               removed_control_parents: nil, removed_h1_a_controls: nil,
                               removed_h1_a_control_parents: nil,
                               removed_panel_hidden: nil, pre_panel_ids: nil)
      @body.xpath(".//comment()").to_a.each(&:remove)
      run_dom_passes(removed_hidden: removed_hidden, removed_controls: removed_controls,
                     pre_total: pre_total, kept_hidden: kept_hidden,
                     removed_control_parents: removed_control_parents,
                     removed_h1_a_controls: removed_h1_a_controls,
                     removed_h1_a_control_parents: removed_h1_a_control_parents,
                     removed_panel_hidden: removed_panel_hidden, pre_panel_ids: pre_panel_ids)
    end

    def mark_like_meta(meta)
      parent = meta.parent
      return unless parent && !parent.key?(CardFurniture::LIKES)

      pip = parent["itemprop"]
      return unless pip && pip.split(Dom::HTML_WS).include?("interactionStatistic")

      if CardFurniture.like_counter?(parent)
        parent[CardFurniture::LIKES] = ""
        @marked_likes = true
      end
    end

    # Drops non-void junk, media and line numbers under root so root.content
    # holds only visible text when judging a large hidden page wrapper.
    def strip_junk_for_char_count(root)
      nodes = root.css_impl(NON_VOID_JUNK_AND_MEDIA_CSS)
      ln_containers = nil
      unless nodes.empty?
        nodes.to_a.each do |node|
          next unless node.parent

          nm = node.name
          if nm == "pre" || nm == "table"
            (ln_containers ||= []) << node
          elsif nm == "iframe"
            node.remove unless Preprocessor.video_embed?(node["src"])
          elsif nm == "video" || nm == "audio"
            keep_playable(node)
          else
            node.remove
          end
        end
      end

      rn = root.name
      if rn == "pre"
        remove_line_numbers_in(root, "pre")
      elsif rn == "table" && root.key?("class")
        remove_line_numbers_in(root, "table")
      end
      return unless ln_containers

      ln_containers.each do |container|
        next unless container.parent

        remove_line_numbers_in(container, container.name)
      end
    end

    def remove_line_numbers_in(container, name)
      selector = name == "pre" ? LINE_NUMBER_PRE_CSS : LINE_NUMBER_TD_CSS
      nodes = container.css_impl(selector)
      return false if nodes.empty?

      nodes.to_a.each do |node|
        node.remove if node["class"].downcase.match?(LINE_NUMBERS)
      end
      true
    end

    # Every later step reads href, which may be missing or blank. A
    # template placeholder ("{url}") is no target.
    def restore_link_target(link)
      LINK_TARGETS.each do |name|
        raw = link[name]
        next unless raw

        val = !raw.empty? && raw.getbyte(0) > 32 && raw.getbyte(-1) > 32 ? raw : raw.strip
        next if val.empty?

        link["href"] = val unless val.include?("{") || val.include?("}")
        return
      end
    end

    private

    def run_dom_passes(removed_hidden: nil, removed_controls: nil, pre_total: nil, kept_hidden: nil,
                       removed_control_parents: nil, removed_h1_a_controls: nil,
                       removed_h1_a_control_parents: nil,
                       removed_panel_hidden: nil, pre_panel_ids: nil)
      @body.css("img").to_a.each { |img| restore_and_clean_image(img) }
      @body.css("picture").to_a.each { |picture| restore_picture_source(picture) }
      @body.css_impl(EMPTY_HREF_CANDIDATES).to_a.each do |link|
        href = link["href"]
        if href.nil? || href.empty? || (href.getbyte(0) <= 32 && UrlResolver.normalize(href).empty?)
          restore_link_target(link)
        end
      end
      media_nodes = @body.css("video, audio").to_a
      @doc_numbered = true unless media_nodes.empty?
      media_nodes.each { |media| keep_playable(media) }
      @marked_likes = true if !@full && CardFurniture.mark(@body)
      junk_nodes = @body.css(JUNK_SELECTOR).to_a
      @doc_numbered = true unless junk_nodes.empty?
      junk_nodes.each(&:remove)
      ctrl_nodes = @body.css(@full ? FULL_CONTROLS : CONTROLS).to_a
      @doc_numbered = true if !@full && !ctrl_nodes.empty?
      ctrl_nodes.each(&:remove)
      @body.css("iframe").to_a.each { |iframe| iframe.remove unless Preprocessor.video_embed?(iframe["src"]) }
      ln_nodes = @body.css("pre [class], table[class] td[class]").to_a
      @doc_numbered = true unless ln_nodes.empty?
      ln_nodes.each do |node|
        node.remove if node["class"].downcase.match?(LINE_NUMBERS)
      end
      if pre_total
        remove_hidden(pre_total, removed_controls, kept_hidden,
                      removed_control_parents: removed_control_parents,
                      removed_h1_a_controls: removed_h1_a_controls,
                      removed_h1_a_control_parents: removed_h1_a_control_parents,
                      removed_panel_hidden: removed_panel_hidden, pre_panel_ids: pre_panel_ids)
      elsif (removed_hidden && !removed_hidden.empty?) || (removed_controls && !removed_controls.empty?)
        rem = 0
        removed_hidden&.each { |rn| rem += stripped_char_count(rn) }
        removed_controls&.each { |rn| rem += stripped_char_count(rn) }
        remove_hidden(Dom.char_count(@body.content) + rem, removed_controls, kept_hidden,
                      removed_control_parents: removed_control_parents,
                      removed_h1_a_controls: removed_h1_a_controls,
                      removed_h1_a_control_parents: removed_h1_a_control_parents,
                      removed_panel_hidden: removed_panel_hidden, pre_panel_ids: pre_panel_ids)
      else
        remove_hidden(nil, nil, kept_hidden,
                      removed_panel_hidden: removed_panel_hidden, pre_panel_ids: pre_panel_ids)
      end
      remove_form_controls
      flatten_deep_elements
    end

    def stripped_char_count(node)
      strip_junk_for_char_count(node)
      content = node.content
      content.empty? ? 0 : Dom.char_count(content)
    end

    def classify_prescan_nodes(nodes, hidden: nil, hidden_tags: nil, hidden_codes: nil,
                               landmarks: nil, check_ab: false, collect_early: false)
      tag_info = FUSED_TAG_INFO
      segments = nil
      noscripts = nil
      nodes.each do |node|
        raw_nm = node.name
        if (ti = tag_info[raw_nm])
          nm = ti[0]
          tc = ti[1]
        else
          nm = raw_nm
          tc = nil
        end
        if collect_early && nm == "noscript"
          (noscripts ||= []) << node
          next
        end

        has_hid = node.key?("hidden")
        if collect_early && has_hid && nm == "div" && (id = node["id"]) && id.start_with?("S:")
          (segments ||= []) << node
        end
        if node["role"] == "main" ||
           (check_ab && (ip = node["itemprop"]) && ip.include?("articleBody") && ip.split(Dom::HTML_WS).include?("articleBody"))
          (landmarks ||= []) << node
        end
        next if tc == TAG_JUNK || tc == TAG_META

        code = if has_hid
                 "H"
               elsif node["aria-hidden"] == "true"
                 "A"
               elsif (st = node["style"]) && st.match?(HIDDEN_STYLE)
                 "S"
               end
        if code
          (hidden ||= []) << node
          (hidden_tags ||= []) << nm
          (hidden_codes ||= []) << code
        end
      end
      [segments, noscripts, hidden, hidden_tags, hidden_codes, landmarks]
    end

    # Slots are found by id in a hash: an id put into a selector can break it
    # ("S:1']"). A slot inside a fallback removed for an earlier segment is gone.
    def place_streamed_segments
      candidates = @body.css_impl("[id^='S:']")
      return if candidates.empty?

      segments = []
      candidates.to_a.each { |node| segments << node if node.name == "div" && node.key?("hidden") }
      return if segments.empty?

      place_streamed_segments_list(segments)
    end

    def place_streamed_segments_list(segments)
      slots = Hash.new { |hash, number| hash[number] = [] }
      templates = @body.css("template[id^='B:'], template[id^='P:']")
      @doc_numbered = true unless templates.empty?
      templates.each { |template| slots[template["id"][2..]] << template }
      segments.each do |segment|
        slot = slots[segment["id"].delete_prefix("S:")].find { |template| template.ancestors.include?(@body) }
        next if slot.nil? || link_list?(segment)

        remove_fallback(slot) if slot["id"].start_with?("B:")
        sp = slot.parent
        if sp && %w[button video audio].include?(sp.name)
          fast = sp.parent
          while sp && %w[button video audio].include?(sp.name)
            sp = sp.parent
            if fast
              fast = fast.parent
              fast = fast.parent if fast
              break if fast && fast == sp
            end
          end
        end
        slot.replace(segment.children)
        segment.remove
        @streamed_placed = true
        (@streamed_parents ||= []) << sp if sp
      end
    end

    # What a page streams last waits on another service, and on shops and
    # news sites that is mostly carousels of recommended products and stories.
    # Made of links, such a segment stays hidden, as it is without scripts.
    def link_list?(segment)
      text = visible_char_count(segment)
      links = segment.css("a[href]").sum { |link| Dom.char_count(link.content) }
      text.positive? && links >= text * STREAMED_LINK_SHARE
    end

    # The fallback runs to the comment that closes the boundary, past any
    # boundaries nested in it ("$", "$?" or "$!" open one, "/$" closes it).
    def remove_fallback(slot)
      fallback = []
      depth = 0
      node = slot.next_sibling
      until node.nil?
        if node.comment? && SUSPENSE_OPEN.include?(node.content)
          depth += 1
        elsif node.comment? && node.content == "/$"
          break if depth.zero?

          depth -= 1
        end
        fallback << node
        node = node.next_sibling
      end
      fallback.each(&:remove) if node
    end

    # Lexbor keeps <noscript> content as text. Lazy loaders put the real <img>
    # there, and some apps (Discourse) put the whole page there for crawlers.
    def unwrap_noscript
      nodes = @body.css_impl("noscript")
      return if nodes.empty?

      unwrap_noscript_list(nodes.to_a)
    end

    def unwrap_noscript_list(noscripts, inserted_imgs = nil)
      branch2 = false
      noscripts.each do |noscript|
        next unless noscript.parent

        raw = noscript.content
        has_img = raw.include?("<img") || raw.include?("<IMG") || raw.match?(/<img/i)
        unless has_img
          next if raw.bytesize < 300
          next unless empty_without_noscript?
        end

        fragment = @body.document.fragment(raw)
        if has_img
          images = fragment.css_impl("img")
          if images.size == 1 && Dom.text(fragment).empty?
            img = images.first
            (lazy_copy(noscript, img) || noscript).replace(img)
            inserted_imgs << img if inserted_imgs
            next
          end
        end
        if Dom.char_count(fragment.content) >= 300 && empty_without_noscript?
          noscript.replace(fragment.children)
          branch2 = true
        end
      end
      branch2
    end

    def empty_without_noscript?
      @empty_without_noscript = visible_char_count < 200 if @empty_without_noscript.nil?
      @empty_without_noscript
    end

    def visible_char_count(root = @body)
      inv_nodes = root.css("script, style, noscript, template")
      @doc_numbered = true unless inv_nodes.empty?
      invisible = inv_nodes.sum { |node| Dom.char_count(node.content) }
      Dom.char_count(root.content) - invisible
    end

    # Runs last, so the text kept is only what would have been rendered, the
    # content of <noscript> included.
    def flatten_deep_elements
      @body.xpath(".#{'/*' * MAX_DEPTH}[*]").each do |node|
        text = @body.document.create_text_node(text_at(node))
        node.children.remove
        text_wrappers(node).reverse_each { |name| text = wrap(name, text) }
        node.add_child(text)
      end
    end

    # Text of every descendant, without recursion. Block boundaries and <br>
    # become line breaks, so words stay apart; <pre> keeps them as lines.
    def text_at(node)
      text = +""
      pending = node.children.to_a.reverse
      until pending.empty?
        current = pending.pop
        if current.is_a?(String)
          text << current
        elsif current.text? || current.cdata?
          text << current.content
        elsif current.name == "br"
          text << "\n"
        elsif current.element?
          boundary = Dom::BLOCK.include?(current.name)
          text << "\n" if boundary
          pending << "\n" if boundary
          pending.concat(current.children.to_a.reverse)
        end
      end
      text
    end

    # A <div> in a <dl> is read for its <dt>s and <dd>s, like the <dl>.
    def text_wrappers(node)
      return TEXT_WRAPPERS[node.name] if TEXT_WRAPPERS.key?(node.name)
      return [] unless node.name == "div"

      parent = node.parent
      parent = parent.parent while parent&.name == "div"
      parent&.name == "dl" ? %w[dd] : []
    end

    def wrap(name, child)
      element = @body.document.create_element(name)
      element.add_child(child)
      element
    end

  end
end
