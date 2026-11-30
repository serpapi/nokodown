# frozen_string_literal: true

require "json"

module Nokodown
  # Title, byline, excerpt, site name, publish date and language, from JSON-LD,
  # <meta> tags and the document, in Readability's order of preference. Runs
  # before the document is cleaned.
  class Metadata
    ARTICLE_TYPES = /\A(?:Article|AdvertiserContentArticle|NewsArticle|AnalysisNewsArticle|AskPublicNewsArticle|BackgroundNewsArticle|OpinionNewsArticle|ReportageNewsArticle|ReviewNewsArticle|Report|SatiricalArticle|ScholarlyArticle|MedicalScholarlyArticle|SocialMediaPosting|BlogPosting|LiveBlogPosting|DiscussionForumPosting|TechArticle|APIReference)\z/.freeze
    PRODUCT_TYPES = /\A(?:Product|ProductGroup|IndividualProduct|Offer|SoftwareApplication|MobileApplication|Book|Vehicle)\z/.freeze
    MICRODATA_FORUM = "[itemtype*='schema.org/DiscussionForumPosting']:not([itemprop]), " \
                      "[itemtype*='schema.org/DiscussionForumPosting'][itemprop~=mainEntity]"
    FORUM_GENERATOR = /\A\s*(?:Discourse|XenForo|vBulletin|phpBB|Invision|Vanilla|NodeBB|Flarum|MyBB)/i.freeze

    PROPERTY = /\s*(article|dc|dcterm|og|twitter)\s*:\s*(author|creator|description|published_time|title|site_name|type)\s*/i.freeze
    NAME = /\A\s*(?:(dc|dcterm|og|twitter|parsely|weibo:(?:article|webpage))\s*[-.:]\s*)?(author|creator|pub-date|description|title|site_name|application-name)\s*\z/i.freeze

    TITLE_SEPARATORS = '\|\-–—\\\/>»'
    SEPARATOR = /\s[#{TITLE_SEPARATORS}]\s/.freeze
    HIERARCHY_SEPARATOR = %r{\s[\\/>»]\s}.freeze
    SITE_NAME_SEPARATOR = "[#{TITLE_SEPARATORS}:·•]"
    WORD = /[\p{L}\p{N}]+/.freeze
    CLOSING = /\A[?!.)\]"'”’）」』】》]*/.freeze
    HEADING_END = /\G(?:\s[-–—]\s|\s*[|:·•,])/.freeze
    HOME_LINK = %r{\A(?:(?:https?:)?//[^/?#]+)?#{SiteName::ROOT_PATH}(?:[?#].*)?\z}i.freeze
    LOGO_NAME = /logo|brand|site[-_]?(?:title|name)/i.freeze
    SITE_LOGO_NAME = /logo|site[-_]?(?:title|name)/i.freeze
    SCRIPT_QUERY = /index\.[a-z]+\?/i.freeze
    UNRENDERED = %w[script style template noscript].freeze
    HEADING_MARKUP = (%w[br] + UNRENDERED).join(", ").freeze
    ENTITY_NAME = '(?:#\d+|#x\h+|[a-z][a-z\d]*);'
    ENTITY = /&#{ENTITY_NAME}/i.freeze
    BARE_AMPERSAND = /&(?!#{ENTITY_NAME})/i.freeze
    LITERAL_TEXT = "//body//text()[contains(., '&')][not(ancestor::script or ancestor::style or ancestor::noscript)]"
    PLAIN_ENTITY = /\A&(?:amp|quot|apos|lt|gt|#\d+|#x\h+);\z/i.freeze

    TITLE_KEYS = %w[dc:title dcterm:title og:title weibo:article:title weibo:webpage:title title twitter:title parsely-title].freeze
    BYLINE_KEYS = %w[dc:creator dcterm:creator author parsely-author].freeze
    EXCERPT_KEYS = %w[dc:description dcterm:description og:description weibo:article:description weibo:webpage:description description twitter:description].freeze

    def initialize(doc, url = nil)
      @doc = doc
      @url = url && url.to_s.dup.force_encoding(Encoding::UTF_8).scrub("")
    end

    def to_h
      documents = json_ld_documents
      json = json_ld(documents)
      meta = meta_values
      site_name = clean(json[:site_name] || meta["og:site_name"] || meta["application-name"])
      names = [clean(json[:site_name] || meta["og:site_name"]), application_name(meta, json)] + logo_names
      site = SiteName.new(@url, names) { @doc.css("body h1").reject { |h1| logo?(h1) }.map { |h1| tokens(heading_text(h1)) } }
      title = page_title(clean(json[:title] || first_value(meta, TITLE_KEYS)), site_name, site)
      {
        title: title && heading_title(title, site),
        site: site,
        byline: clean(json[:byline] || first_value(meta, BYLINE_KEYS) || article_author(meta)) || document_byline,
        excerpt: clean(json[:excerpt] || first_value(meta, EXCERPT_KEYS)),
        site_name: site_name,
        published_time: clean(json[:published_time] || meta["article:published_time"] || meta["parsely-pub-date"] || document_published_time),
        lang: clean(@doc.root&.[]("lang")) || clean(@doc.at_css("meta[http-equiv='content-language'], meta[http-equiv='Content-Language']")&.[]("content")),
        page_type: discussion_type(documents) || json[:type] || og_type(meta)
      }
    end

    private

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
      @doc.css("script[type='application/ld+json']").map { |script| parse_json(script.content) }
    end

    def json_ld(documents)
      items = documents.flat_map { |document| flatten(document) }
      article = items.find { |item| types(item).any? { |type| type.match?(ARTICLE_TYPES) } }
      return article_fields(article).merge(type: :article) if article

      product = items.find { |item| types(item).any? { |type| type.match?(PRODUCT_TYPES) } }
      product ? { title: string(product["name"]), type: :product } : {}
    end

    def parse_json(content)
      JSON.parse(content.sub(/\A\s*<!\[CDATA\[/, "").sub(/\]\]>\s*\z/, ""))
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
    def discussion_type(documents)
      items = documents.flat_map { |document| flatten(document) }
      declared = (items + items.flat_map { |item| flatten(item["mainEntity"]) }).flat_map { |item| types(item) }
      return :qa if declared.include?("QAPage") || @doc.at_css("[itemtype*='schema.org/QAPage']")

      forum = declared.include?("DiscussionForumPosting") || @doc.at_css(MICRODATA_FORUM)
      :forum if forum || forum_generator?
    end

    def forum_generator?
      @doc.css("meta[name=generator]").any? { |meta| meta["content"].to_s.match?(FORUM_GENERATOR) }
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

    def meta_values
      @doc.css("meta").to_a.each_with_object({}) do |meta, values|
        content = meta["content"].to_s.strip
        next if content.empty?

        if (property = meta["property"].to_s[PROPERTY])
          values[property.downcase.delete(" \t\n")] = content
        elsif (name = meta["name"].to_s).match?(NAME)
          values[name.downcase.delete(" \t\n").tr(".", ":")] = content
        end
      end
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
      Dom.squish((@doc.at_css("head title") || @doc.at_css("title"))&.content.to_s)
    end

    def shortened_title(original)
      if original.match?(SEPARATOR)
        without_last_part(original)
      elsif original.include?(": ")
        after_colon(original)
      elsif original.length > 150 || original.length < 15
        h1s = @doc.css("h1")
        h1s.size == 1 ? heading_text(h1s.first) : original
      else
        original
      end
    end

    def without_last_part(original)
      last_separator = original.enum_for(:scan, SEPARATOR).map { Regexp.last_match.begin(0) }.last
      title = original[0...last_separator]
      words(title) < 3 ? original.sub(/\A[^#{TITLE_SEPARATORS}]*[#{TITLE_SEPARATORS}]/, "") : title
    end

    def after_colon(original)
      return original if @doc.css("h1, h2").any? { |heading| Dom.text(heading) == original }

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
      @doc.css("body h1").select { |h1| logo?(h1, SITE_LOGO_NAME) }.map { |h1| heading_text(h1) }
    end

    # SEO titles wrap the page's name in sections, site names and keywords
    # ("Using the Fetch API - Web APIs | MDN"); the H1s tell which part it is.
    def heading_title(title, site)
      h1s = @doc.css("body h1")
      title_from_h1(title, h1s, site) || title_without_site_h1(title, h1s) || title
    end

    # A <br> separates words; styles and scripts are not text.
    def heading_text(heading)
      return Dom.text(heading) unless heading.at_css(HEADING_MARKUP)

      parts = []
      pending = [heading]
      until pending.empty?
        node = pending.pop
        if node.text?
          parts << node.content
        elsif node.name == "br"
          parts << " "
        elsif !UNRENDERED.include?(node.name)
          pending.concat(node.children.to_a.reverse)
        end
      end
      Dom.squish(parts.join)
    end

    # Cut only at a separator or the site's name: an H1 that is just the first
    # words of a longer name ("Trail Running" in "Trail Running Shoes for
    # Women") says less than the title. A logo H1 names the site, not the page.
    def title_from_h1(title, h1s, site)
      matches = title.enum_for(:scan, WORD).map { Regexp.last_match }
      title_words = matches.map { |match| match[0].downcase }
      h1s.each do |h1|
        h1_words = tokens(heading_text(h1))
        next if h1_words.empty? || h1_words.size >= title_words.size || title_words.first(h1_words.size) != h1_words
        next if logo?(h1)

        cut = matches[h1_words.size - 1].end(0)
        closing = title[cut..][CLOSING]
        from = cut + closing.length
        return title[0, cut] + closing if title.match?(HEADING_END, from) || site.name?(title[from..])
      end
      nil
    end

    # mdBook and similar generators end every page's title with the book's
    # name, which their menu bar shows as an H1. "Site | Page" titles end
    # with the page's H1 too, so the part kept must be a heading of the page,
    # not of the site, and of at least 3 words, as in without_last_part.
    def title_without_site_h1(title, h1s)
      separator = title.enum_for(:scan, SEPARATOR).map { Regexp.last_match }.last
      return if separator.nil?

      page = title[0, separator.begin(0)]
      site_words = tokens(title[separator.end(0)..])
      return if words(page) < 3 || site_words.empty? || h1s.none? { |h1| tokens(heading_text(h1)) == site_words }

      page if heading_text?(page)
    end

    # H1s are left out: title_from_h1 has already cut at a page H1 that starts
    # the title, so an H1 that matches here is most often the site's logo.
    def heading_text?(text)
      text_words = tokens(text)
      @doc.css("body h2, body h3").any? do |heading|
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
      nodes = [heading] + heading.css("[class], [id]").to_a
      return true if nodes.any? { |node| "#{node["class"]} #{node["id"]}".match?(names) }

      heading.css("a[href]").any? { |link| home_link?(link["href"].strip) }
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
      text.scan(WORD).map(&:downcase)
    end

    def document_byline
      node = @doc.at_css("[itemprop~=author] [itemprop~=name], [rel=author], [itemprop~=author], .byline, .author")
      return unless node

      text = Dom.text(node).sub(/\A(?:by|von|par|por)\s+/i, "")
      text if text.length.between?(1, 100)
    end

    def document_published_time
      node = @doc.at_css("[itemprop~=datePublished][datetime], [itemprop~=datePublished][content], time[pubdate][datetime]")
      node && (node["datetime"] || node["content"])
    end

    def clean(value)
      return if value.nil?

      value = value.to_s
      value = unescape(value) if value.match?(ENTITY)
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
