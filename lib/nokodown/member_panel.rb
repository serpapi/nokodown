# frozen_string_literal: true

module Nokodown
  # Forum software prints a panel of member details beside every post:
  # avatar, rank, join date, message and reaction counts. Repeated through a
  # thread it is a sixth of the output, yet its name is all that says who
  # wrote the post. The panel is reduced to one line, "**name**", with the
  # post's date when the panel holds it ("answered Jan 4, 2024").
  module MemberPanel
    HOLDERS = "[itemprop], [class]"
    SEMANTIC = %w[typeof about rel rev property itemscope].freeze
    SEMANTIC_SELECTOR = SEMANTIC.map { |name| "[#{name}]" }.join(", ").freeze
    # "username", "username-coloured" (phpBB), "message-name" (XenForo),
    # "cAuthorPane_author" (Invision).
    NAME_CLASS = /user-?name|(?<![a-z])(?:name|author|poster)(?![\w-])/.freeze
    ITEMPROPS = %w[author name].freeze
    STAMPS = "time, [datetime], [class]"
    DATE_CLASS = /date|time/.freeze
    BLOCKS = %w[p div blockquote ul ol dl table pre section article aside header footer nav figure figcaption address details fieldset form main hgroup h1 h2 h3 h4 h5 h6].freeze
    # Dates that date the member, not the post.
    MEMBER_DATE = /\b(?:joined|join\s?date|member\ssince|registered|last\s(?:seen|active|visit)|local\stime)\b/i.freeze
    MEMBER_DATE_CLASS = /join|regist|last-?(?:seen|active|visit)|local-?time/.freeze
    BY = /(?:by|von|par|por)\s+/i.freeze
    LETTER = /\p{L}/.freeze
    PROFILE = /\b(?:profile|account)\b/i.freeze
    CONTACT = /contact/i.freeze
    ADDRESS = %r{\S*(?:://|www\.)\S*|(?<!\S)\.{0,2}/\S*|\S*\.[a-z]{2,}/\S*}i.freeze
    EMAIL = /\S+@\S+/.freeze
    MAILTO = /\Amailto:/i.freeze
    SCHEME = %r{\A[a-z][a-z0-9+.-]*:(?://)?}i.freeze
    ADDRESS_TEXT = %r{[.?@:]|/.*/}.freeze
    FIELD = "profile-custom-field"
    POSTLINKS = %w[postlink postlink-local].freeze
    MADE = "data-nokodown-made"
    BOARD = "data-nokodown-board"
    FOREIGN = "data-nokodown-foreign"
    COPY = "data-nokodown-copy"
    PHPBB_CUT = 39
    PHPBB_END = 10
    PHPBB_LONG = 55
    NAMES = %w[id role aria-label aria-labelledby aria-describedby aria-description aria-details].freeze
    MICRODATA = %w[itemprop itemscope itemid itemtype typeof property vocab resource about prefix].freeze
    THEME = (NAMES + %w[title] + MICRODATA).freeze
    OWN_MENU = (%w[id role aria-label aria-description aria-details title] + MICRODATA).freeze
    PLACED = %w[margin-left margin-right left max-width].freeze
    POPPER = ["", "position", "inset", "left", "top", "right", "bottom", "margin", "transform"].freeze
    IDENTITY = "~"
    LOOSE = "data-nokodown-loose"
    SOURCE = "source"
    BOOTLIKE = "data-nokodown-bootlike"
    META = "data-nokodown-meta"
    LABEL = "data-nokodown-label"
    ALT = "data-nokodown-alt"
    MAX_NAME = 60
    MAX_DATE = 50
    # A post's title and by-line come first, within this many characters.
    MAX_HEAD = 200

    module_function

    def panel?(node)
      Dom.signature(node).match?(Patterns::MEMBER_PANEL)
    end

    def reduce(panel)
      name, source = named(panel)
      if name && !bylined?(panel, name)
        date, loose = date(panel, name)
        line = line(panel.document, name, date)
        if loose && panel["class"].to_s.split.include?("postprofile") &&
           (panel.name == "dl" || (panel.name == "div" && panel["id"].to_s.match?(/\Aprofile\d+\z/)))
          if panel.key?(PostAttribution::REPLACED)
            line[LOOSE] = SOURCE
          elsif prosilver_author?(panel)
            line[LOOSE] = panel.name
          end
        end
        panel.add_previous_sibling(line)
        line[BOOTLIKE] = "" if panel[PostAttribution::PANEL] && bootlike_panel?(panel)
        repeats(line, panel, name, source) if panel[PostAttribution::PANEL]
        line[PostAttribution::OWN] = PostAttribution::OWN_LINE if panel.key?(PostAttribution::OWN)
      end
      panel.remove
    end

    def prosilver_author?(panel)
      parent = panel.parent or return true
      bodies = parent.element_children.select { |node| node["class"].to_s.split.include?("postbody") }
      bodies.empty? || bodies.any? { |body| body.css(".author").any? { |author| own_author?(author, body) } }
    end

    def own_author?(author, body)
      undated = author.at_css("time").nil?
      dated = ->(sibling) { sibling.name == "time" || published?(sibling) || !sibling.at_css("time, [itemprop~=datePublished]").nil? }
      posted = lambda do |sibling|
        date = sibling.name == "time" || published?(sibling) ? sibling : sibling.at_css("time, [itemprop~=datePublished]")
        next false if date.nil?
        next true if Dom.text(sibling) == Dom.text(date)

        holders = Dom.ancestors_named(date, *BLOCKS).map { |node| Dom.key(node) }
        path = []
        node = date
        while node&.element?
          path << Dom.key(node)
          node = node.parent
        end
        outer = BLOCKS.include?(sibling.name) ? sibling : Dom.ancestors_named(sibling, *BLOCKS).first
        asides = 0
        pending = sibling.element_children.map { |node| [node, outer && Dom.key(outer)] }
        followers = {}
        trailing = lambda do |node|
          parent = node.parent
          next false unless parent&.element? && path.include?(Dom.key(parent))

          after = followers[Dom.key(parent)] ||= begin
            found = {}
            if parent.children.none? { |child| child.text? && !Dom.squish(child.content).empty? }
              seen = false
              parent.element_children.each do |child|
                found[Dom.key(child)] = true if seen
                seen ||= path.include?(Dom.key(child))
              end
            end
            found
          end
          after.key?(Dom.key(node))
        end
        loose_words = lambda do |node, inner|
          next 0 if holders.first.nil? || inner == holders.first
          next 0 unless node.element_children.all? { |child| path.include?(Dom.key(child)) || !BLOCKS.include?(child.name) }

          node.children.sum { |child| child.text? ? Dom.squish(child.content).length : 0 }
        end
        asides += loose_words.call(sibling, outer && Dom.key(outer))
        until pending.empty?
          node, block = pending.shift
          holds = path.include?(Dom.key(node))
          if !holds && (BLOCKS.include?(node.name) || block != holders.first || trailing.call(node))
            asides += Dom.text(node).length
          else
            inner = BLOCKS.include?(node.name) ? Dom.key(node) : block
            asides += loose_words.call(node, inner) if holds
            pending.concat(node.element_children.map { |child| [child, inner] })
          end
        end
        Dom.text(sibling).length - asides <= Dom.text(date).length + 40
      end
      key = Dom.key(body)
      depth = 0
      node = author
      while node&.element? && Dom.key(node) != key
        return false if quote_like?(node)
        return false if node.xpath("preceding-sibling::*").any? { |sibling| !heading_or_buttons?(sibling) || dated.call(sibling) }
        return false if node.xpath("following-sibling::*").any? { |sibling| undated ? dated.call(sibling) : posted.call(sibling) }

        depth += 1 unless node == author
        node = node.parent
      end
      depth <= 1
    end

    def published?(node)
      node["itemprop"].to_s.split.include?("datePublished")
    end

    def quote_like?(node)
      %w[blockquote q figure cite footer].include?(node.name) || "#{node['class']} #{node['id']} #{node['role']}".match?(/quote/i)
    end

    def heading_or_buttons?(node)
      node.name.match?(/\A(h[1-6]|ul|ol)\z/) || node["class"].to_s.split.include?("ignore")
    end

    def repeats(line, panel, name, source)
      number = panel[PostAttribution::PANEL]
      number = "" if !number.empty? && linked?(panel)
      href = profile_href(panel, name, source) unless number.empty?
      line[PostAttribution::REPEAT] = href == false ? "" : [number, href].compact.join(" ")
    end

    def profile_href(panel, name, source)
      link = link_around(source, panel) || source.css("a[href]").find { |inner| Dom.text(inner).casecmp?(name) }
      links = panel.css("a[href]").reject { |candidate| contact?(candidate, panel) && !author_rel?(candidate) }
      return link ? link["href"] : person_or_identity(panel, source) if links.empty?

      named = links.select do |candidate|
        Dom.text(candidate).casecmp?(name) && name.match?(LETTER) && !shows_address?(candidate)
      end.map { |candidate| candidate["href"] }
      return false if link.nil? && !named.empty?

      hrefs = link ? [link["href"]] : links.select { |candidate| !opener?(candidate) && (avatar_link?(candidate) || profile_link?(candidate)) }.map { |candidate| candidate["href"] }
      hrefs = (hrefs + named).uniq
      return person_or_identity(panel, source) if hrefs.empty?

      hrefs.size == 1 ? hrefs.first : false
    end

    def person_or_identity(panel, source)
      id = person_id(panel, source)
      id.nil? ? identity(panel.css("a[href]")) : id
    end

    def person_id(panel, source)
      unless microdata_person(source) || rdfa_person(source)
        text = Dom.text(source)
        inner = source.css("[itemscope], [typeof]").find { |node| Dom.text(node) == text }
        source = inner if inner
      end
      return false if related?(source, panel)

      around = person_around(source, panel)
      return around if around

      own = microdata_person(panel) || rdfa_person(panel)
      return (item_below?(source, panel) ? false : own) if own

      false if panel.css("[itemscope], [typeof]").any? { |node| microdata_person(node) || rdfa_person(node) }
    end

    def item_below?(node, stop)
      stop_key = Dom.key(stop)
      while node&.element? && Dom.key(node) != stop_key
        return true if node.key?("itemscope") || node.key?("typeof")

        node = node.parent
      end
      false
    end

    def related?(node, panel)
      return false unless semantic?(node, panel)

      text = Dom.text(node)
      items = node.css("*").select { |inner| Dom.text(inner) == text }
      inside = items.size
      stop_key = Dom.key(panel)
      while node&.element?
        items << node
        break if Dom.key(node) == stop_key

        node = node.parent
      end
      ids = []
      people = []
      items.each_with_index do |item, index|
        about = item["about"].to_s.strip
        object = (item["resource"] || item["href"] || item["src"]).to_s.strip
        if item.key?("typeof")
          return true if !about.empty? && !object.empty? && (about != object || expand(item, about) != expand(item, object))
          terms = "#{item['rel']} #{item['rev']}"
          hanging = !about.empty? && object.empty? && !terms.strip.empty? &&
                    (terms.include?(":") || ([item] + item.ancestors.to_a).any? { |scope| scope.element? && scope.key?("vocab") })
          return true if hanging && (index > inside || (index == inside && (item.key?(META) || !item.css("[property], [#{META}]").empty?)))
        else
          terms = "#{item['rel']} #{item['rev']}"
          relation = terms.include?(":") || item.key?("property") ||
                     (!terms.strip.empty? && ([item] + item.ancestors.to_a).any? { |scope| scope.element? && scope.key?("vocab") })
          held = relation && !object.empty? && subject(item)
          return true if held && !held.empty? && (object != held || expand(item, object) != subject(item, true))
          return true if relation && object.empty? && !terms.strip.empty? && !subject(item).to_s.empty?

          ids << about unless about.empty?
        end

        id = microdata_person(item) || rdfa_person(item)
        ids << id if id
        people << id if typed_person?(item)
      end
      ids.uniq.size > 1 || (people.size > 1 && people.include?(nil))
    end

    def semantic?(node, stop)
      return true if node.at_css(SEMANTIC_SELECTOR)

      stop_key = Dom.key(stop)
      while node&.element?
        return true if SEMANTIC.any? { |name| node.key?(name) }
        break if Dom.key(node) == stop_key

        node = node.parent
      end
      false
    end

    def subject(node, expanded = false)
      node.ancestors.each do |ancestor|
        break unless ancestor.element?

        value = ancestor["about"] if ancestor.key?("about")
        value ||= ancestor["resource"] if ancestor.key?("typeof") && ancestor.key?("resource")
        next if value.nil?

        value = value.to_s.strip
        return expanded ? expand(ancestor, value) : value
      end
      nil
    end

    def typed_person?(node)
      (node.key?("itemscope") && node["itemtype"].to_s.split.any? { |type| type.match?(%r{/Person/?\z}i) }) ||
        (node.key?("typeof") && node["typeof"].to_s.split.any? { |type| type.match?(%r{(?:\A|[:/])Person/?\z}i) })
    end

    def person_around(node, stop = nil)
      stop_key = stop && Dom.key(stop)
      while node&.element? && (stop_key.nil? || Dom.key(node) != stop_key)
        return microdata_person(node) || rdfa_person(node) if node.key?("itemscope") || node.key?("typeof")

        node = node.parent
      end
      nil
    end

    def microdata_person(node)
      id = node["itemid"].to_s.strip
      person = node["itemtype"].to_s.split.any? { |type| type.match?(%r{\Ahttps?://schema\.org/Person/?\z}i) }
      id if node.key?("itemscope") && person && !id.empty?
    end

    def rdfa_person(node)
      return unless node.key?("typeof")

      id = (node["about"] || node["resource"]).to_s.strip
      vocab = ([node] + node.ancestors.to_a).find { |ancestor| ancestor.element? && ancestor.key?("vocab") }
      schema = vocab && vocab["vocab"].to_s.strip.match?(PERSON_VOCAB)
      bound = bindings(node)
      prefixes = bound.select { |_, uri| uri.match?(PERSON_VOCAB) }.keys
      person = node["typeof"].to_s.split.any? do |type|
        type.match?(%r{\Ahttps?://(?:schema\.org/|xmlns\.com/foaf/0\.1/)Person/?\z}i) || (schema && type.match?(/\APerson\z/i)) ||
          prefixes.any? { |prefix| type.casecmp?("#{prefix}:Person") }
      end
      return unless person && !id.empty?

      expand(node, id, bound)
    end

    def bindings(node)
      bound = {}
      ([node] + node.ancestors.to_a).each do |ancestor|
        next unless ancestor.element?

        own = {}
        ancestor.attribute_nodes.each do |attribute|
          own[attribute.name.downcase.delete_prefix("xmlns:")] = attribute.value.to_s.strip if attribute.name.downcase.start_with?("xmlns:")
        end
        ancestor["prefix"].to_s.scan(/(\S+):\s+(\S+)/).each { |name, uri| own[name.downcase] = uri } if ancestor.key?("prefix")
        own.each { |name, uri| bound[name] ||= uri }
      end
      bound["schema"] ||= "https://schema.org/"
      bound["foaf"] ||= "http://xmlns.com/foaf/0.1/"
      bound
    end

    def expand(node, id, bound = nil)
      curie = id.match(CURIE) unless id.empty? || (bound.nil? && id.match?(%r{\A[a-z][a-z0-9+.-]*://}i))
      return id unless curie

      bound ||= bindings(node)
      bound.key?(curie[1].downcase) ? "#{bound[curie[1].downcase]}#{curie[2]}" : id
    end

    NAME_START = "\\p{L}_A-Za-z\\u00C0-\\u00D6\\u00D8-\\u00F6\\u00F8-\\u02FF\\u0370-\\u037D\\u037F-\\u1FFF\\u200C\\u200D" \
                 "\\u2070-\\u218F\\u2C00-\\u2FEF\\u3001-\\uD7FF\\uF900-\\uFDCF\\uFDF0-\\uFFFD\\u{10000}-\\u{EFFFF}"
    CURIE = /\A\[?([#{NAME_START}][#{NAME_START}\p{N}\p{M}\p{Pc}\u00B7\u0300-\u036F\u203F\u2040.-]*):([^\]]*)\]?\z/.freeze

    PERSON_VOCAB = %r{\A(?:https?://schema\.org/?|https?://xmlns\.com/foaf/0\.1/?)\z}i.freeze

    def identity(links)
      mails = links.map { |candidate| candidate["href"].to_s.strip.delete("\t\n\r") }.select { |href| href.match?(MAILTO) }.uniq
      "#{IDENTITY}#{mails.join("\n")}" unless mails.empty?
    end

    def avatar_link?(link)
      Dom.text(link).empty? && !nowhere?(link) && !link.key?(MADE)
    end

    def nowhere?(link)
      link["href"].to_s.strip.match?(/\A(?:#|javascript:)/i)
    end

    def opener?(link)
      link["href"].to_s.strip.match?(/\A(?:#?|javascript:.*)\z/im) && link["class"].to_s.split.include?("dropdown-trigger") &&
        !link["rel"].to_s.downcase.split.include?("author")
    end

    def contact?(link, panel)
      return true if bootlike_entry?(link, panel)

      key = Dom.key(panel)
      node = link.parent
      while node&.element? && Dom.key(node) != key
        if Dom.signature(node).match?(CONTACT) && !node["class"].to_s.split.include?(FIELD)
          return !profile_link?(link) || menu_entry?(link)
        end

        node = node.parent
      end
      false
    end

    def bootstrap_menu?(node, panel)
      classes = node["class"].to_s.split
      dropdown = node.parent
      return false unless node.name == "ul" && classes.include?("dropdown-menu") && classes.include?("dropdown-contents") &&
                          dropdown&.element? && dropdown.name == "div" && Dom.key(dropdown) != Dom.key(panel)

      outer = dropdown["class"].to_s.split
      toggles = dropdown.element_children.reject { |child| Dom.key(child) == Dom.key(node) }
      return false unless outer.include?("dropdown") && !outer.include?("show") && !expanded?(dropdown, outer) &&
                          THEME.none? { |name| node.key?(name) || dropdown.key?(name) } && toggles.size <= 1

      shown = bootstrap_open?(node, classes, toggles, panel)
      (shown || (!classes.include?("show") && !expanded?(node, classes))) && toggles.all? do |toggle|
        toggle.name == "button" && toggle["class"].to_s.split.include?("dropdown-toggle") && (shown || toggle["aria-expanded"] != "true")
      end
    end

    def bootstrap_open?(menu, classes, toggles, panel)
      dropdown = menu.parent
      bootlike_panel?(panel) && Dom.key(dropdown.parent) == Dom.key(panel) && dropdown["class"].to_s.split.include?("btn-group") &&
        classes.include?("show") && !menu.key?("aria-hidden") && toggles.all? do |toggle|
          toggle["data-bs-toggle"] == "dropdown" && toggle["aria-expanded"] == "true" && toggle["class"].to_s.split.include?("show")
        end &&
        menu["style"].to_s.split(";").all? { |pair| POPPER.include?(pair.split(":", 2).first.to_s.strip.downcase) }
    end

    def bootlike_panel?(panel)
      body = panel.next_element
      row = panel.parent
      box = row&.parent
      panel.name == "div" && panel["id"].to_s.match?(/\Aprofile\d+\z/) && panel["class"].to_s.split.include?("postprofile") &&
        MICRODATA.none? { |key| panel.key?(key) } &&
        body && body.name == "div" && body["class"].to_s.split.include?("postbody") &&
        row.name == "div" && row["class"].to_s.split.include?("row") &&
        box&.element? && box.name == "div" && box["class"].to_s.split.include?("card-body") &&
        numbered?(panel, box.parent, "card")
    end

    def menu_entry?(link)
      (link["class"].to_s.split - ["last-cell"]).empty? && link.at_css("span.contact-icon") &&
        link.ancestors.any? { |node| node.element? && node["class"].to_s.split.include?("contact-icons") }
    end

    def bootlike_entry?(link, panel)
      return false unless link["class"].to_s.split == ["dropdown-item"] && bootlike_panel?(panel)

      item = link.parent
      menu = item&.parent
      item&.element? && item.name == "li" && item.element_children.size == 1 && menu&.element? &&
        link.element_children.size == 1 && link.element_children.first.name == "span" &&
        link.element_children.first["class"].to_s.split.size == 1 && link.element_children.first["class"].to_s.end_with?("-icon") &&
        bootstrap_menu?(menu, panel)
    end

    def profile_link?(link)
      mail = link["href"].to_s.strip.match?(MAILTO)
      text = Dom.text(link)
      text = "" if text.match?(PROFILE) && shows_address?(link)
      words = "#{text} #{link['aria-label']} #{link['title']}".gsub(ADDRESS, "")
      words = words.gsub(EMAIL, "") if mail
      author_rel?(link) || words.match?(PROFILE)
    end

    def shows_address?(link)
      href = link["href"].to_s.strip
      text = Dom.text(link)
      return true if link.key?(MADE) && !link.key?(FOREIGN) && ((link[MADE] == "l" && link.key?(BOARD)) || made_text?(text, href, link[MADE])) &&
                     (made_row?(link) || field_row?(link, href, text))
      return true if link.key?(MADE) && !link.key?(FOREIGN) && (made_row?(link) || field_row?(link, href, text)) && board_panel?(link)

      field_value?(link, href) || address_link?(link) || (href.match?(MAILTO) && shown?(Dom.text(link), href))
    end

    def board_panel?(link)
      node = link.parent
      node = node.parent while node&.element? && !node["class"].to_s.split.include?("postprofile")
      return false unless node&.element? && (NAMES - ["id"] + ["itemprop"]).none? { |name| node.key?(name) }

      outer = node.parent&.parent
      (prosilver_panel?(node) && outer&.element? && outer.name == "div" && outer["class"].to_s.split.include?("post")) || bootlike_panel?(node)
    end

    def field_row?(link, href, text)
      field_rows(link).any? || field_copy?(link, href, text)
    end

    def field_rows(link)
      rows = []
      node = link.parent
      while node&.element?
        rows << node if node["class"].to_s.split.include?(FIELD)
        node = node.parent
      end
      rows
    end

    def plain_row(link)
      [link.parent, link.parent&.parent].find { |node| node&.element? && node.name == "dd" && node["class"].to_s.strip.empty? }
    end

    def made_row?(link)
      [link.parent, link.parent&.parent].any? do |node|
        next false unless node&.element?

        (node.name == "dd" &&
          node["class"].to_s.split.all? { |name| name.match?(/\Aprofile-(?:[a-z0-9_]+|[a-z0-9_-]*field[a-z0-9_-]*)\z/) }) ||
          (node.name == "div" && node["class"].to_s.split.sort == %w[d-md-block d-none] && node.parent&.element? &&
            node.parent["class"].to_s.split.include?("postprofile") && bootlike_panel?(node.parent))
      end
    end

    def made_text?(text, href, made = nil)
      return true if text.empty?

      squeezed = href.gsub(/[[:space:]]+/, " ")
      bare = squeezed.sub(SCHEME, "")
      return true if squeezed.start_with?(text) || bare.start_with?(text) ||
                     [squeezed, squeezed.gsub("/ ", "/")].any? { |whole| address_end?(whole, text) }

      if made == "w" && text[PHPBB_CUT] == " " && text.match?(/\Awww\./i)
        mark, rest = text[(PHPBB_CUT + 1)..].split(" ", 2)
        return true if !mark.to_s.empty? && rest.to_s.length >= PHPBB_END
      end

      head, tail = text.split(/ (?:\.\.\.|…) /, 2)
      return false if tail.nil?

      starts = !head.empty? && (squeezed.start_with?(head) || bare.start_with?(head))
      ends = !tail.empty? && squeezed.end_with?(tail)
      return true if starts && ends
      scheme = head[SCHEME]
      return true if made == "w" && squeezed.start_with?("http://")

      kept = (scheme && scheme.casecmp?(squeezed[SCHEME].to_s)) ||
             (shared_address?(head.sub(SCHEME, ""), bare) && shared_address?(tail.reverse, squeezed.reverse))
      return false unless starts || ends || kept

      text.match?(%r{\w[.:/@]+\w}) || [head, tail].none? { |part| part.match?(/\s/) }
    end

    def shared_address?(one, other)
      size = 0
      size += 1 while size < one.length && size < other.length && one[size] == other[size]
      one[0, size].match?(%r{[.:/@#?=&]})
    end

    def address_end?(whole, text)
      return false unless whole.end_with?(text)

      before = whole[-text.length - 1]
      before.nil? || !before.match?(/[[:alnum:]]/) || !text[0].match?(/[[:alnum:]]/)
    end

    def field_value?(link, href)
      mail = href.match?(MAILTO)
      return false unless mail || (href.match?(SCHEME) && link["class"].to_s.split.any? { |name| POSTLINKS.include?(name) })

      text = Dom.text(link)
      return false if text.empty?
      return false unless field_row?(link, href, text)
      return shown?(text, href) if text.include?(" ... ")

      return href.sub(MAILTO, "").casecmp?(text) if mail

      href == text || href == "http://#{text}" ||
        (link["class"].to_s.split.include?("postlink-local") && dd_row?(link) && href.end_with?("/#{text}") && board_path?(link, href, text) &&
          (text.match?(ADDRESS_TEXT) || board_word?(link, href, text)))
    end

    def dd_row?(link)
      [link.parent, link.parent&.parent].any? { |node| node&.element? && node.name == "dd" }
    end

    def board_word?(link, href, text)
      return false unless board_path?(link, href, text)

      rows = field_rows(link)
      rows.empty? || rows.any? { |node| node["class"].to_s.split.any? { |name| name.match?(/\Aprofile-[a-z_]+\z/) } }
    end

    def board_path?(link, href, text)
      return true if link.key?(BOARD)

      !link.key?(FOREIGN) && href.sub(SCHEME, "").delete_suffix("/#{text}").split("/", -1).drop(1).size <= 1
    end

    def field_copy?(link, href, text)
      row = plain_row(link)
      return false unless row

      mark_copies(row) unless row.key?(COPY)
      link.key?(COPY)
    end

    def mark_copies(row)
      row[COPY] = ""
      said = Dom.text(row)
      copies = {}
      sibling = row.next_element
      while sibling && sibling["class"].to_s.split.include?(FIELD)
        sibling.css("a").each { |other| copies[[other["href"].to_s.strip, Dom.text(other)]] = true } if Dom.text(sibling) == said
        sibling = sibling.next_element
      end
      return if copies.empty?

      row.css("a").each { |link| link[COPY] = "" if copies.key?([link["href"].to_s.strip, Dom.text(link)]) }
    end

    def address_link?(link)
      classes = link["class"].to_s.split
      return false unless classes.any? { |name| POSTLINKS.include?(name) }

      text = Dom.text(link)
      href = link["href"].to_s.strip
      local = classes.include?("postlink-local") && dd_row?(link) && href.match?(SCHEME) && href.end_with?("/#{text}") && board_path?(link, href, text)
      return false unless (local && (text.match?(ADDRESS_TEXT) || (!text.match?(PROFILE) && field_row?(link, href, text)))) || text.match?(ADDRESS_TEXT)
      return false unless local || text.include?(" ... ") || href == text || href == "http://#{text}" || href.sub(MAILTO, "").casecmp?(text) ||
                          (text.include?("/") && dd_row?(link) && field_row?(link, href, text) && board_path?(link, href, text))

      shown?(text, href)
    end

    def shown?(text, href)
      head, tail = text.split(" ... ", 2)
      if href.match?(MAILTO)
        href = href.sub(/\?.*/m, "")
        return href.sub(MAILTO, "").casecmp?(text) || href.casecmp?(text) unless tail
      end
      return href.end_with?(text) unless tail
      return false if head.match?(/\s/) || tail.match?(/\s/)
      scheme = head[SCHEME]
      return false if scheme && !href.downcase.start_with?(scheme.downcase)
      return false unless scheme || href.match?(MAILTO) || href.downcase.start_with?("http://")

      start = head.sub(SCHEME, "").downcase
      address = href.sub(SCHEME, "").downcase
      return false if (scheme ? href : address).length <= PHPBB_LONG

      cut = address[0, PHPBB_CUT - (head.length - start.length)].to_s
      !start.empty? && head.length == PHPBB_CUT && start == cut && tail == href[-PHPBB_END..].to_s
    end

    def author_rel?(link)
      link["rel"].to_s.downcase.split.include?("author")
    end

    def linked?(panel)
      Dom.ancestors_named(panel, "a").any? { |node| node.key?("href") }
    end

    def link_around(source, panel)
      key = Dom.key(panel)
      node = source
      while node&.element? && Dom.key(node) != key
        return node if node.name == "a" && node.key?("href")

        node = node.parent
      end
      nil
    end

    # The post beside the panel may open with a line naming the poster
    # already, as phpBB's "by name » date" does.
    def bylined?(panel, name)
      by_name = /(?:\A|\s)#{BY}#{Regexp.escape(name)}(?!\w)/i
      panel.parent.element_children.any? do |sibling|
        Dom.key(sibling) != Dom.key(panel) && Dom.text(sibling)[0, MAX_HEAD].match?(by_name)
      end
    end

    def named(panel)
      holders = panel.css(HOLDERS).select { |node| name_holder?(node) }
      # A holder around another ("avatar-username" around "username") can
      # hold the name twice, as responsive copies.
      outer = Set.new
      key = Dom.key(panel)
      holders.each do |holder|
        node = holder.parent
        node = node.parent while node&.element? && Dom.key(node) != key && outer.add?(Dom.key(node))
      end
      holders.reject! { |holder| outer.include?(Dom.key(holder)) }
      holders.each do |holder|
        source = first_link(holder) || holder
        text = name_text(source)
        return [text, source] if text
      end
      link_name(panel)
    end

    def name_holder?(node)
      node["itemprop"].to_s.split.any? { |prop| ITEMPROPS.include?(prop) } || Dom.signature(node).match?(NAME_CLASS)
    end

    # A holder may hold the member's badges too; the profile link is the name.
    def name_text(source)
      text = Dom.text(source)
      text if text.length.between?(1, MAX_NAME)
    end

    # Without a named element, a panel that opens with a link opens with the
    # member's profile link. A block of stats ends with links (location,
    # website) that name no one.
    def link_name(panel)
      link = first_link(panel)
      text = link && Dom.text(link)
      [text, link] if text && text.length <= MAX_NAME && Dom.text(panel).start_with?(text)
    end

    def first_link(node)
      node.css("a[href]").find { |link| Dom.text(link).match?(LETTER) }
    end

    def date(panel, name)
      own = !panel[PostAttribution::PANEL].to_s.empty?
      field = nil
      panel.css(STAMPS).each do |stamp|
        unless stamp?(stamp, own)
          if !field && own && stamp?(stamp, false)
            text = Dom.text(widened(stamp, panel, name))
            field = text if date_text?(text, name) && !text.match?(MEMBER_DATE)
          end
          next
        end

        text = Dom.text(widened(stamp, panel, name))
        next unless date_text?(text, name) && !text.match?(MEMBER_DATE)

        loose = contact_icon?(stamp) && contact_menu?(stamp, panel)
        return [field, true] if field && contact_icon?(stamp)

        return [text, loose]
      end
      return [field, true] if field

      nil
    end

    def contact_menu?(node, panel)
      node = node.parent
      while node&.element? && Dom.key(node) != Dom.key(panel)
        classes = node["class"].to_s.split
        return bootstrap_menu?(node, panel) if node.name == "ul" && classes.include?("dropdown-menu")

        if classes.include?("contact-icons") && classes.include?("dropdown-contents")
          dropdown = node.parent
          return false if node.name != "div" || expanded?(node, classes) || !dropdown&.element? || dropdown.name != "div" ||
                          Dom.key(dropdown) == Dom.key(panel) || OWN_MENU.any? { |name| node.key?(name) } ||
                          !alone?(node, dropdown) || named_menu?(dropdown, panel)

          outer = dropdown["class"].to_s.split
          return outer.include?("dropdown") &&
                 !expanded?(dropdown, outer, !(opened?(dropdown) && prosilver_panel?(panel) && contact_row?(dropdown, panel)))
        end

        node = node.parent
      end
      false
    end

    def contact_row?(dropdown, panel)
      row = dropdown.parent&.parent
      row&.element? && row.name == "dd" && row["class"].to_s.split == ["profile-contact"] &&
        THEME.none? { |name| row.key?(name) } && Dom.key(row.parent) == Dom.key(panel)
    end

    def named_menu?(dropdown, panel)
      key = Dom.key(panel)
      [dropdown, dropdown.parent, dropdown.parent&.parent].any? do |node|
        node&.element? && Dom.key(node) != key && THEME.any? { |name| node.key?(name) }
      end
    end

    def opened?(dropdown)
      node = dropdown.parent
      return false unless node&.element? && node.name == "div"

      classes = node["class"].to_s.split
      (%w[dropdown-container dropdown-visible visible] - classes).empty? && (classes & %w[dropdown-up dropdown-down]).any? &&
        toggled?(dropdown["style"].to_s) && THEME.none? { |name| dropdown.key?(name) || node.key?(name) } &&
        !node.at_css("[aria-expanded=true]")
    end

    def toggled?(style)
      declarations = style.split(";").map(&:strip).reject(&:empty?).map { |pair| pair.split(":", 2).map { |part| part.to_s.strip.downcase } }
      declarations.include?(%w[display block]) &&
        declarations.all? { |name, value| (name == "display" && value == "block") || PLACED.include?(name) }
    end

    def prosilver_panel?(panel)
      holder = panel.parent
      panel.name == "dl" && panel["class"].to_s.split.include?("postprofile") &&
        MICRODATA.none? { |key| panel.key?(key) } &&
        [panel.previous_element, panel.next_element].any? { |side| side && side.name == "div" && side["class"].to_s.split.include?("postbody") } &&
        holder&.element? && holder.name == "div" && holder["class"].to_s.split.include?("inner") &&
        numbered?(panel, holder.parent, "post")
    end

    def numbered?(panel, box, name)
      number = panel["id"].to_s[/\Aprofile(\d+)\z/, 1]
      return false unless !number.nil? && box&.element? && box.name == "div" && box["class"].to_s.split.include?(name)
      return box["id"] == "p#{number}" if box.key?("id")

      anchor = box.previous_element
      !anchor.nil? && anchor.name == "div" && anchor["class"].to_s.split == ["hiddenanchor"] && anchor["id"] == "p#{number}" &&
        anchor.children.empty?
    end

    def alone?(menu, dropdown)
      dropdown.element_children.all? do |child|
        Dom.key(child) == Dom.key(menu) || (child.name == "div" && child["class"].to_s.split.include?("pointer"))
      end
    end

    def expanded?(node, classes, styled = true)
      node.name == "details" || node.key?("open") || classes.include?("open") || node["aria-expanded"] == "true" ||
        node["aria-hidden"] == "false" || (styled && node["style"].to_s.match?(/display\s*:\s*(?!none)\w/i))
    end

    def contact_icon?(node)
      classes = node["class"].to_s.split
      item = node.name == "span" && node.parent&.element? && node.parent.name == "a" && node.parent["class"].to_s.split.include?("dropdown-item")
      node.name != "time" && !node.key?("datetime") && (classes.include?("contact-icon") || (item && classes.size == 1)) &&
        classes.all? { |name| name == "contact-icon" || name.match?(/\A[a-z_]+-icon\z/) } && !"#{node['id']} #{node['itemprop']}".match?(DATE_CLASS)
    end

    def stamp?(node, own = true)
      signature = Dom.signature(node)
      return false unless node.name == "time" || node.key?("datetime") || signature.match?(DATE_CLASS)
      classes = node["class"].to_s.split
      if own && !node.key?("datetime") && classes.include?(FIELD) && postprofile?(node)
        names = classes.reject { |name| name.match?(/\Aprofile-[a-z_]*\z/) } << node["id"].to_s << node["itemprop"].to_s
        return false unless names.any? { |name| name.downcase.match?(DATE_CLASS) }
      end

      !signature.match?(MEMBER_DATE_CLASS) && Dom.text(node).match?(/\d/)
    end

    def postprofile?(row)
      list = row.parent
      return false unless list&.element? && list["class"].to_s.split.include?("postprofile")
      labels = THEME - ["id"]
      return false if labels.any? { |name| list.key?(name) } || (labels + ["id"]).any? { |name| row.key?(name) }

      return false unless [list.previous_element, list.next_element].any? { |side| side && side.name == "div" && side["class"].to_s.split.include?("postbody") }

      holder = list.parent
      box = holder&.element? ? holder.parent : nil
      holder = holder&.element? && holder.name == "div" ? holder["class"].to_s.split : []
      (row.name == "dd" && list.name == "dl" && holder.include?("inner") && numbered?(list, box, "post")) ||
        (row.name == "div" && list.name == "div" && holder.include?("row") && box&.element? && box.name == "div" &&
          box["class"].to_s.split.include?("card-body") && numbered?(list, box.parent, "card") &&
          (%w[d-none d-md-block] - row["class"].to_s.split).empty?)
    end

    # The outermost element around the date that stops short of the name,
    # so the line keeps the verb: "answered Jan 4, 2024".
    def widened(stamp, panel, name)
      stamp = stamp.parent while Dom.key(stamp.parent) != Dom.key(panel) && date_text?(Dom.text(stamp.parent), name)
      stamp
    end

    def date_text?(text, name)
      text.length <= MAX_DATE && !text.include?(name)
    end

    def line(document, name, date)
      line = document.create_element("p")
      strong = document.create_element("strong")
      strong.content = name
      line.add_child(strong)
      line.add_child(document.create_text_node(" · #{date}")) if date
      line
    end
  end
end
