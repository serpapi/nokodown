# frozen_string_literal: true

require "uri"

module Nokodown
  # Resolves hrefs against the page URL (and <base>), tolerating the malformed
  # URLs real pages contain, and shortens them to the address they point at:
  # tracking parameters, click redirectors and image resize options cost
  # tokens and tell a reader nothing.
  class UrlResolver
    # From Ruby 3.4 URI::DEFAULT_PARSER is the RFC 3986 parser, whose unescape is obsolete.
    MISS = Object.new.freeze
    URI_PARSER = defined?(URI::RFC2396_PARSER) ? URI::RFC2396_PARSER : URI::DEFAULT_PARSER
    TRACKING_PARAM = /\A(?:utm_[a-z_]+|fbclid|gclid|gclsrc|dclid|gbraid|wbraid|msclkid|yclid|igshid|mc_cid|mc_eid|_hsenc|_hsmi|mkt_tok|__s|
                       _gl|_ga|srsltid|trk|icid|cmpid|hsCtaTracking|ref_|pd_rd_[a-z]+|pf_rd_[a-z]+)\z/ix.freeze
    TRACKING_KEY = TRACKING_PARAM.source.delete_prefix('\A').delete_suffix('\z')
    TRACKING_PAIR = Regexp.new("[?&]#{TRACKING_KEY}(?=[=&]|\\z)", TRACKING_PARAM.options).freeze
    TRACKING_PAIR_FRAG = Regexp.new("[?&]#{TRACKING_KEY}(?=[=&#]|\\z)", TRACKING_PARAM.options).freeze
    TRACKING_IN_QUERY = Regexp.new("(?:\\A|&)#{TRACKING_KEY}(?:=|&|\\z)", TRACKING_PARAM.options).freeze
    PAGE_START = %r{\A\s*(?=\S)(?:(?:\.\.?/)*\.{0,2}|/)(?:\?|\s*\z)}.freeze
    # Amazon session, search-rank and affiliate parameters; on other sites
    # these names can matter (Microsoft fwlinks need linkid).
    AMAZON_PARAM = /\A(?:ref|qid|sr|th|smid|psc|crid|dib|dib_tag|spLa|sprefix|linkCode|linkId|ascsubtag|camp|creative)\z/.freeze
    AMAZON = /\A(?:www\.|smile\.)?amazon\.(?:com?\.)?[a-z]{2,3}\z/i.freeze
    AMAZON_HINT = /amazon\./i.freeze
    AMAZON_PRODUCT = %r{\A.*?/(?:dp|gp/product|gp/aw/d)/[A-Z0-9]{10}(?![A-Za-z0-9])}.freeze
    # Bestseller links put the session id after the ref segment.
    AMAZON_REF = %r{/ref=[^/]*(?:/\d{3}-\d{7}-\d{7})?\z}.freeze
    # Anchored once, so the regex engine rejects most hosts at the first
    # character instead of trying every branch from every position. Outlook
    # safelinks match at the end, in a pattern of their own: as a branch
    # here they made the engine try every position after all.
    REDIRECTOR = %r{
      \A(?:
        (?:www\.)?google\.(?:com?\.)?[a-z]{2,3}/url\z |
        (?:www\.)?youtube\.com/redirect\z |
        lm?\.facebook\.com/l\.php\z |
        go\.(?:skimresources|redirectingat)\.com/?\z |
        redirect\.viglink\.com/?\z |
        click\.linksynergy\.com/ |
        (?:www\.)?avantlink\.com/click\.php\z |
        [\w-]+\.(?:pxf|sjv)\.io/c/ |
        (?:www\.)?(?:anrdoezrs\.net|dpbolvw\.net|jdoqocy\.com|kqzyfj\.com|tkqlhce\.com)/click- |
        steamcommunity\.com/linkfilter/?\z
      )
    }xi.freeze
    SAFELINKS = %r{\.safelinks\.protection\.outlook\.com/?\z}i.freeze
    REDIRECTOR_HINT = /(?:google\.|youtube\.com|facebook\.com|skimresources|redirectingat|viglink|linksynergy|avantlink|
                       \.(?:pxf|sjv)\.io|anrdoezrs|dpbolvw|jdoqocy|kqzyfj|tkqlhce|steamcommunity|
                       safelinks\.protection\.outlook\.com)/ix.freeze
    REDIRECTOR_HTTP_ANCHORED = %r{
      \Ahttps?://(?:
        (?:www\.)?(?:google\.|youtube\.com/redirect\?|avantlink\.com/click\.php\?|
          (?:anrdoezrs\.net|dpbolvw\.net|jdoqocy\.com|kqzyfj\.com|tkqlhce\.com)/click-) |
        lm?\.facebook\.com/l\.php\? | go\.(?:skimresources|redirectingat)\.com/?\? |
        redirect\.viglink\.com/?\? | click\.linksynergy\.com/ | steamcommunity\.com/linkfilter/?\? |
        [^/?#]+\.(?:(?:pxf|sjv)\.io/c/|safelinks\.protection\.outlook\.com/?\?)
      )
    }ix.freeze
    DESTINATION_PARAM = /\A(?:url|u|murl|q)\z/.freeze
    MAX_REDIRECTS = 3
    # Image CDN size, crop and format options; the default rendition shows the
    # same picture.
    PRESENTATION_PARAM = /\A(?:fit|crop|auto|dpr|fm|fmt|resize|resMode|op_usm|ixlib|impolicy)\z/.freeze
    # Only a number is a size: Google and Bing thumbnails name the image in q.
    SIZE_PARAM = /\A(?:w|h|width|height|q|quality|wid|hei|qlt|imwidth|imheight)\z/.freeze
    NUMBER = /\A\d+(?:[.,]\d+)?\z/.freeze
    EXTENSION = /\.[A-Za-z][A-Za-z0-9]{1,4}\z/.freeze
    # Signed URLs stop working once any parameter changes.
    SIGNATURE_PARAM = /\A(?:s|sig|sign|signature|token|__token__|hdnts|expires|x-amz-[a-z-]+|x-goog-[a-z-]+|key-pair-id|
                        policy|hmac|hash|jwt|itok)\z/ix.freeze
    SIGNATURE_KEY = SIGNATURE_PARAM.source.delete_prefix('\A').delete_suffix('\z')
    SIGNATURE_IN_QUERY = Regexp.new("(?:\\A|&)#{SIGNATURE_KEY}(?:=|&|\\z)", SIGNATURE_PARAM.options).freeze
    WEB_URL_IN_QUERY = %r{https?(?::|%3A)(?:/|%2F){2}}i.freeze
    IMG_STRIP_KEY = "(?:#{TRACKING_KEY}|fit|crop|auto|dpr|fm|fmt|resize|resMode|op_usm|ixlib|impolicy|" \
                    "w|h|width|height|q|quality|wid|hei|qlt|imwidth|imheight|format|v)"
    IMG_STRIP_IN_QUERY = Regexp.new("(?:\\A|&)#{IMG_STRIP_KEY}(?:=|&|\\z)", TRACKING_PARAM.options).freeze
    MAILTO_TEL = /\A(?:mailto|tel):/i.freeze
    UNSAFE_OR_FILE = /\A\s*(?:javascript|vbscript|data|tel|sms|file):/i.freeze
    SHORTPIXEL_PROTO = %r{\A//sp-ao\.shortpixel\.ai/}i.freeze
    REL_PART = %r{(?!\.)[A-Za-z0-9\-._~!$&'()*+,;=@]++(?:/(?!\.)(?:[A-Za-z0-9\-._~!$&'()*+,;=:@]|%\h\h)*+)*+}.freeze
    PLAIN_IMAGE_SKIP = %r{
      (?:\A|/)(?:image/fetch/|(?:dynamic|cdn-cgi)/image/|_(?:next|vercel)/image)|sp-ao\.shortpixel\.ai/client/
    }ix.freeze
    PLAIN_IMAGE_SKIP_IMG = /image/i.freeze
    PLAIN_IMAGE_SKIP_SP = /ortpixel/i.freeze
    NEXT_IMAGE = %r{/_(?:next|vercel)/image/?\z}.freeze
    # Cloudinary (on any domain), Forem, Cloudflare and ShortPixel append the
    # original to their path. Screenshot services and web archives do too, but
    # they do not serve the image at that URL.
    FETCH_PROXY = %r{
      \A[^/]*(?:/[\w-]+)?/image/fetch/ |
      \A[^/]*/(?:dynamic|cdn-cgi)/image/ |
      \Asp-ao\.shortpixel\.ai/client/
    }ix.freeze
    EMBEDDED_URL = %r{/(https?(?::|%3A)(?:/|%2F){2}.+)\z}i.freeze
    CDN_CGI_IMAGE = %r{\A/cdn-cgi/image/[^/]+(/.+)\z}.freeze
    PRIVATE_BUCKET = /\Abucketeer-/i.freeze
    WEB_URL = %r{\Ahttps?://}i.freeze
    UNSAFE = %r{[^A-Za-z0-9\-._~:/?#@!$&'()*+,;=%]}.freeze
    # Schemes that run code or open a document built from the URL itself.
    SCRIPT_SCHEME = /\A(?:javascript|vbscript|data):/i.freeze
    # A browser ignores spaces and control characters around a URL, and tabs
    # and line breaks anywhere in it ("java&#9;script:" is "javascript:").
    VISIBLE = /[^\x00-\x20]/.freeze
    CTRL_WS = /[\t\n\r]/.freeze
    # Path segments with nothing to encode, no dot segment to resolve, and
    # no query or fragment to clean.
    PLAIN_SEGMENTS = %r{(?:/(?!\.)(?:[A-Za-z0-9\-._~!$&'()*+,;=:@]|%\h\h)*+)*+}.freeze
    PLAIN_FRAGMENT = %r{(?:#(?:[A-Za-z0-9\-._~!$&'()*+,;=:@/?]|%\h\h)*+)?}.freeze
    # Single quotes in queries are percent-encoded by URI.parse, so omit "'" here.
    PLAIN_QUERY = %r{\?(?:[A-Za-z0-9\-._~!$&()*+,;=:@/?]|%\h\h)*+}.freeze
    PLAIN_URL = %r{\Ahttps?://([A-Za-z0-9\-.]++)#{PLAIN_SEGMENTS}\z}.freeze
    PLAIN_PATH = %r{\A(?=/)(?!//)#{PLAIN_SEGMENTS}\z}.freeze
    PLAIN_URL_FRAG = %r{\Ahttps?://[A-Za-z0-9\-.]++#{PLAIN_SEGMENTS}#{PLAIN_FRAGMENT}\z}.freeze
    FLAT_PATH = "[A-Za-z0-9\\-._~!$&'()*+,;=:@/]"
    FLAT_QCHARS = "[A-Za-z0-9\\-._~!$&()*+,;=:@/?]"
    FLAT_FRAG = "(?:#[A-Za-z0-9\\-._~!$&'()*+,;=:@/?]*)?"
    PLAIN_URL_FRAG_FLAT = Regexp.new("\\Ahttps?://[A-Za-z0-9\\-.]++(?:/#{FLAT_PATH}*+)?#{FLAT_FRAG}\\z".b, Regexp::NOENCODING).freeze
    PLAIN_PATH_FRAG = %r{\A(?=/)(?!//)#{PLAIN_SEGMENTS}#{PLAIN_FRAGMENT}\z}.freeze
    PLAIN_PATH_FRAG_FLAT = Regexp.new("\\A/(?!/)(?!\\.)#{FLAT_PATH}*+#{FLAT_FRAG}\\z".b, Regexp::NOENCODING).freeze
    PLAIN_URL_QUERY = %r{\Ahttps?://[A-Za-z0-9\-.]++#{PLAIN_SEGMENTS}#{PLAIN_QUERY}#{PLAIN_FRAGMENT}\z}.freeze
    PLAIN_URL_QUERY_FLAT = Regexp.new("\\Ahttps?://[A-Za-z0-9\\-.]++(?:/#{FLAT_PATH}*+)?\\?#{FLAT_QCHARS}*+#{FLAT_FRAG}\\z".b, Regexp::NOENCODING).freeze
    PLAIN_PATH_QUERY = %r{\A(?=/)(?!//)#{PLAIN_SEGMENTS}#{PLAIN_QUERY}#{PLAIN_FRAGMENT}\z}.freeze
    PLAIN_PATH_QUERY_FLAT = Regexp.new("\\A/(?!/)(?!\\.)#{FLAT_PATH}*+\\?#{FLAT_QCHARS}*+#{FLAT_FRAG}\\z".b, Regexp::NOENCODING).freeze
    PLAIN_PROTO_FRAG = %r{\A//[A-Za-z0-9\-.]++#{PLAIN_SEGMENTS}#{PLAIN_FRAGMENT}\z}.freeze
    PLAIN_PROTO_QUERY = %r{\A//[A-Za-z0-9\-.]++#{PLAIN_SEGMENTS}#{PLAIN_QUERY}#{PLAIN_FRAGMENT}\z}.freeze
    PLAIN_REL_FRAG = %r{\A#{REL_PART}#{PLAIN_FRAGMENT}\z}.freeze
    PLAIN_REL_QUERY = %r{\A#{REL_PART}#{PLAIN_QUERY}#{PLAIN_FRAGMENT}\z}.freeze
    PLAIN_REL_DOTSLASH = %r{\A\./#{REL_PART}#{PLAIN_FRAGMENT}\z}.freeze
    PLAIN_REL_DOTSLASH_QUERY = %r{\A\./#{REL_PART}#{PLAIN_QUERY}#{PLAIN_FRAGMENT}\z}.freeze
    PLAIN_DOTDOT_TAIL = %r{\A#{REL_PART}#{PLAIN_QUERY}?#{PLAIN_FRAGMENT}\z}.freeze

    # The URL a browser would read from an attribute value. Trimmed by index:
    # on Ruby 2.7 a regex for trailing controls rescans a run of spaces
    # inside the URL from each of its characters. Most values start and end
    # with a visible character, which two bytes show without a search.
    def self.normalize(href)
      href = href.to_s unless href.is_a?(String)
      edge = href.getbyte(0)
      if edge && edge > 32 && href.getbyte(-1) > 32
        if href.ascii_only?
          return href.include?("\n") || href.include?("\t") || href.include?("\r") ? href.delete("\t\n\r") : href
        end
        return href.match?(CTRL_WS) ? href.delete("\t\n\r") : href
      end

      first = href.index(VISIBLE)
      return "" unless first

      sub = href[first..href.rindex(VISIBLE)]
      sub.match?(CTRL_WS) ? sub.delete("\t\n\r") : sub
    end

    def self.script?(url)
      url.match?(SCRIPT_SCHEME)
    end

    def initialize(url, base_href = nil)
      @url = parse(url)
      @base = @url
      if base_href && !base_href.empty?
        href = UrlResolver.normalize(base_href)
        base = join(@base, href) unless href.empty? || UrlResolver.script?(href)
        @base = base if base && !UrlResolver.script?(base.to_s)
      end
      @base_web = @base.nil? ? nil : web?(@base)
      # A page links to the same places many times, and content selection
      # and rendering both resolve every link.
      @links = nil
      @images = nil
      @same_page = nil
      @current_page = nil
      @link_urls = {}
      @player_urls = nil
      @here_checked = false
      @here = nil
      @here_regexes_built = false
    end

    def link_url(href, player: false)
      cache = player ? (@player_urls ||= {}) : @link_urls
      cached = cache.fetch(href, MISS)
      return cached unless cached.equal?(MISS)

      norm = UrlResolver.normalize(href)
      b0 = norm.getbyte(0)
      return cache[href.frozen? ? href : href.dup.freeze] = nil if b0.nil? || b0 == 35

      b0_lc = b0 | 32
      if (b0 >= 128 || b0_lc == 106 || b0_lc == 118 || b0_lc == 100 ||
          b0_lc == 116 || b0_lc == 115 || (!player && b0_lc == 102)) &&
         (player ? norm.match?(Markdown::Inline::UNSAFE_SCHEME) : norm.match?(UNSAFE_OR_FILE))
        return cache[href.frozen? ? href : href.dup.freeze] = nil
      end

      lv = @links ? @links.fetch(norm, MISS) : MISS
      if lv.equal?(MISS)
        pl = plain_link(norm)
        url = pl || absolute_normalized(norm) { |uri| clean_link(uri) }
        if url.equal?(href)
          key = href.frozen? ? href : href.dup.freeze
          url = key
        else
          url = url.freeze
          key = nil
        end
      else
        pl = nil
        url = lv
        key = nil
      end
      res = if url.nil?
              nil
            elsif @base && url.include?("#") && same_page?(url)
              nil
            elsif !player && current_page_for_resolved?(norm, pl)
              nil
            else
              url
            end
      cache[key || (href.frozen? ? href : href.dup.freeze)] = res
    end

    def current_page_for_resolved?(norm, pl)
      return false unless (@here_checked ? @here : init_here) && !norm.include?("#")

      if pl && @here_fast_pl
        b0 = pl.getbyte(0)
        return false unless b0 == 104 && pl.start_with?("http://", "https://")

        diff = pl.bytesize - @here_str_len
        return false if diff > 1 || diff < -1
      end
      b0 = norm.getbyte(0)
      return false unless b0
      return false if current_page_mismatch?(norm, b0)

      current_page_slow?(norm, b0)
    end
    private :current_page_for_resolved?

    def resolve(href)
      @links ||= {}
      cached = @links.fetch(href, MISS)
      return cached unless cached.equal?(MISS)

      norm = UrlResolver.normalize(href)
      res = link_normalized(norm)
      if res.equal?(href)
        key = href.frozen? ? href : href.dup.freeze
        @links[key] = key
      else
        @links[href.frozen? ? href : href.dup.freeze] = res.freeze
      end
    end

    def resolve_image(src)
      @images ||= {}
      cached = @images.fetch(src, MISS)
      return cached unless cached.equal?(MISS)

      norm = UrlResolver.normalize(src)
      res = plain_image(norm) || absolute_normalized(norm) { |uri| clean_image(uri) }
      if res.equal?(src)
        key = src.frozen? ? src : src.dup.freeze
        @images[key] = key
      else
        @images[src.frozen? ? src : src.dup.freeze] = res.freeze
      end
    end

    def same_page?(url)
      return false unless @base && url.include?("#")

      @same_page ||= {}
      cached = @same_page.fetch(url, MISS)
      return cached unless cached.equal?(MISS)

      @same_page[url.frozen? ? url : url.dup.freeze] = page_anchor?(url)
    end

    # Whether a link leads back to this very page, as a menu's entry for the
    # page being read does. A link to a part of the page is not one. Most
    # links show without being parsed that their last path segment differs.
    def current_page?(href)
      return false unless (@here_checked ? @here : init_here) && !href.include?("#")

      b0 = href.getbyte(0)
      return false unless b0
      return false if b0 > 32 && href.getbyte(-1) > 32 && current_page_mismatch?(href, b0)

      current_page_slow?(href, b0)
    end

    private

    def current_page_mismatch?(href, b0)
      return false unless href.ascii_only?

      q = href.index("?")
      ep = q ? q - 1 : href.bytesize - 1
      return false if b0 == 46 || b0 == 63 || (b0 == 47 && ep.zero?)

      if @here_tail
        return true if ep + 1 < @here_seg_len

        b = href.getbyte(ep)
        return true if (b >= 65 && b <= 90 ? (b | 32) : b) != @here_b0
        return false unless @here_b1

        b = href.getbyte(ep - 1)
        return true if (b >= 65 && b <= 90 ? (b | 32) : b) != @here_b1
        return false unless @here_b2

        b = href.getbyte(ep - 2)
        (b >= 65 && b <= 90 ? (b | 32) : b) != @here_b2
      elsif @here_is_root
        return true unless href.include?("//")

        hp = href.getbyte(ep) == 47 ? ep - 1 : ep
        b = href.getbyte(hp)
        return true unless b
        return false if (b >= 48 && b <= 57) || b == 58

        (b >= 65 && b <= 90 ? (b | 32) : b) != @here_host_last_b
      else
        false
      end
    end

    def current_page_slow?(href, b0)
      build_here_regexes unless @here_regexes_built
      unless href.match?(@page_hint) ||
             (b0 && (b0 == 47 || b0 == 46 || b0 == 63 || b0 <= 32) && href.match?(PAGE_START))
        return false
      end

      href = encode(UrlResolver.normalize(href)) if href.match?(UNSAFE)
      return false unless href.match?(@page_candidate) && (href.match?(@page_query) || href.match?(TRACKING_PAIR))

      @current_page ||= {}
      @current_page.fetch(href) do
        uri = join(@base, href)
        @current_page[href.frozen? ? href : href.dup.freeze] =
          web?(uri) && address(strip_tracking(uri)) == address(@here)
      end
    end

    # Links are compared as written, but for tracking: cleaning can drop
    # what tells two pages apart, as Amazon's formats. An app may route by
    # the fragment ("#/lesson", "#TiddlerLinks") and show another page there.
    def init_here
      @here_checked = true
      @here = (strip_tracking(@url) if web?(@url) && !@url.fragment)
      return unless @here

      path = page_path(@here)
      port = ":#{@here.port}" unless @here.port == @here.default_port
      q = @here.query
      @here_str = "#{@here.scheme}://#{@here.host.downcase}#{port}#{path}#{q && !q.empty? ? "?#{q}" : ''}"
      @here_str_len = @here_str.bytesize
      base_path = @base&.path.to_s
      @here_fast_pl = !@here.userinfo && !@base&.userinfo &&
                      !path.include?("/.") && !base_path.include?("/.") &&
                      !@here_str.include?("%")
      @here_path = path
      @here_is_root = (path == "/")
      if @here_is_root
        hlb = @here.host.getbyte(-1)
        @here_host_last_b = hlb && hlb >= 65 && hlb <= 90 ? (hlb | 32) : hlb
        @here_tail = false
      else
        slash = path.rindex("/", path.length - 2)
        @here_segment = slash ? path[(slash + 1)..-1] : path
        if !@here_segment.include?("%") && @here_segment.ascii_only? && !@here_segment.empty?
          @here_tail = true
          @here_seg_len = @here_segment.bytesize
          @here_b0 = @here_segment.getbyte(-1)
          @here_b0 |= 32 if @here_b0 >= 65 && @here_b0 <= 90
          @here_b1 = @here_seg_len >= 2 ? @here_segment.getbyte(-2) : nil
          @here_b1 |= 32 if @here_b1 && @here_b1 >= 65 && @here_b1 <= 90
          @here_b2 = @here_seg_len >= 3 ? @here_segment.getbyte(-3) : nil
          @here_b2 |= 32 if @here_b2 && @here_b2 >= 65 && @here_b2 <= 90
        else
          @here_tail = false
        end
      end
      @here
    end

    def build_here_regexes
      @here_regexes_built = true
      path = @here_path
      root = @here_is_root
      segment = @here_segment
      own = "(?:[a-z][a-z0-9+.\\-]*:)?//(?:[^/?]*@)?#{Regexp.escape(@here.host)}(?::\\d*)?"
      # A relative link names the page's last folders, if any, before it.
      folders = path.split("/")[1...-1].to_a.last(16)
      folders = folders.reduce("") { |inner, folder| "(?:#{inner}#{Regexp.escape(folder)}/)?" }
      relative = "(?:\\.\\.?/)*(?:\\.{0,2}#{"|#{folders}#{Regexp.escape(segment)}" unless root})"
      @page_candidate = %r{\A(?:(?:#{own})?#{Regexp.escape(path)}|#{own}/?|#{relative})(?:\?|\z)}i
      @page_hint = root ? %r{//(?:[^/?]*@)?#{Regexp.escape(@here.host)}(?::\d*)?/?(?=\?|\s*\z)}i : page_hint(segment)
      @page_query = @here.query.to_s.empty? ? /\A[^?]*\??\z/ : /\?#{Regexp.escape(@here.query)}\z/i
    end

    # A link ends with the page's whole last segment, written with its
    # escapes or with the text they stand for.
    def page_hint(segment)
      text = segment.b.gsub(/%(\h\h)/) { Regexp.last_match(1).hex.chr }.force_encoding(Encoding::UTF_8)
      text = nil if text == segment || !text.valid_encoding?
      %r{(?:\A|[/\s])(?:#{[segment, *text].map { |name| Regexp.escape(name) }.join("|")})(?:\?|\s*\z)}i
    end

    # The case of the host and of escapes does not tell two pages apart, but
    # a scheme, a "www." or a trailing slash can: a redirect links there.
    def address(uri)
      port = ":#{uri.port}" unless uri.port == uri.default_port
      "#{uri.scheme}://#{uri.host.downcase}#{port}#{page_path(uri)}?#{uri.query}".gsub(/%\h\h/, &:upcase)
    end

    def page_path(uri)
      uri.path.to_s.empty? ? "/" : uri.path
    end

    def link_normalized(href)
      plain_link(href) || absolute_normalized(href) { |uri| clean_link(uri) }
    end

    def base_dir
      return @base_dir if defined?(@base_dir)

      @base_dir = (@base && @base_web && !@base.host.match?(AMAZON) && !origin_redirector?) ? dir_for(origin) : nil
    end

    def image_base_dir
      return @image_base_dir if defined?(@image_base_dir)

      @image_base_dir =
        if @base && @base_web && !@base.host.casecmp?("sp-ao.shortpixel.ai") && !plain_image_skip?(@base.path.to_s)
          dir_for(image_origin)
        end
    end

    def dir_for(orig)
      path = @base.path.to_s
      return nil if path.include?("/.")
      return "#{orig}/" if path.empty?

      slash = path.rindex("/")
      "#{orig}#{slash ? path[0..slash] : '/'}"
    end

    def origin_redirector?
      return @origin_redirector if defined?(@origin_redirector)

      @origin_redirector = !origin.nil? && origin.match?(REDIRECTOR_HINT)
    end

    def plain_image_skip?(href)
      (href.match?(PLAIN_IMAGE_SKIP_IMG) || href.match?(PLAIN_IMAGE_SKIP_SP)) && href.match?(PLAIN_IMAGE_SKIP)
    end

    def plain_url_frag?(href)
      href.ascii_only? && !href.include?("/.") && !href.include?("%") ? href.match?(PLAIN_URL_FRAG_FLAT) : href.match?(PLAIN_URL_FRAG)
    end

    def plain_url_query?(href)
      href.ascii_only? && !href.include?("/.") && !href.include?("%") ? href.match?(PLAIN_URL_QUERY_FLAT) : href.match?(PLAIN_URL_QUERY)
    end

    def plain_path_frag?(href)
      href.ascii_only? && !href.include?("/.") && !href.include?("%") ? href.match?(PLAIN_PATH_FRAG_FLAT) : href.match?(PLAIN_PATH_FRAG)
    end

    def plain_path_query?(href)
      href.ascii_only? && !href.include?("/.") && !href.include?("%") ? href.match?(PLAIN_PATH_QUERY_FLAT) : href.match?(PLAIN_PATH_QUERY)
    end

    # Most links are a plain web URL or a plain path from the site's root.
    # Parsing and cleaning give those back as they are, the path after the
    # page's origin, so they skip URI. Amazon's links are cleaned by path,
    # and a base that is not a web page is left to URI.
    def plain_link(href)
      resolve_plain(href, false)
    end

    def plain_image(href)
      resolve_plain(href, true)
    end

    def resolve_plain(href, is_image)
      return unless @base.nil? || @base_web
      if is_image && plain_image_skip?(href)
        return plain_next_image(href) if href.start_with?("/_next/image?", "/_next/image/?", "/_vercel/image?", "/_vercel/image/?")

        return nil
      end

      b0 = href.getbyte(0)
      return unless b0

      q_pos = href.index("?")
      has_q = !q_pos.nil? && ((h_pos = href.index("#")).nil? || q_pos < h_pos)
      if b0 == 104
        if has_q
          return nil unless plain_url_query?(href)
          return nil if !is_image && (href.match?(AMAZON_HINT) || href.match?(REDIRECTOR_HTTP_ANCHORED))

          return clean_plain_query(href, is_image)
        elsif plain_url_frag?(href)
          return href if is_image || !href.match?(AMAZON_HINT)
        end
      elsif b0 == 47
        if href.getbyte(1) == 47
          return nil unless @base && (is_image ? !href.match?(SHORTPIXEL_PROTO) : origin)
          return nil if @base.userinfo || @base.port != @base.default_port

          if has_q
            return nil unless href.match?(PLAIN_PROTO_QUERY)
            if !is_image && (href.match?(TRACKING_PAIR_FRAG) || href.match?(AMAZON_HINT) || href.match?(REDIRECTOR_HINT))
              return nil
            end

            full = "#{@base.scheme}:#{href}"
            return is_image ? clean_plain_image_query(full) : full
          elsif href.match?(PLAIN_PROTO_FRAG)
            return "#{@base.scheme}:#{href}" if is_image || !href.match?(AMAZON_HINT)
          end
          return nil
        end
        if has_q
          return nil unless plain_path_query?(href)
          return clean_plain_image_query(href) if is_image && @base.nil?

          orig = is_image ? image_origin : (!origin_redirector? && origin)
          return orig ? clean_plain_query("#{orig}#{href}", is_image) : nil
        elsif plain_path_frag?(href)
          return href if @base.nil?

          orig = is_image ? image_origin : origin
          return orig ? "#{orig}#{href}" : nil
        end
      elsif !is_image && (b0 == 109 || b0 == 77 || b0 == 116 || b0 == 84) && href.match?(MAILTO_TEL)
        return href
      elsif b0 == 46
        b1 = href.getbyte(1)
        if b1 == 47 && (dir = is_image ? image_base_dir : base_dir)
          if has_q
            if href.match?(PLAIN_REL_DOTSLASH_QUERY)
              full = "#{dir}#{href.byteslice(2, href.bytesize - 2)}"
              return nil if is_image && plain_image_skip?(full)

              return clean_plain_query(full, is_image)
            end
          elsif href.match?(PLAIN_REL_DOTSLASH)
            full = "#{dir}#{href.byteslice(2, href.bytesize - 2)}"
            return nil if is_image && plain_image_skip?(full)

            return full
          end
        elsif b1 == 46 && (is_image ? image_base_dir : base_dir)
          orig = is_image ? image_origin : origin
          if orig && (full = resolve_dotdot(href, orig, @base.path.to_s))
            return nil if is_image && plain_image_skip?(full)

            return has_q ? clean_plain_query(full, is_image) : full
          end
        end
      elsif b0 != 63 && !href.include?(":")
        if (dir = is_image ? image_base_dir : base_dir)
          if has_q
            if href.match?(PLAIN_REL_QUERY)
              full = "#{dir}#{href}"
              return nil if is_image && plain_image_skip?(full)

              return clean_plain_query(full, is_image)
            end
          elsif href.match?(PLAIN_REL_FRAG)
            full = "#{dir}#{href}"
            return nil if is_image && plain_image_skip?(full)

            return full
          end
        end
      end
      nil
    end

    def resolve_dotdot(href, base_origin, base_path)
      ups = 0
      pos = 0
      len = href.bytesize
      while pos + 2 <= len && href.getbyte(pos) == 46 && href.getbyte(pos + 1) == 46
        if pos + 2 == len
          ups += 1
          pos = len
          break
        elsif href.getbyte(pos + 2) == 47
          ups += 1
          pos += 3
        else
          return nil
        end
      end
      return nil if ups.zero?

      tail = pos < len ? href.byteslice(pos, len - pos) : ""
      return nil unless tail.empty? || tail.match?(PLAIN_DOTDOT_TAIL)

      dir_end = base_path.rindex("/") || 0
      while ups.positive? && dir_end.positive?
        dir_end = base_path.rindex("/", dir_end - 1) || 0
        ups -= 1
      end
      dir = dir_end.positive? ? base_path.byteslice(0, dir_end + 1) : "/"
      "#{base_origin}#{dir}#{tail}"
    end

    def plain_next_image(href)
      return nil unless @base && @base_web
      return nil if @base.userinfo || @base.port != @base.default_port
      return nil unless plain_path_query?(href)

      q_idx = href.index("?")
      return nil unless q_idx

      q_end = href.index("#", q_idx + 1)
      query = q_end ? href[(q_idx + 1)...q_end] : href[(q_idx + 1)..-1]
      return nil if query.match?(SIGNATURE_IN_QUERY)

      url_val = nil
      query.split("&").each do |pair|
        return nil if pair == "url"

        if pair.start_with?("url=")
          url_val = pair.byteslice(4, pair.bytesize - 4)
          break
        end
      end
      return nil unless url_val && !url_val.empty?

      decoded = decode(url_val)
      return nil unless decoded && !decoded.empty? && decoded.ascii_only?

      if decoded.start_with?("http://", "https://")
        return nil if decoded.include?("/_next/image") || decoded.include?("/_vercel/image")

        hstart = decoded.getbyte(4) == 115 ? 8 : 7
        slash = decoded.index("/", hstart)
        host = slash ? decoded[hstart...slash] : decoded[hstart..-1]
        return nil if host.empty? || host.match?(PRIVATE_BUCKET)

        if decoded.include?("?")
          return clean_plain_image_query(decoded, false) if plain_url_query?(decoded)
        elsif plain_url_frag?(decoded)
          return decoded
        end
      elsif decoded.getbyte(0) == 47 && decoded.getbyte(1) != 47 &&
            !decoded.start_with?("/_next/image", "/_vercel/image")
        img_orig = image_origin
        return nil unless img_orig && !@base.host.match?(PRIVATE_BUCKET)

        if decoded.include?("?")
          return clean_plain_image_query("#{img_orig}#{decoded}", false) if plain_path_query?(decoded)
        elsif plain_path_frag?(decoded)
          return "#{img_orig}#{decoded}"
        end
      end
      nil
    end

    def clean_plain_query(url, is_image)
      return clean_plain_image_query(url) if is_image
      return url unless url.match?(TRACKING_PAIR_FRAG)

      q_idx = url.index("?")
      h_idx = url.index("#", q_idx + 1)
      filter_plain_query(url, q_idx, h_idx) { |key, _| key.match?(TRACKING_PARAM) }
    end

    def clean_plain_image_query(url, check_proxy = true)
      q_idx = url.index("?")
      h_idx = url.index("#", q_idx + 1)
      query = h_idx ? url[(q_idx + 1)...h_idx] : url[(q_idx + 1)..-1]
      if query.match?(SIGNATURE_IN_QUERY)
        return url if query.split("&").any? { |pair| param(pair).first.match?(SIGNATURE_PARAM) }
      end
      return url unless query.match?(IMG_STRIP_IN_QUERY)
      if check_proxy && (query.match?(WEB_URL_IN_QUERY) || query.include?("%"))
        if query.split("&").any? { |pair| decode(param(pair).last).to_s.match?(WEB_URL) }
          return clean_plain_query(url, false)
        end
      end

      path_start = if url.getbyte(0) == 47
                     0
                   else
                     url.index("/", url.getbyte(4) == 115 ? 8 : 7)
                   end
      extension = !path_start.nil? && path_start < q_idx && url[path_start...q_idx].match?(EXTENSION)
      filter_plain_query(url, q_idx, h_idx) { |key, val| key.match?(TRACKING_PARAM) || presentation?(key, val, extension) }
    end

    def filter_plain_query(url, q_idx, h_idx)
      query = h_idx ? url[(q_idx + 1)...h_idx] : url[(q_idx + 1)..-1]
      pairs = query.split("&")
      kept = pairs.reject do |pair|
        eq = pair.index("=")
        key = eq ? pair[0, eq] : pair
        val = eq ? pair[(eq + 1)..-1] : ""
        yield(key, val)
      end
      return url if kept.size == pairs.size

      kept.delete("")
      frag = h_idx ? url[h_idx..-1] : ""
      prefix = url[0, q_idx]
      kept.empty? ? "#{prefix}#{frag}" : "#{prefix}?#{kept.join('&')}#{frag}"
    end

    def origin
      return @origin if defined?(@origin)

      @origin = (@base.merge("/").to_s.chomp("/") if @base && !@base.host.match?(AMAZON))
    end

    def image_origin
      return @image_origin if defined?(@image_origin)

      @image_origin = (@base.merge("/").to_s.chomp("/") if @base && !@base.host.casecmp?("sp-ao.shortpixel.ai"))
    end

    # Only a URL with a fragment can be an anchor.
    def page_anchor?(url)
      return false unless @base && url.include?("#")

      @page ||= strip_fragment(clean_link(@base))
      return true if url.ascii_only? && url.start_with?(@page) &&
                     url.getbyte(@page.bytesize) == 35 &&
                     (plain_url_frag?(url) || plain_url_query?(url))

      uri = parse(url)
      return false unless uri

      !uri.fragment.nil? && strip_fragment(uri) == @page
    end

    def absolute_normalized(href)
      return if href.empty? || UrlResolver.script?(href)
      return href if href.match?(/\A(?:mailto|tel):/i)

      uri = @base ? join(@base, href) : parse(href)
      url = uri ? yield(uri).to_s : href
      url unless UrlResolver.script?(url)
    end

    def parse(url)
      return if url.nil? || url.to_s.strip.empty?

      URI.parse(encode(url.to_s.strip))
    rescue URI::Error, ArgumentError
      nil
    end

    def join(base, href)
      return parse(href) unless base

      base.merge(encode(href))
    rescue URI::Error, ArgumentError
      nil
    end

    def encode(string)
      return string unless string.match?(UNSAFE)

      string.gsub(UNSAFE) { |char| char.bytes.map { |byte| format("%%%02X", byte) }.join }
    end

    def clean_link(uri, redirects = 0)
      target = redirect_target(uri) if redirects < MAX_REDIRECTS
      return clean_link(target, redirects + 1) if target
      return clean_amazon(uri) if uri.host.to_s.match?(AMAZON)

      strip_tracking(uri)
    end

    def strip_tracking(uri)
      q = uri.query
      return uri unless q && q.match?(TRACKING_IN_QUERY)

      reject_params(uri) { |key, _| key.match?(TRACKING_PARAM) }
    end

    def redirect_target(uri)
      location = "#{uri.host}#{uri.path}"
      return unless location.match?(REDIRECTOR) || location.match?(SAFELINKS)

      param_values(uri, DESTINATION_PARAM).map { |value| parse(value) }.find { |target| web?(target) }
    end

    def web?(uri)
      uri.is_a?(URI::HTTP) && !uri.host.to_s.empty?
    end

    def clean_amazon(uri)
      product = uri.path[AMAZON_PRODUCT]
      uri = uri.dup
      uri.path = product || uri.path.sub(AMAZON_REF, "")
      return reject_params(uri) { |key, _| key != "tag" } if product

      reject_params(uri) { |key, _| key.match?(TRACKING_PARAM) || key.match?(AMAZON_PARAM) }
    end

    def clean_image(uri)
      return uri if signed_image?(uri)

      embedded = embedded_image(uri)
      return original_image(uri, embedded) if embedded

      proxy?(uri) ? strip_tracking(uri) : strip_presentation(uri)
    end

    def proxy?(uri)
      q = uri.query
      return false unless q && (q.match?(WEB_URL_IN_QUERY) || q.include?("%"))

      q.split("&").any? { |pair| decode(param(pair).last).to_s.match?(WEB_URL) }
    end

    # A proxy needs its options, so it stays whole when its original is unusable
    # or is the proxy itself. The original is not unwrapped in turn, because
    # proxies can point at each other.
    def original_image(proxy, embedded)
      original = join(proxy, embedded) unless embedded.empty?
      return strip_tracking(proxy) unless web?(original) && !same_resource?(original, proxy) && !original.host.match?(PRIVATE_BUCKET)

      signed_image?(original) ? original : strip_presentation(original)
    end

    def same_resource?(uri, other)
      uri.host == other.host && uri.path == other.path
    end

    def strip_presentation(uri)
      extension = uri.path.to_s.match?(EXTENSION)
      reject_params(uri) { |key, value| key.match?(TRACKING_PARAM) || presentation?(key, value, extension) }
    end

    # Twitter media has no file extension and is a 404 without its format.
    def presentation?(key, value, extension)
      return value.match?(NUMBER) if key.match?(SIZE_PARAM)
      return extension if key == "format"

      key.match?(PRESENTATION_PARAM) || (key == "v" && value.match?(/\A\d+\z/))
    end

    def signed_image?(uri)
      q = uri.query
      return false unless q && q.match?(SIGNATURE_IN_QUERY)

      q.split("&").any? { |pair| param(pair).first.match?(SIGNATURE_PARAM) }
    end

    def embedded_image(uri)
      path = uri.path.to_s
      return param_values(uri, /\Aurl\z/).first.to_s if path.match?(NEXT_IMAGE)
      return fetched_image(uri) if "#{uri.host}#{path}".match?(FETCH_PROXY) && path.match?(EMBEDDED_URL)

      original = path[CDN_CGI_IMAGE, 1]
      original && uri.query ? "#{original}?#{uri.query}" : original
    end

    # An encoded original ends where the proxy's query starts. A plain one was
    # split in two by the parser, so that query is the original's own.
    def fetched_image(uri)
      embedded = uri.path[EMBEDDED_URL, 1]
      return unescape(embedded).to_s if embedded.match?(/\Ahttps?%3A/i)

      uri.query ? "#{embedded}?#{uri.query}" : embedded
    end

    def param_values(uri, key)
      params = uri.query.to_s.split("&").map { |pair| param(pair) }
      params.select { |name, _| name.match?(key) }.map { |_, value| decode(value) }.compact
    end

    def param(pair)
      key, value = pair.split("=", 2)
      [key.to_s, value.to_s]
    end

    def decode(value)
      decoded = URI.decode_www_form_component(value)
      decoded if decoded.valid_encoding?
    rescue ArgumentError
      nil
    end

    def unescape(value)
      decoded = URI_PARSER.unescape(value)
      decoded if decoded.valid_encoding?
    end

    def reject_params(uri)
      return uri unless uri.query

      pairs = uri.query.split("&")
      kept = pairs.reject { |pair| yield(*param(pair)) }
      return uri if kept.size == pairs.size

      kept -= [""]
      uri = uri.dup
      uri.query = kept.empty? ? nil : kept.join("&")
      uri
    end

    def strip_fragment(uri)
      uri.to_s.sub(/#.*\z/, "")
    end
  end
end
