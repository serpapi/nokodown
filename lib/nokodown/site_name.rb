# frozen_string_literal: true

module Nokodown
  # The site's name as declared, as its domain spells it and as its logo
  # shows it.
  class SiteName
    # Splits "标题_栏目_网站", not "file_name".
    UNDERSCORE = '\s_\s?|_\s|(?<=[^\x00-\x7F])_|_(?=[^\x00-\x7F])'
    PART_SEPARATOR = %r{\s+[|\-–—»>→/\\·•]+\s+|\s*\|\s*|#{UNDERSCORE}}.freeze
    SPLIT = /(#{PART_SEPARATOR.source})/.freeze
    BREADCRUMB = /[»>→\\]/.freeze
    URL = %r{\A[a-z][a-z\d+.-]*://(?:[^@/?#]*@)?([^/:?#]+)(?::\d+)?([^?#]*)}i.freeze
    ROOT_PATH = '/?(?:index\.[a-z]+|[a-z]{2}(?:[-_][a-z]{2})?/?)?'
    HOME_PATH = /\A#{ROOT_PATH}\z/i.freeze
    # example.co.uk
    SECOND_LEVEL = %w[ac co com edu go gob gouv gov ne net nic or org].freeze
    WORD = /[\p{L}\p{N}]+/.freeze

    # The block gives the words of the page's H1s.
    def initialize(url, names, &headings)
      host, path = url.to_s.match(URL)&.captures
      @home = host && path.match?(HOME_PATH)
      @domains = domain_keys(host.to_s.downcase)
      @names = names.compact.map { |name| key(name) }.reject(&:empty?)
      @headings = headings || -> { [] }
    end

    def name?(text)
      named?(key(text))
    end

    def home?
      @home
    end

    # Drops parts that name the site from either end, except on the home
    # page. A breadcrumb after a leading name is dropped to its last
    # separator. Leading parts that an H1 is, or starts with along with the
    # next part, are kept ("github.com - video doesn't play" on GitHub).
    def without(title)
      pieces = title.split(SPLIT, -1)
      return title if @home || pieces.size == 1

      parts, separators = pieces.each_with_index.partition { |_, index| index.even? }.map { |pairs| pairs.map(&:first) }
      last = (tail_start(parts) || parts.size) - 1
      first = 0
      first += 1 while first < last && name?(parts[first])
      first = 0 if first.positive? && (heading?(pieces[0..(2 * first - 2)].join) || heading_start?(pieces[0..(2 * first)].join))
      first += last_crumb(separators[(first - 1)...last]) if first.positive?
      kept = pieces[(2 * first)..(2 * last)].join
      kept.strip.empty? ? title : kept
    end

    # "github.com · Issue #221135 · …" over an H1 "github.com #221135".
    def leads?(name, title)
      first, separator = title.split(SPLIT, 3)
      words = name.scan(WORD).map(&:downcase)
      separator && key(first) == key(name) &&
        heading_words.any? { |heading| heading.size > words.size && heading.first(words.size) == words }
    end

    def heading?(text)
      heading_words.include?(text.scan(WORD).map(&:downcase))
    end

    def read_heading_words
      @heading_words || @headings.call
    end

    def cache_heading_words(words)
      @heading_words ||= words
    end

    private

    def heading_start?(text)
      words = text.scan(WORD).map(&:downcase)
      heading_words.any? { |heading| heading.first(words.size) == words }
    end

    def heading_words
      @heading_words ||= @headings.call
    end

    def last_crumb(separators)
      separators.rindex { |separator| separator.match?(BREADCRUMB) } || 0
    end

    # The longest end that names the site: "iPhone 15 | Shop | Apple" keeps
    # "iPhone 15 | Shop". After parts that only name the site ("Site |
    # site.com - Page") the end is the page's name.
    def tail_start(parts)
      start = named_tail(parts.map { |part| key(part) })
      return start unless start && parts.first(start).all? { |part| name?(part) }

      start if parts.drop(start).all? { |part| name?(part) }
    end

    def named_tail(keys)
      longest = (@names + @domains).map(&:length).max.to_i
      tail = +""
      found = nil
      (keys.size - 1).downto(1) do |index|
        tail.prepend(keys[index])
        break if tail.length > longest

        found = index if named?(tail)
      end
      found
    end

    def named?(key)
      !key.empty? && (@domains.include?(key) || @names.include?(key))
    end

    # "gtaseries" and "gtaseriescom" for gta-series.com.
    def domain_keys(host)
      labels = host.sub(/\Awww\d*\./, "").split(".")
      return [] if labels.size < 2 || labels.last.match?(/\A\d+\z/)

      suffix = [labels.pop]
      suffix.unshift(labels.pop) if labels.size > 1 && SECOND_LEVEL.include?(labels.last)
      brand = key(labels.last)
      [brand, brand + suffix.join]
    end

    def key(text)
      s = text.to_s
      return s.downcase.delete("^a-z0-9") if s.ascii_only?

      s.downcase.scan(WORD).join
    end
  end
end
