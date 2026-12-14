# frozen_string_literal: true

module Nokodown
  # Forum software prints a panel of member details beside every post:
  # avatar, rank, join date, message and reaction counts. Repeated through a
  # thread it is a sixth of the output, yet its name is all that says who
  # wrote the post. The panel is reduced to one line, "**name**", with the
  # post's date when the panel holds it ("answered Jan 4, 2024").
  module MemberPanel
    HOLDERS = "[itemprop], [class]"
    # "username", "username-coloured" (phpBB), "message-name" (XenForo),
    # "cAuthorPane_author" (Invision).
    NAME_CLASS = /user-?name|(?<![a-z])(?:name|author|poster)(?![\w-])/.freeze
    ITEMPROPS = %w[author name].freeze
    STAMPS = "time, [datetime], [class]"
    STAMPS_IS = ":is(time, [datetime], [class])"
    DATE_CLASS = /date|time/.freeze
    # Dates that date the member, not the post.
    MEMBER_DATE = /\b(?:joined|join\s?date|member\ssince|registered|last\s(?:seen|active|visit)|local\stime)\b/i.freeze
    MEMBER_DATE_CLASS = /join|regist|last-?(?:seen|active|visit)|local-?time/.freeze
    BY = /(?:by|von|par|por)\s+/i.freeze
    LETTER = /\p{L}/.freeze
    MAX_NAME = 60
    MAX_DATE = 50
    # A post's title and by-line come first, within this many characters.
    MAX_HEAD = 200

    module_function

    def panel?(node)
      Dom.signature(node).match?(Patterns::MEMBER_PANEL)
    end

    def panel_for?(classes, id, has_anchors, node)
      return false if classes.nil? && id.nil?

      name_id = id && (!has_anchors || !node.key?(Dom::ANCHOR)) ? id : nil
      sig = if name_id.nil?
              classes.nil? ? "" : Dom.class_signature(classes)
            else
              Dom.signature_for(classes, name_id)
            end
      !sig.empty? && sig.match?(Patterns::MEMBER_PANEL)
    end

    # A panel with no name, a block of stats, is removed whole. In a post
    # PostAttribution writes a line for, the panel's line is a second one,
    # which goes with the header once the content is selected.
    def reduce(panel, key_match: false, streamed: false)
      name = name(panel, streamed: streamed)
      inserted = false
      if name && !bylined?(panel, name, key_match: key_match)
        line = line(panel.document, name, date(panel, name, key_match: key_match, streamed: streamed))
        line[PostAttribution::REPLACED] = "" if panel.key?(PostAttribution::REPLACED)
        panel.add_previous_sibling(line)
        inserted = true
      end
      panel.remove
      inserted
    end

    # The post beside the panel may open with a line naming the poster
    # already, as phpBB's "by name » date" does.
    def bylined?(panel, name, key_match: false)
      by_name = /(?:\A|\s)#{BY}#{Regexp.escape(name)}(?!\w)/i
      panel_key = Dom.key(panel) if key_match
      sibling = panel.parent.first_element_child
      while sibling
        diff = key_match ? Dom.key(sibling) != panel_key : sibling != panel
        return true if diff && Dom.text(sibling)[0, MAX_HEAD].match?(by_name)

        sibling = sibling.next_element
      end
      false
    end

    def name(panel, streamed: false)
      if streamed
        holders = panel.css(HOLDERS).select { |node| name_holder?(node) }
        holders.reject! { |holder| holder.css(HOLDERS).any? { |node| name_holder?(node) } }
        return holders.filter_map { |holder| name_text(holder) }.first || link_name(panel)
      end

      found = find_innermost_name(panel)
      return found if found.is_a?(String)

      link_name(panel)
    end

    # Returns the first innermost name holder's text, true if a holder had no
    # usable name, or false if none was found.
    def find_innermost_name(node)
      any_holder = false
      child = node.first_element_child
      while child
        if (child.key?("itemprop") || child.key?("class")) && name_holder?(child)
          sub = find_innermost_name(child)
          return sub if sub.is_a?(String)

          unless sub
            text = name_text(child)
            return text if text
          end
          any_holder = true
          child = child.next_element
          next
        end
        sub = find_innermost_name(child)
        return sub if sub.is_a?(String)

        any_holder = true if sub
        child = child.next_element
      end
      any_holder
    end

    def name_holder?(node)
      ip = node["itemprop"]
      return true if ip && ip.split.any? { |prop| ITEMPROPS.include?(prop) }

      Dom.signature(node).match?(NAME_CLASS)
    end

    # A holder may hold the member's badges too; the profile link is the name.
    def name_text(holder)
      text = Dom.text(first_link(holder) || holder)
      text if text.length.between?(1, MAX_NAME)
    end

    # Without a named element, a panel that opens with a link opens with the
    # member's profile link. A block of stats ends with links (location,
    # website) that name no one.
    def link_name(panel)
      link = first_link(panel)
      text = link && Dom.text(link)
      text if text && text.length <= MAX_NAME && Dom.text(panel).start_with?(text)
    end

    def first_link(node)
      node.css_impl("a[href]").to_a.find { |link| Dom.text(link).match?(LETTER) }
    end

    def date(panel, name, key_match: false, streamed: false)
      stamps = streamed ? panel.css(STAMPS).to_a : panel.css_impl(STAMPS_IS).to_a
      stamps.each do |stamp|
        next unless stamp?(stamp)

        text = Dom.text(widened(stamp, panel, name, key_match: key_match))
        return text if date_text?(text, name) && !text.match?(MEMBER_DATE)
      end
      nil
    end

    def stamp?(node)
      signature = Dom.signature(node)
      return false unless node.name == "time" || node.key?("datetime") || signature.match?(DATE_CLASS)

      !signature.match?(MEMBER_DATE_CLASS) && Dom.text(node).match?(/\d/)
    end

    # The outermost element around the date that stops short of the name,
    # so the line keeps the verb: "answered Jan 4, 2024".
    def widened(stamp, panel, name, key_match: false)
      if key_match
        panel_key = Dom.key(panel)
        stamp = stamp.parent while Dom.key(stamp.parent) != panel_key && date_text?(Dom.text(stamp.parent), name)
      else
        stamp = stamp.parent while stamp.parent != panel && date_text?(Dom.text(stamp.parent), name)
      end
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
