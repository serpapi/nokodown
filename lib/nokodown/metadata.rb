# frozen_string_literal: true

require "json"
require "strscan"

module Nokodown
  # Title, byline, excerpt, site name, publish date and language, from JSON-LD,
  # <meta> tags and the document, in Readability's order of preference. Runs
  # before the document is cleaned.
  class Metadata
    ARTICLE_TYPES = /\A(?:Article|AdvertiserContentArticle|NewsArticle|AnalysisNewsArticle|AskPublicNewsArticle|BackgroundNewsArticle|OpinionNewsArticle|ReportageNewsArticle|ReviewNewsArticle|Report|SatiricalArticle|ScholarlyArticle|MedicalScholarlyArticle|SocialMediaPosting|BlogPosting|LiveBlogPosting|DiscussionForumPosting|TechArticle|APIReference)\z/.freeze
    PRODUCT_TYPES = /\A(?:Product|ProductGroup|IndividualProduct|Offer|SoftwareApplication|MobileApplication|Book|Vehicle)\z/.freeze
    FORUM_GENERATOR = /\A\s*(?:Discourse|XenForo|vBulletin|phpBB|Invision|Vanilla|NodeBB|Flarum|MyBB)/i.freeze
    SCAN_SELECTOR = ":is([itemprop], [itemtype], meta[content], script[type='application/ld+json'], " \
                    "title, h1, base[href], form[action*='/cart/add'], time[pubdate][datetime])"
    BYLINE_SELECTOR = ":is(.byline, .author, [rel=author], [itemprop~=author])"
    BYLINE_NO_ITEMPROP_SELECTOR = ":is(.byline, .author, [rel=author])"

    PROPERTY = /\s*(article|dc|dcterm|og|twitter)\s*:\s*(author|creator|description|published_time|title|site_name|type)\s*/i.freeze
    NAME = /\A\s*(?:(dc|dcterm|og|twitter|parsely|weibo:(?:article|webpage))\s*[-.:]\s*)?(author|creator|pub-date|description|title|site_name|application-name)\s*\z/i.freeze

    TITLE_SEPARATORS = '\|\-–—\\\/>»'
    SEPARATOR = /\s[#{TITLE_SEPARATORS}]\s/.freeze
    HIERARCHY_SEPARATOR = %r{\s[\\/>»]\s}.freeze
    SITE_NAME_SEPARATOR = "[#{TITLE_SEPARATORS}:·•]"
    SITE_NAME_SEPARATOR_RE = /#{SITE_NAME_SEPARATOR}/.freeze
    TRAIL_SITE_SEP = /\s*#{SITE_NAME_SEPARATOR}\s*\z/.freeze
    LEAD_SITE_SEP = /\A\s*#{SITE_NAME_SEPARATOR}\s*/.freeze
    WORD = /[\p{L}\p{N}]+/.freeze
    ASCII_WORD = /[0-9a-z]+/.freeze
    ASCII_WORD_ANY = /[0-9A-Za-z]+/.freeze
    CLOSING = /\A[?!.)\]"'”’）」』】》]*/.freeze
    HEADING_END = /\G(?:\s[-–—]\s|\s*[|:·•,])/.freeze
    HOME_LINK = %r{\A(?:(?:https?:)?//[^/?#]+)?#{SiteName::ROOT_PATH}(?:[?#].*)?\z}i.freeze
    LOGO_NAME = /logo|brand|site[-_]?(?:title|name)/i.freeze
    SITE_LOGO_NAME = /logo|site[-_]?(?:title|name)/i.freeze
    SCRIPT_QUERY = /index\.[a-z]+\?/i.freeze
    UNRENDERED = %w[script style template noscript].freeze
    HEADING_MARKUP_SET = {
      "br" => true, "script" => true, "style" => true, "template" => true, "noscript" => true
    }.freeze
    ENTITY_NAME = '(?:#\d+|#x\h+|[a-z][a-z\d]*);'
    ENTITY = /&#{ENTITY_NAME}/i.freeze
    BARE_AMPERSAND = /&(?!#{ENTITY_NAME})/i.freeze
    LITERAL_TEXT = "//body//text()[contains(., '&')][not(ancestor::script or ancestor::style or ancestor::noscript)]"
    PLAIN_ENTITY = /\A&(?:amp|quot|apos|lt|gt|#\d+|#x\h+);\z/i.freeze

    TITLE_KEYS = %w[dc:title dcterm:title og:title weibo:article:title weibo:webpage:title title twitter:title parsely-title].freeze
    BYLINE_KEYS = %w[dc:creator dcterm:creator author parsely-author].freeze
    EXCERPT_KEYS = %w[dc:description dcterm:description og:description weibo:article:description weibo:webpage:description description twitter:description].freeze
    KNOWN_META_PROPS = {
      "og:title" => "og:title", "og:description" => "og:description", "og:site_name" => "og:site_name",
      "og:type" => "og:type", "article:author" => "article:author",
      "article:published_time" => "article:published_time", "twitter:title" => "twitter:title",
      "twitter:description" => "twitter:description", "twitter:creator" => "twitter:creator",
      "dc:title" => "dc:title", "dc:creator" => "dc:creator", "dc:description" => "dc:description",
      "dcterm:title" => "dcterm:title", "dcterm:creator" => "dcterm:creator",
      "dcterm:description" => "dcterm:description"
    }.freeze
    KNOWN_META_NAMES = {
      "description" => "description", "author" => "author", "title" => "title",
      "application-name" => "application-name", "site_name" => "site_name",
      "twitter:title" => "twitter:title", "twitter:description" => "twitter:description",
      "twitter:creator" => "twitter:creator", "parsely-title" => "parsely-title",
      "parsely-author" => "parsely-author", "parsely-pub-date" => "parsely-pub-date",
      "dc.title" => "dc:title", "dc.creator" => "dc:creator", "dc.description" => "dc:description",
      "og:title" => "og:title", "og:description" => "og:description", "og:site_name" => "og:site_name"
    }.freeze
    SKIP_META_NAMES = {
      "viewport" => true, "robots" => true, "twitter:card" => true, "twitter:image" => true,
      "twitter:site" => true, "google-site-verification" => true, "theme-color" => true,
      "msapplication-TileImage" => true, "msapplication-TileColor" => true, "keywords" => true,
      "format-detection" => true, "HandheldFriendly" => true, "apple-mobile-web-app-capable" => true,
      "apple-mobile-web-app-title" => true, "referrer" => true, "twitter:url" => true,
      "twitter:domain" => true, "twitter:data1" => true, "twitter:label1" => true,
      "twitter:label2" => true, "twitter:data2" => true, "facebook-domain-verification" => true,
      "p:domain_verify" => true, "msvalidate.01" => true, "MobileOptimized" => true,
      "twitter:image:alt" => true, "next-head-count" => true, "Generator" => true,
      "msapplication-config" => true, "apple-itunes-app" => true,
      "apple-mobile-web-app-status-bar-style" => true, "shopify-digital-wallet" => true,
      "mobile-web-app-capable" => true, "shopify-checkout-api-token" => true,
      "color-scheme" => true, "next-size-adjust" => true, "norton-safeweb-site-verification" => true
    }.freeze
    SKIP_META_PROPS = {
      "og:image" => true, "og:url" => true, "og:locale" => true, "og:image:width" => true,
      "og:image:height" => true, "og:image:type" => true, "og:image:alt" => true,
      "og:image:secure_url" => true, "article:modified_time" => true, "article:section" => true,
      "article:tag" => true, "article:publisher" => true, "fb:app_id" => true, "fb:pages" => true,
      "og:updated_time" => true, "twitter:image" => true, "twitter:card" => true,
      "og:locale:alternate" => true, "twitter:site" => true, "fb:admins" => true,
      "og:image:url" => true, "twitter:url" => true, "position" => true
    }.freeze

    def initialize(doc, url = nil, prescan_body: false)
      @doc = doc
      @url = url && url.to_s.dup.force_encoding(Encoding::UTF_8).scrub("")
      @prescan_body = prescan_body
    end

    attr_reader :base_href, :body_node, :doc_numbered, :has_chrome_itemtype, :article_body_nodes, :body_h1s
    attr_reader :prescan_ready, :prescan_noscripts, :prescan_segments, :prescan_hidden,
                :prescan_hidden_tags, :prescan_hidden_codes, :prescan_landmarks

    def product_page?(page_type)
      return page_type == :product unless page_type.nil?

      @has_product_microdata || @has_cart_form
    end

    def to_h
      scan_document
      documents = json_ld_documents
      items = documents.empty? ? [] : documents.flat_map { |document| flatten(document) }
      json = json_ld(items)
      meta = @meta_values
      site_name = clean(json[:site_name] || meta["og:site_name"] || meta["application-name"])
      names = [clean(json[:site_name] || meta["og:site_name"]), application_name(meta, json)] + logo_names
      @meta_done = false
      site = SiteName.new(@url, names) do
        if @meta_done
          @doc.css("body h1").reject { |h1| logo?(h1) }.map { |h1| tokens(heading_text(h1)) }
        else
          out = []
          body = @body_node
          if body
            i = 0
            while i < @body_h1s.size
              h1 = @body_h1s[i]
              out << body_h1_tokens(i) if inside_body?(h1) && !body_h1_logo?(i)
              i += 1
            end
          end
          out
        end
      end
      title = page_title(clean(json[:title] || first_value(meta, TITLE_KEYS)), site_name, site)
      root_lang = clean(@doc.root&.[]("lang"))
      language_meta = nil
      if root_lang.nil? && (!@content_language.nil? || !@doc_numbered)
        language_meta = @doc.at_css_impl("meta[http-equiv='content-language'], meta[http-equiv='Content-Language']")
        @doc_numbered = true if language_meta && !@doc_numbered
      end
      result = {
        title: title && heading_title(title, site),
        site: site,
        byline: clean(json[:byline] || first_value(meta, BYLINE_KEYS) || article_author(meta)) || document_byline,
        excerpt: clean(json[:excerpt] || first_value(meta, EXCERPT_KEYS)),
        site_name: site_name,
        published_time: clean(json[:published_time] || meta["article:published_time"] || meta["parsely-pub-date"] || document_published_time),
        lang: root_lang || clean(language_meta ? language_meta["content"] : @content_language),
        page_type: discussion_type(items) || json[:type] || og_type(meta)
      }
      @meta_done = true
      result
    end

    private

    def scan_document
      @meta_values = {}
      @ld_scripts = []
      @all_h1s = []
      @body_h1s = []
      @body_h1_texts = nil
      @body_h1_tokens = nil
      @body_h1_logos = nil
      @body_h1_site_logos = nil
      @head_title = nil
      @first_title = nil
      @content_language = nil
      @forum_generator = false
      @has_qa_microdata = false
      @has_forum_microdata = false
      @has_product_microdata = false
      @has_cart_form = false
      @has_chrome_itemtype = false
      @published_time_node = nil
      @has_itemprop_author = false
      @article_body_nodes = []
      @base_href = nil
      @doc_numbered = false
      @prescan_ready = false
      @prescan_noscripts = nil
      @prescan_segments = nil
      @prescan_hidden = nil
      @prescan_hidden_tags = nil
      @prescan_hidden_codes = nil
      @prescan_landmarks = nil

      root = @doc.root
      if root && root.name == "html" && standard_html_children?(root)
        scan_standard(root, @head_node, @body_node, combined: @prescan_body && !@body_node.nil?)
        return
      end

      @body_node = find_body
      @head_node = find_head
      nodes = @doc.css_impl(SCAN_SELECTOR).to_a
      nodes.each { |node| record_meta_node(node, node.name, nil, nil) }
    end

    def standard_html_children?(root)
      head = nil
      body = nil
      child = root.first_element_child
      while child
        nm = child.name
        if nm == "head" && head.nil? && body.nil?
          head = child
        elsif nm == "body" && body.nil?
          body = child
        else
          return false
        end
        child = child.next_element
      end
      @head_node = head
      @body_node = body
      true
    end

    BODY_COMBINED_SELECTOR = ":is([aria-hidden=true]:not(svg), [itemprop], " \
                             "[style]:is([style*=display i][style*=none i], [style*=visibility i][style*=hidden i]), " \
                             "[itemtype], [hidden], [role=main], meta[content], script[type='application/ld+json'], " \
                             "noscript, h1, title, base[href], form[action*='/cart/add'], time[pubdate][datetime])"

    def scan_standard(root, head, body, combined:)
      @prescan_ready = combined
      nodes = @doc.css_impl(combined ? BODY_COMBINED_SELECTOR : SCAN_SELECTOR).to_a
      return if nodes.empty?

      tag_info = Preprocessor::FUSED_TAG_INFO
      noscripts = nil
      segments = nil
      hidden = nil
      hidden_tags = nil
      hidden_codes = nil
      landmarks = nil
      in_body = false
      i = 0
      len = nodes.size
      while i < len
        node = nodes[i]
        unless in_body
          p = node.parent
          if head && p == head
            record_meta_node(node, node.name, true, false)
            i += 1
            next
          elsif node == root || (head && node == head)
            record_itemtype(node) if node.key?("itemtype")
            record_itemprop(node, false) if node.key?("itemprop")
            i += 1
            next
          elsif body && node == body
            record_itemtype(node) if node.key?("itemtype")
            record_itemprop(node, false) if node.key?("itemprop")
            in_body = true
            i += 1
            next
          elsif head && inside_head_from?(p, head, body)
            record_meta_node(node, node.name, true, false)
            i += 1
            next
          end
          in_body = true
        end
        unless combined
          record_meta_node(node, node.name, false, true)
          i += 1
          next
        end

        raw_nm = node.name
        if (ti = tag_info[raw_nm])
          nm = ti[0]
          tc = ti[1]
        else
          nm = raw_nm
          tc = nil
        end
        if nm == "noscript"
          (noscripts ||= []) << node
          record_itemtype(node) if node.key?("itemtype")
          record_itemprop(node, true) if node.key?("itemprop")
          i += 1
          next
        end
        record_meta_node(node, nm, false, true)
        has_hid = node.key?("hidden")
        if has_hid && nm == "div" && (id = node["id"]) && id.start_with?("S:")
          (segments ||= []) << node
        end
        (landmarks ||= []) << node if node.key?("role") && node["role"] == "main"
        if tc != Preprocessor::TAG_JUNK && tc != Preprocessor::TAG_META
          code = if has_hid
                   "H"
                 elsif node["aria-hidden"] == "true"
                   "A"
                 elsif (st = node["style"]) && st.match?(Preprocessor::HIDDEN_STYLE)
                   "S"
                 end
          if code
            (hidden ||= []) << node
            (hidden_tags ||= []) << nm
            (hidden_codes ||= []) << code
          end
        end
        i += 1
      end
      return unless combined

      if !@article_body_nodes.empty?
        landmarks = landmarks ? (@article_body_nodes + landmarks) : @article_body_nodes.dup
      end
      @prescan_noscripts = noscripts
      @prescan_segments = segments
      @prescan_hidden = hidden
      @prescan_hidden_tags = hidden_tags
      @prescan_hidden_codes = hidden_codes
      @prescan_landmarks = landmarks
    end

    def inside_head_from?(node, head, body)
      while node
        return true if node == head
        return false if body && node == body

        node = node.parent
      end
      false
    end

    def find_body
      find_root_child("body") || @doc.at_css_impl("body")
    end

    def find_head
      find_root_child("head")
    end

    def find_root_child(name)
      root = @doc.root
      return unless root

      child = root.first_element_child
      while child
        return child if child.name == name

        child = child.next_element
      end
      nil
    end

    def record_meta_node(node, name, in_head, in_body)
      case name
      when "meta"
        record_meta(node)
      when "script"
        @ld_scripts << node if node["type"] == "application/ld+json"
      when "title"
        @first_title ||= node
        @head_title ||= node if in_head.nil? ? inside_head?(node) : in_head
      when "h1"
        @all_h1s << node
        @body_h1s << node if in_body.nil? ? inside_body?(node) : in_body
      when "base"
        @base_href ||= node["href"] if node.key?("href")
      when "form"
        @has_cart_form = true if node["action"].to_s.include?("/cart/add")
      when "time"
        if @published_time_node.nil? && node.key?("pubdate") && node.key?("datetime")
          @published_time_node = node
        end
      end
      record_itemtype(node) if node.key?("itemtype")
      record_itemprop(node, in_body) if node.key?("itemprop")
    end

    def record_itemprop(node, in_body = nil)
      ip = node["itemprop"]
      return if ip.nil?

      if @published_time_node.nil? && ip.include?("datePublished") &&
         (node.key?("datetime") || node.key?("content")) &&
         ip.split(Dom::HTML_WS).include?("datePublished")
        @published_time_node = node
      end
      if !@has_itemprop_author && ip.include?("author") && ip.split(Dom::HTML_WS).include?("author")
        @has_itemprop_author = true
      end
      if ip.include?("articleBody") && ip.split(Dom::HTML_WS).include?("articleBody") && (in_body.nil? ? inside_body?(node) : in_body)
        @article_body_nodes << node
      end
    end

    def record_meta(node)
      if @content_language.nil?
        equiv = node["http-equiv"]
        if equiv == "content-language" || equiv == "Content-Language"
          content = node["content"]
          return if content.nil?

          @content_language = content
        end
      end
      prop = node["property"]
      if prop
        if (known = KNOWN_META_PROPS[prop])
          content ||= node["content"]
          return if content.nil?

          unless @forum_generator
            mname = node["name"]
            @forum_generator = true if mname == "generator" && content.match?(FORUM_GENERATOR)
          end
          stripped = content.strip
          @meta_values[known] = stripped unless stripped.empty?
          return
        elsif !SKIP_META_PROPS[prop] && (property = prop[PROPERTY])
          content ||= node["content"]
          return if content.nil?

          unless @forum_generator
            mname = node["name"]
            @forum_generator = true if mname == "generator" && content.match?(FORUM_GENERATOR)
          end
          stripped = content.strip
          @meta_values[property.downcase.delete(" \t\n")] = stripped unless stripped.empty?
          return
        end
      end
      mname = node["name"]
      return if mname.nil? || SKIP_META_NAMES[mname]

      if mname == "generator"
        unless @forum_generator
          content ||= node["content"]
          @forum_generator = true if content && content.match?(FORUM_GENERATOR)
        end
        return
      end
      if (known = KNOWN_META_NAMES[mname])
        content ||= node["content"]
        return if content.nil?

        stripped = content.strip
        @meta_values[known] = stripped unless stripped.empty?
      elsif mname.match?(NAME)
        content ||= node["content"]
        return if content.nil?

        stripped = content.strip
        @meta_values[mname.downcase.delete(" \t\n").tr(".", ":")] = stripped unless stripped.empty?
      end
    end

    def record_itemtype(node)
      itemtype = node["itemtype"]
      return if itemtype.nil?

      @has_chrome_itemtype = true if !@has_chrome_itemtype && itemtype.match?(Patterns::CHROME_ITEMTYPES)
      @has_qa_microdata = true if !@has_qa_microdata && itemtype.include?("schema.org/QAPage")
      @has_product_microdata = true if !@has_product_microdata && itemtype.include?("schema.org/Product")
      return if @has_forum_microdata || !itemtype.include?("schema.org/DiscussionForumPosting")

      itemprop = node["itemprop"]
      @has_forum_microdata = true if itemprop.nil? || itemprop.split(Dom::HTML_WS).include?("mainEntity")
    end

    def inside_head?(node)
      head = @head_node
      ancestor = node.parent
      while ancestor
        return true if head ? ancestor == head : (ancestor.type == Stats::ELEMENT_NODE && ancestor.name == "head")

        ancestor = ancestor.parent
      end
      false
    end

    def inside_body?(node)
      body = @body_node
      return false unless body

      ancestor = node.parent
      while ancestor
        return true if ancestor == body

        ancestor = ancestor.parent
      end
      false
    end

    # Some sites set application-name to the page's own title.
    def application_name(meta, json)
      name = meta["application-name"]
      return if name.nil?

      key = tokens(name).join
      titles = [json[:title], original_title] + TITLE_KEYS.map { |title| meta[title] }
      name unless titles.any? { |title| title && tokens(title).join == key }
    end

    def first_value(meta, keys)
      keys.map { |key| meta[key] }.compact.first
    end

    def json_ld_documents
      return [] if @ld_scripts.empty?

      @ld_scripts.map { |script| parse_json(script.content) }
    end

    def json_ld(items)
      return {} if items.empty?

      article = items.find { |item| types(item).any? { |type| type.match?(ARTICLE_TYPES) } }
      return article_fields(article).merge(type: :article) if article

      product = items.find { |item| types(item).any? { |type| type.match?(PRODUCT_TYPES) } }
      product ? { title: string(product["name"]), type: :product } : {}
    end

    def parse_json(content)
      content = content.sub(/\A\s*<!\[CDATA\[/, "").sub(/\]\]>\s*\z/, "") if content.include?("CDATA")
      JSON.parse(content)
    rescue JSON::ParserError
      nil
    end

    def flatten(node)
      case node
      when Array then node.flat_map { |item| flatten(item) }
      when Hash then [node] + (node["@graph"].is_a?(Array) ? flatten(node["@graph"]) : [])
      else []
      end
    end

    def types(item)
      Array(item["@type"]).grep(String)
    end

    # Threads and Q&A pages, whose replies are content. Takes precedence over
    # the article types, since a thread declares its opening post as a
    # DiscussionForumPosting, often under mainEntity. A posting nested deeper,
    # such as an article's reader comments, does not make the page a thread.
    def discussion_type(items)
      if items.empty?
        return :qa if @has_qa_microdata
        if @has_forum_microdata
          @doc_numbered = true
          return :forum
        end
        return :forum if @forum_generator
        return nil
      end

      declared = (items + items.flat_map { |item| flatten(item["mainEntity"]) }).flat_map { |item| types(item) }
      return :qa if declared.include?("QAPage") || @has_qa_microdata
      return :forum if declared.include?("DiscussionForumPosting")

      if @has_forum_microdata
        @doc_numbered = true
        return :forum
      end
      :forum if @forum_generator
    end

    def article_fields(item)
      {
        title: article_title(string(item["name"]), string(item["headline"])),
        byline: authors(item["author"]),
        excerpt: string(item["description"]),
        site_name: item["publisher"].is_a?(Hash) ? string(item["publisher"]["name"]) : nil,
        published_time: string(item["datePublished"])
      }
    end

    # Some sites put their own name in "name" and the title in "headline":
    # prefer whichever matches the <title>.
    def article_title(name, headline)
      return name || headline unless name && headline && name != headline

      title = document_title.to_s
      Dom.similarity(headline, title) > 0.75 && Dom.similarity(name, title) <= 0.75 ? headline : name
    end

    def authors(value)
      value = [value] if value.is_a?(Hash)
      names = Array(value).map { |author| author.is_a?(Hash) ? string(author["name"]) : string(author) }.compact
      names.reject! { |name| name.match?(%r{\Ahttps?://}) }
      names.empty? ? nil : names.join(", ")
    end

    def string(value)
      value = value.first if value.is_a?(Array)
      value.is_a?(String) && !value.strip.empty? ? value.strip : nil
    end

    def article_author(meta)
      author = meta["article:author"]
      author unless author.to_s.match?(%r{\Ahttps?://})
    end

    def og_type(meta)
      type = meta["og:type"].to_s.downcase
      return :article if type.start_with?("article")

      :product if type.include?("product")
    end

    # Readability's <title> heuristics: drop the site name around a separator
    # unless that leaves too few words.
    def document_title
      original = original_title
      title = Dom.squish(shortened_title(original))
      keep_original = words(title) <= 4 &&
                      (!original.match?(HIERARCHY_SEPARATOR) || words(title) != words(original.gsub(SEPARATOR, "")) - 1)
      title = original if keep_original
      title.empty? ? nil : title
    end

    def original_title
      @original_title ||= Dom.squish((@head_title || @first_title)&.content.to_s)
    end

    def shortened_title(original)
      if original.match?(SEPARATOR)
        without_last_part(original)
      elsif original.include?(": ")
        after_colon(original)
      elsif original.length > 150 || original.length < 15
        @all_h1s.size == 1 ? heading_text(@all_h1s.first) : original
      else
        original
      end
    end

    def without_last_part(original)
      sep_begin, = last_separator_bytes(original)
      title = original.byteslice(0, sep_begin)
      words(title) < 3 ? original.sub(/\A[^#{TITLE_SEPARATORS}]*[#{TITLE_SEPARATORS}]/, "") : title
    end

    # Scans left-to-right in bytes so overlapping separators match the same
    # boundaries as String#scan without quadratic UTF-8 offset recalculation.
    def last_separator_bytes(string)
      scanner = StringScanner.new(string)
      sep_begin = nil
      sep_end = nil
      while scanner.skip_until(SEPARATOR)
        sep_end = scanner.pos
        sep_begin = sep_end - scanner.matched_size
      end
      [sep_begin, sep_end]
    end

    def after_colon(original)
      @doc_numbered = true if !@doc_numbered && (!@all_h1s.empty? || !@doc.at_css_impl("h2").nil?)
      return original if @all_h1s.any? { |heading| Dom.text(heading) == original }
      return original if @doc.css_impl("h2").to_a.any? { |heading| Dom.text(heading) == original }

      title = original[(original.rindex(":") + 1)..]
      return original[(original.index(":") + 1)..] if words(title) < 3
      return original if words(original[0...original.index(":")]) > 5

      title
    end

    def words(string)
      string.split(/\s+/).size
    end

    def strip_site_name(title, site_name)
      return title if title.nil? || site_name.nil? || title.casecmp?(site_name)
      return title unless title.match?(SITE_NAME_SEPARATOR_RE)

      sl = site_name.bytesize
      if title.ascii_only? && site_name.ascii_only? && sl > 0 &&
         site_name.getbyte(0) > 32 && site_name.getbyte(sl - 1) > 32
        s = title
        r = s.bytesize
        r -= 1 while r > 0 && ((b = s.getbyte(r - 1)) == 32 || (b >= 9 && b <= 13))
        if r > sl && s.byteslice(r - sl, sl).casecmp?(site_name)
          before = s.byteslice(0, r - sl)
          if (m = TRAIL_SITE_SEP.match(before))
            s = before.byteslice(0, m.begin(0))
          end
        end
        len = s.bytesize
        l = 0
        l += 1 while l < len && ((b = s.getbyte(l)) == 32 || (b >= 9 && b <= 13))
        if len - l > sl && s.byteslice(l, sl).casecmp?(site_name)
          after = s.byteslice(l + sl, len - l - sl)
          if (m = LEAD_SITE_SEP.match(after))
            s = after.byteslice(m.end(0), after.bytesize - m.end(0))
          end
        end
        return s.empty? ? title : s
      end

      escaped = Regexp.escape(site_name)
      stripped = title.sub(/\s*#{SITE_NAME_SEPARATOR}\s*#{escaped}\s*\z/i, "").sub(/\A\s*#{escaped}\s*#{SITE_NAME_SEPARATOR}\s*/i, "")
      stripped.empty? ? title : stripped
    end

    # A declared title that only names the site gives way to the <title>,
    # except on the home page.
    def page_title(declared, site_name, site)
      own = declared && (site.home? || !site.name?(declared) || site.leads?(declared, original_title))
      title = site.without(strip_site_name(declared, site_name)) if own
      return title if title

      document = document_page_title(site_name, site)
      document && (declared.nil? || !site.name?(document)) ? document : declared
    end

    def document_page_title(site_name, site)
      original = original_title
      title = site.without(strip_site_name(original, site_name))
      title == original ? strip_site_name(document_title, site_name) : title
    end

    # Font utilities use "brand" too ("font-family-ua-brand").
    def logo_names
      @body_h1s.each_index.filter_map { |idx| body_h1_text(idx) if body_h1_site_logo?(idx) }
    end

    # SEO titles wrap the page's name in sections, site names and keywords
    # ("Using the Fetch API - Web APIs | MDN"); the H1s tell which part it is.
    def heading_title(title, site)
      return title if @body_h1s.empty?

      title_from_h1(title, @body_h1s, site) || title_without_site_h1(title, @body_h1s) || title
    end

    # A <br> separates words; styles and scripts are not text.
    def heading_text(heading)
      fec = heading.first_element_child
      return Dom.text(heading) if fec.nil?
      return Dom.text(heading) unless heading_has_markup?(fec)

      @doc_numbered = true
      parts = []
      pending = [heading]
      until pending.empty?
        node = pending.pop
        if node.text?
          parts << node.content
        elsif node.name == "br"
          parts << " "
        elsif !UNRENDERED.include?(node.name)
          pending.concat(Dom.children(node).reverse)
        end
      end
      Dom.squish!(parts.join)
    end

    def heading_has_markup?(first_child)
      markup = HEADING_MARKUP_SET
      stack = nil
      child = first_child
      while child
        return true if markup[child.name]

        if (gc = child.first_element_child)
          if (nxt = child.next_element)
            (stack ||= []) << nxt
          end
          child = gc
          next
        end
        child = child.next_element || (stack && stack.pop)
      end
      false
    end

    def body_h1_text(idx)
      (@body_h1_texts ||= [])[idx] ||= heading_text(@body_h1s[idx])
    end

    def body_h1_tokens(idx)
      (@body_h1_tokens ||= [])[idx] ||= tokens(body_h1_text(idx))
    end

    def body_h1_logo?(idx)
      logos = (@body_h1_logos ||= [])
      val = logos[idx]
      return val unless val.nil?

      logos[idx] = logo?(@body_h1s[idx], LOGO_NAME)
    end

    def body_h1_site_logo?(idx)
      logos = (@body_h1_site_logos ||= [])
      val = logos[idx]
      return val unless val.nil?

      logos[idx] = logo?(@body_h1s[idx], SITE_LOGO_NAME)
    end

    # Cut only at a separator or the site's name: an H1 that is just the first
    # words of a longer name ("Trail Running" in "Trail Running Shoes for
    # Women") says less than the title. A logo H1 names the site, not the page.
    def title_from_h1(title, h1s, site)
      title_words = tokens(title)
      word_re = title.ascii_only? ? ASCII_WORD_ANY : WORD
      h1s.each_index do |idx|
        h1_words = body_h1_tokens(idx)
        next if h1_words.empty? || h1_words.size >= title_words.size
        next unless title_words.first(h1_words.size) == h1_words
        next if body_h1_logo?(idx)

        pos = 0
        remaining = h1_words.size
        title.scan(word_re) do
          remaining -= 1
          if remaining == 0
            pos = Regexp.last_match.end(0)
            break
          end
        end
        closing = title[pos..][CLOSING]
        from = pos + closing.length
        return title[0, pos] + closing if title.match?(HEADING_END, from) || site.name?(title[from..])
      end
      nil
    end

    # mdBook and similar generators end every page's title with the book's
    # name, which their menu bar shows as an H1. "Site | Page" titles end
    # with the page's H1 too, so the part kept must be a heading of the page,
    # not of the site, and of at least 3 words, as in without_last_part.
    def title_without_site_h1(title, h1s)
      sep_begin, sep_end = last_separator_bytes(title)
      return if sep_begin.nil?

      page = title.byteslice(0, sep_begin)
      site_words = tokens(title.byteslice(sep_end, title.bytesize - sep_end))
      return if words(page) < 3 || site_words.empty?
      return unless h1s.each_index.any? { |idx| body_h1_tokens(idx) == site_words }

      page if heading_text?(page)
    end

    # H1s are left out: title_from_h1 has already cut at a page H1 that starts
    # the title, so an H1 that matches here is most often the site's logo.
    def heading_text?(text)
      text_words = tokens(text)
      headings = @doc.css("body h2, body h3")
      @doc_numbered = true unless headings.empty?
      headings.any? do |heading|
        tokens(heading.content) == text_words && !logo?(heading) && !site_chrome?(heading)
      end
    end

    # A <header> or <footer> names the site, unless it is the header of the
    # page's <main> or <article>.
    def site_chrome?(node)
      names = Dom.ancestors_named(node, "header", "footer", "main", "article").map(&:name)
      (names & %w[header footer]).any? && (names & %w[main article]).empty?
    end

    # A logo heading links to the site's root or names itself a logo, brand or
    # site title. A <header> around an H1, or its container's classes, say too
    # little: most such H1s are the page's own title.
    def logo?(heading, names = LOGO_NAME)
      classes = heading["class"]
      id = heading["id"]
      fec = heading.first_element_child
      if (classes && classes.match?(names)) || (id && id.match?(names))
        @doc_numbered = true if !@doc_numbered && fec && !heading.at_css_impl("[class], [id]").nil?
        return true
      end
      return false if fec.nil?

      stack = nil
      child = fec
      while child
        c = child["class"]
        i = child["id"]
        @doc_numbered = true if !@doc_numbered && (c || i)
        return true if (c && c.match?(names)) || (i && i.match?(names))
        if child.name == "a" && (href = child["href"]) && home_link?(href.strip)
          @doc_numbered = true if !@doc_numbered && !heading.at_css_impl("[class], [id]").nil?
          return true
        end

        gc = child.first_element_child
        if child.name == "template"
          @doc_numbered = true if !@doc_numbered && !heading.at_css_impl("[class], [id]").nil?
          frag = child.child
          gc = frag.first_element_child if gc.nil? && frag
        end
        if gc
          if (nxt = child.next_element)
            (stack ||= []) << nxt
          end
          child = gc
          next
        end
        child = child.next_element || (stack && stack.pop)
      end
      false
    end

    # An empty href, or one that starts with a fragment or query, links to
    # the page itself, as a permalink does. Wikis link every page as
    # "index.php?Page".
    def home_link?(href)
      !href.empty? && !href.start_with?("#", "?") && href.match?(HOME_LINK) && !href.match?(SCRIPT_QUERY)
    end

    # Split before downcasing, like the title's words, which are scanned first
    # for their offsets: downcasing "İ" adds a combining dot that splits words.
    def tokens(text)
      return text.downcase.scan(ASCII_WORD) if text.ascii_only?

      text.scan(WORD).map(&:downcase)
    end

    def document_byline
      node = @doc.at_css_impl(@has_itemprop_author ? BYLINE_SELECTOR : BYLINE_NO_ITEMPROP_SELECTOR)
      return unless node

      @doc_numbered = true
      text = Dom.text(node).sub(/\A(?:by|von|par|por)\s+/i, "")
      text if text.length.between?(1, 100)
    end

    def document_published_time
      node = @published_time_node
      @doc_numbered = true if node
      node && (node["datetime"] || node["content"])
    end

    def clean(value)
      return if value.nil?

      value = value.to_s
      value = unescape(value) if value.include?("&") && value.match?(ENTITY)
      value = Dom.squish(value)
      value.empty? ? nil : value
    end

    # Lexbor decodes every entity in a textarea; bare ampersands are escaped
    # so "&copy" without a semicolon stays.
    def unescape(value)
      escaped = value.gsub("<", "&lt;").gsub(BARE_AMPERSAND, "&amp;")
      escaped = escaped.gsub(ENTITY) { |entity| !entity.match?(PLAIN_ENTITY) && literal_entities.include?(entity) ? "&amp;#{entity[1..]}" : entity }
      Nokolexbor::HTML("<textarea>#{escaped}</textarea>").at_css("textarea").text
    end

    # Entities the page's text shows as written ("keep &nbsp; in Markdown").
    def literal_entities
      @literal_entities ||= @doc.xpath(LITERAL_TEXT).flat_map { |node| node.content.scan(ENTITY) }.uniq
    end
  end
end
