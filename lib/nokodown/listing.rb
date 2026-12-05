# frozen_string_literal: true

module Nokodown
  # Posts on a blog index, products in a category, events in a calendar:
  # runs of sibling items alike in tag and leading class, each with a title
  # that links to its own page, that hold most of the content's text. Items
  # differ in post ids and category classes, so only the leading class is
  # compared.
  module Listing
    ITEM_TAGS = Set.new(%w[article div li section]).freeze
    # Unnamed divs and sections are layout columns, not items.
    UNNAMED_ITEMS = Set.new(%w[article li]).freeze
    MIN_ITEMS = 3
    SHARE = 0.75
    # An item has a title and perhaps a subtitle; page sections and columns,
    # one of which can be the article itself, have more headings.
    MAX_HEADINGS = 2
    # A date or a button cleaning took from each item is no reason to
    # clean the page again.
    CLEANED_SHARE = 0.05
    # Less text than this share of the page, removed, cannot be CLEANED_SHARE
    # of a listing's, which holds SHARE of the page; halved for spacing.
    LEAST_REMOVED = SHARE * CLEANED_SHARE / 2
    HEADINGS = "h1, h2, h3, h4, h5, h6"
    RECORD_PARTS = "table, pre, code"
    SCRIPT_LINK = /\Ajavascript:/i.freeze
    DESCENDANTS = "descendant::*"
    TITLE = "data-nokodown-listed"

    module_function

    # Keys of the listing's items, of everything inside them and of the
    # elements around them, for conditional cleaning to leave alone, and
    # of the items, the elements around them and those that hold an item's
    # title, which no step removes.
    def keys(items)
      inside = Set.new
      around = Set.new
      outer = Set.new
      items.each do |item|
        next unless inside.add?(Dom.key(item))

        outer << Dom.key(item)
        item.xpath(DESCENDANTS).each { |node| inside << Dom.key(node) }
        item.css(HEADINGS).each do |heading|
          node = heading
          node = node.parent while node != item && outer.add?(Dom.key(node))
        end
        ancestor = item.parent
        while ancestor&.element?
          key = Dom.key(ancestor)
          break if key && !around.add?(key)

          ancestor = ancestor.parent
        end
      end
      [(inside | around).delete(nil), (outer | around).delete(nil)]
    end

    # The items, outermost first, once the runs of one root hold most of
    # the text of all of them: a shop's home page lists products, with
    # prices for text, beside posts. A block can turn down the candidates
    # before their text is measured. counts: those of the page, if made.
    def items(roots, counts = nil)
      pages = {}.compare_by_identity
      candidates = roots.map { |root| [root, candidate_runs(root, pages)] }
      return [] if candidates.all? { |_, runs| runs.empty? }
      return [] if block_given? && !yield(candidates.flat_map { |_, runs| runs.flat_map(&:last) })

      stats = roots.map { |root| counts || Stats.new(root) }
      total = roots.each_with_index.sum { |root, index| stats[index].text_chars(root) }
      return [] if total.zero?

      shorter = shorter_copies(candidates, stats, pages)
      candidates.each_with_index.flat_map do |(_, runs), index|
        runs = runs.select do |_, run|
          texts = run.count { |item| stats[index].text_chars(item).positive? }
          !shorter.include?(run.object_id) && texts * 2 >= run.size
        end
        items = outermost(runs.flat_map(&:last))
        items.sum { |item| stats[index].text_chars(item) } < total * SHARE ? [] : items
      end
    end

    # Whether cleaning removed one of the items, something in one or
    # something around one, given the keys of what it removed and of those
    # and every element above them.
    def touched?(items, cleaned, cleaned_under)
      seen = Set.new
      items.any? do |item|
        next true if cleaned_under.include?(Dom.key(item))

        node = item.parent
        found = false
        while node&.element?
          key = Dom.key(node)
          break if key && !seen.add?(key)
          break found = true if cleaned.include?(key)

          node = node.parent
        end
        found
      end
    end

    # Whether cleaning removed at least CLEANED_SHARE of the items' text.
    def thinned?(items, cleaned, cleaned_under)
      total = 0
      removed = 0
      memo = {}
      items.each do |item|
        length = Dom.text(item).length
        total += length
        removed += inside_item?(item, cleaned, memo) ? length : removed_length(item, cleaned, cleaned_under)
      end
      removed.positive? && removed >= total * CLEANED_SHARE
    end

    # Only the elements above a removed one are entered. A line the steps
    # after cleaning would take again is not counted.
    def removed_length(item, cleaned, cleaned_under)
      return 0 unless cleaned_under.include?(Dom.key(item))

      length = 0
      stack = [item.first_element_child]
      until stack.empty?
        node = stack.pop
        next unless node

        stack << node.next_element
        key = Dom.key(node)
        if cleaned.include?(key)
          text = Dom.text(node)
          length += text.length unless Pruner.taken_again?(text, node)
        elsif cleaned_under.include?(key)
          stack << node.first_element_child
        end
      end
      length
    end

    # Runs whose every title links where a run with more text links too: a
    # map's previews of the entries listed below it.
    def shorter_copies(candidates, stats, pages)
      runs = candidates.each_with_index.flat_map do |(_, found), index|
        found.map do |_, run|
          [run, run.sum { |item| stats[index].text_chars(item) }, run.map { |item| pages[item] }]
        end
      end
      longest = {}
      runs.each do |run, chars, pages|
        pages.each { |page| longest[page] = [run, chars] if page && (longest[page].nil? || longest[page][1] < chars) }
      end
      runs.filter_map do |run, chars, pages|
        run.object_id if pages.all? { |page| page && longest[page][1] > chars }
      end.to_set
    end

    # Where the first linked title of an item links.
    def destination(item, headings)
      headings.each do |heading|
        link = heading.css("a[href]").find { |anchor| page_link?(anchor) }
        node = heading.parent
        until link || node.nil? || node == item
          link = node if node.name == "a" && page_link?(node)
          node = node.parent
        end
        return link["href"].strip if link
      end
      nil
    end

    # [parent, run] for every run of alike teasers under root. Every item
    # holds a heading, so only the elements above a heading, with at least
    # MIN_ITEMS children that hold one, are parents.
    def candidate_runs(root, pages)
      climbed = Set.new
      counts = {}
      parents = {}
      root.css(HEADINGS).each do |heading|
        count_heading(heading, root, counts)
        node = heading
        while node != root && (parent = node.parent)&.element?
          key = Dom.key(node)
          break if key && !climbed.add?(key)

          (parents[Dom.key(parent) || parent.object_id] ||= [parent, 0])[1] += 1
          node = parent
        end
      end
      records = nil
      parents.each_value.select { |_, titled| titled >= MIN_ITEMS }.flat_map do |parent, _|
        children = parent.element_children.select { |child| ITEM_TAGS.include?(child.name) }
        next [] if children.size < MIN_ITEMS

        groups = children.group_by { |item| [item.name, item["class"].to_s.split.first.to_s.delete("0-9")] }
        groups.filter_map do |(name, leading), run|
          next if run.size < MIN_ITEMS || (leading.empty? && !UNNAMED_ITEMS.include?(name))
          next unless run.all? { |item| titled?(item, counts) }

          next unless Dom.ancestors_named(parent, "table").empty?

          records = !root.at_css(RECORD_PARTS).nil? if records.nil?
          [parent, run] if run.all? { |item| teaser?(item, counts, pages, records) }
        end
      end
    end

    # The headings in each element, held up to one too many: every
    # ancestor of an element over the limit is over it too.
    def count_heading(heading, root, counts)
      node = heading
      while node != root && (node = node.parent)&.element?
        key = Dom.key(node)
        next unless key

        held = counts[key] ||= []
        break if held.size > MAX_HEADINGS

        held << heading
      end
    end

    # Read from the counts, so no item is searched unless every item of
    # its run holds a title and a subtitle at most.
    def titled?(item, counts)
      key = Dom.key(item)
      key.nil? || (1..MAX_HEADINGS).cover?(counts.fetch(key, []).size)
    end

    def outermost(items)
      keys = items.filter_map { |item| Dom.key(item) }.to_set
      inside = {}
      items.reject { |item| inside_item?(item.parent, keys, inside) }
    end

    # Whether node is or lies in one of the items, remembered for every
    # element on the way up.
    def inside_item?(node, keys, memo)
      path = []
      found = false
      while node&.element?
        key = Dom.key(node)
        break found = memo[key] if memo.key?(key)
        break found = true if keys.include?(key)

        path << key if key
        node = node.parent
      end
      path.each { |key| memo[key] = found }
      found
    end

    def titles(items)
      items.flat_map { |item| item.css(HEADINGS).map { |heading| Dom.key(heading) } }.compact.to_set
    end

    # Marks the items' titles. An item's title is an H2 at most, so no item
    # stands for the page's headline.
    def demote_titles(roots, titles)
      return if titles.empty?

      roots.each do |root|
        root.css(HEADINGS).each do |heading|
          next unless titles.include?(Dom.key(heading))

          heading[TITLE] = ""
          next unless heading.name == "h1"

          h2 = heading.document.create_element("h2")
          heading.attributes.each { |name, attribute| h2[name] = attribute.value }
          h2.add_child(heading.children)
          heading.replace(h2)
        end
      end
    end

    # A teaser's title links to a page of its own. Documentation sections
    # link their headings to themselves, reference entries hold signatures,
    # parameter tables and code, and a thread's posts have no linked title.
    # Runs in a table are left out, so kept items never change how a table
    # is judged.
    def teaser?(item, counts, pages, records = true)
      key = Dom.key(item)
      headings = key ? counts.fetch(key, []) : item.css(HEADINGS)
      return false if headings.empty? || headings.size > MAX_HEADINGS
      return false if records && item.at_css(RECORD_PARTS)

      !(pages[item] = destination(item, headings)).nil?
    end

    def page_link?(link)
      href = link["href"].to_s.strip
      !href.empty? && !href.start_with?("#") && !href.match?(SCRIPT_LINK)
    end
  end
end
