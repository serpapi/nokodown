# frozen_string_literal: true

module Nokodown
  # Writes who posted each post of a thread, and when, as one line before the
  # post's body: "**JGD** · April 2, 2024". The header it comes from (avatar,
  # rank, post count, permalink) is furniture that boilerplate removal drops,
  # which would leave a thread whose replies cannot be told apart.
  #
  # #call reads the attributions before boilerplate removal and marks where
  # they go; #write puts them in once the content is selected, so that the
  # lines, and the headers they replace, do not change what is selected.
  class PostAttribution
    Post = Struct.new(:node, :date, :author, :placement)
    Placement = Struct.new(:header, :body, :tail)

    DATES = "time, [itemprop~=datePublished], [itemprop~=dateCreated]"
    # "username", "ipsUsername", "bigusername" (vBulletin), "username-coloured"
    # (phpBB), "post-author", "cAuthorPane_author"; not "author-badge" or
    # "author_information", which hold more than the name.
    AUTHOR_CLASS = /
      user-?name(?:-colou?red)?(?![\w-])|
      (?<![a-z])(?:author|author-?name|poster|poster-?name|creator)(?![\w-])
    /x.freeze
    BY = /\A(?:by|von|par|por)\s+|\A@/i.freeze
    AD = /\A#{Patterns::AD_LABEL}\z/.freeze
    # Dates in the member panel beside a post date the member, not the post.
    MEMBER_DATE = /
      (?:joined|join\sdate|member\ssince|registered|last\s(?:seen|active)|
      mitglied\sseit|registriert(?:\sseit)?|membre\sdepuis|inscrit(?:\sle)?|miembro\sdesde|registrado)\W*\z
    /xi.freeze
    # A sibling that ends a post: what the climb passed over before it was
    # the body. A modifier ("has-signature") names a body that has one.
    CLOSING = /(?<![a-z])(?<!has-|with-)(?:signature|footer)(?![a-z])/.freeze
    YEAR = /(?<!\d)(?:19|20)\d\d(?!\d)/.freeze
    ISO_DATE = /\A\d{4}-\d\d-\d\d/.freeze
    LETTER = /\p{L}/.freeze
    MAX_NAME = 60
    MAX_DATE = 50
    # A post's header (user panel, title, date) is short; text longer than
    # this before the date is a body, as on Q&A sites that sign answers below.
    MAX_HEADER = 300
    # Labels a header may hold besides the name and date: "Posted", "Members".
    MAX_LABELS = 40
    MAX_PANEL = 200
    MIN_BODY = 25
    BODY_TAGS = %w[p blockquote pre table].freeze
    BODY_PROPS = %w[text articleBody].freeze
    BODY_PARTS = (BODY_TAGS + BODY_PROPS.map { |prop| "[itemprop~=#{prop}]" }).join(", ").freeze
    # "message-content", "post-body", "ipsType_richText"; not "text-right".
    BODY_CLASS = /(?<![a-z])(?:body|content|text)(?![\w-])/.freeze
    AUTHOR = "data-nokodown-author"
    DATE = "data-nokodown-date"
    REPLACED = "data-nokodown-replaced"
    SUBJECT = "data-nokodown-subject"
    QUOTED_SUBJECT = "quote"
    ACCOUNT = "data-user-id"
    TITLE = "data-nokodown-title"
    HEADINGS = "h1, h2, h3, h4, h5, h6"
    POST = "data-nokodown-post"
    LINE = "data-nokodown-line"
    PANEL = "data-nokodown-panel"
    REPEAT = "data-nokodown-repeat"
    OWNER = "data-nokodown-owner"
    OWN = "data-nokodown-own"
    OWN_PANEL = ""
    OWN_LINE = "line"
    MORE = "+"
    MAX_STEPS = 500
    SHOWN = %w[img picture video audio iframe embed object svg canvas math input hr].freeze
    SHOWN_PARTS = SHOWN.join(", ").freeze
    SEPARATOR = /\A\s*·\s*/.freeze
    ABSOLUTE = %r{\A[a-z][a-z0-9+.-]*://}i.freeze
    PANEL_CANDIDATES = %w[user poster author profile].flat_map { |word| ["[class*=#{word} i]", "[id*=#{word} i]"] }.join(", ").freeze
    QUOTE = /(?<![a-z])(?<!to-)(?:block|bb)?quot(?:e|ation)/.freeze
    QUOTE_TAGS = %w[blockquote q cite figure figcaption details].freeze
    QUOTE_PARTS = (QUOTE_TAGS + %w[[class] [id] [role]]).join(", ").freeze
    REPLY_PARTS = %w[p blockquote pre table ul ol].join(", ").freeze
    CELLS = %w[td th dt dd].freeze
    RENDERED = {
      "table" => %w[tr thead tbody tfoot], "thead" => %w[tr], "tbody" => %w[tr], "tfoot" => %w[tr],
      "tr" => %w[td th], "dl" => %w[dt dd div]
    }.freeze

    class << self
      def finish(nodes, urls = nil)
        repeats = nodes.flat_map { |node| (node[REPEAT] ? [node] : []) + node.css("[#{REPEAT}]").to_a }
        return nodes if repeats.empty?

        roots = nodes.each_with_index.to_h { |node, index| [Dom.key(node), index] }
        roots.delete(nil)
        removed = repeats.select { |repeat| !repeat[REPEAT].empty? && !cell?(repeat) && repeated?(repeat, nodes, roots, urls) }
        removed.each(&:remove)
        keys = removed.filter_map { |line| Dom.key(line) }.to_set
        nodes.reject { |node| keys.include?(Dom.key(node)) }
      end

      private

      def repeated?(repeat, nodes, roots, urls)
        return false unless alone?(repeat)

        number = mark(repeat).first
        node = following(repeat, nodes, roots)
        MAX_STEPS.times do
          if node.nil? || (node.element? && (node[LINE] || node[REPEAT]) && mark(node).first != number)
            return false
          elsif node.element? && node[LINE]
            return rendered?(node, roots) && same_line?(repeat, node, urls) && !preceded?(repeat, node, roots)
          elsif node.element? && (node[REPEAT] || post_subject?(node, repeat))
            node = following(node, nodes, roots)
          elsif node.element?
            return false if SHOWN.include?(node.name) && !responsive_rule?(node)

            node = node.child || following(node, nodes, roots)
          else
            return false if node.text? && Dom.char_count(node.content).positive?

            node = following(node, nodes, roots)
          end
        end
        false
      end

      def alone?(repeat)
        !repeat[REPEAT].split(" ", 2).first.end_with?(MORE)
      end

      def responsive_rule?(node)
        return false unless node.name == "hr"

        narrow = ->(element) { element["class"].to_s.split.any? { |name| name.match?(/\Ad-(?:sm|md|lg|xl|xxl)-none\z/) } }
        holder = node.parent
        holder, node = node, holder if narrow.call(node) && holder&.element? && holder["class"].to_s.split.include?("postbody")
        body = holder&.parent
        panel = body&.element? ? body.previous_element : nil
        holder&.element? && (holder.name == "hr" || holder.element_children.size == 1) && narrow.call(holder) &&
          body&.element? && body.name == "div" && body["class"].to_s.split.include?("postbody") &&
          Dom.key(body.element_children.first) == Dom.key(holder) && panel && panel.key?(MemberPanel::BOOTLIKE)
      end

      def cell?(repeat)
        Dom.ancestors_named(repeat, *CELLS).any?
      end

      def preceded?(repeat, line, roots)
        post = Set.new
        owner = owner_of(line)
        panel_owner = owner && owner_of(repeat)
        node = panel_owner && Dom.key(owner) == Dom.key(panel_owner) ? owner : line
        while node&.element?
          post << Dom.key(node)
          node = node.parent
        end
        node = repeat
        MAX_STEPS.times do
          if (previous = node.previous_sibling)
            node = previous
            next unless node.text? || node.element?
            return true if Dom.char_count(node.content).positive?
            return true if node.element? && (SHOWN.include?(node.name) || node.at_css(SHOWN_PARTS))
          else
            node = node.parent
            return false if node.nil? || !node.element? || post.include?(Dom.key(node)) || roots.key?(Dom.key(node))
          end
        end
        true
      end

      def owner_of(line)
        node = line.parent
        node = node.parent while node&.element? && !node.key?(OWNER)
        node if node&.element?
      end

      def rendered?(line, roots)
        node = line
        until roots.key?(Dom.key(node))
          parent = node.parent
          return false unless parent&.element?

          children = RENDERED[parent.name] || (definitions?(parent, roots) && RENDERED["dl"])
          return false if children && !children.include?(node.name)

          node = parent
        end
        true
      end

      def definitions?(node, roots)
        while node.name == "div" && !roots.key?(Dom.key(node))
          node = node.parent
          return false unless node&.element?
          return true if node.name == "dl"
        end
        false
      end

      def following(node, nodes, roots)
        until node.element? && (index = roots[Dom.key(node)])
          return node.next_sibling if node.next_sibling

          node = node.parent
          return if node.nil? || !node.element?
        end
        nodes[index + 1]
      end

      def post_subject?(node, repeat)
        return false unless node[SUBJECT] == "" || node[TITLE]

        key = Dom.key(node.parent)
        repeat.ancestors.none? { |ancestor| ancestor.element? && Dom.key(ancestor) == key }
      end

      def same_line?(repeat, line, urls)
        number, href = mark(repeat)
        own_number, own_href = mark(line)
        return false unless number == own_number && same_profile?(href, own_href, urls)

        name, date = parts(repeat)
        own_name, own_date = parts(line)
        return false if name.nil? || own_name.nil?

        name.sub(BY, "").strip.casecmp?(own_name) && (date.empty? || repeat.key?(MemberPanel::LOOSE) || date.casecmp?(own_date))
      end

      def mark(line)
        number, href = (line[LINE] || line[REPEAT]).split(" ", 2)
        [number.to_s.chomp(MORE), href]
      end

      def parts(line)
        strong = line.first_element_child
        return unless strong&.name == "strong"

        name = Dom.text(strong)
        [name, Dom.text(line).delete_prefix(name).sub(SEPARATOR, "")]
      end

      def same_profile?(href, other, urls)
        return true if href.nil? || other.nil? || href == other
        return same_address?(href, other) if href.start_with?(MemberPanel::IDENTITY) || other.start_with?(MemberPanel::IDENTITY)

        return false unless urls

        target = urls.target(href)
        other_target = urls.target(other)
        !target.nil? && target == other_target && target.match?(ABSOLUTE)
      end

      def same_address?(href, other)
        mine, others = [href, other].map do |value|
          addresses = value.start_with?(MemberPanel::IDENTITY) ? value.delete_prefix(MemberPanel::IDENTITY).split("\n") : [value]
          addresses.select { |address| address.match?(MemberPanel::MAILTO) }.map(&:downcase).uniq.sort
        end
        !mine.empty? && mine == others
      end
    end

    def initialize(body)
      @body = body
    end

    def call
      @authors = author_holders
      @titles = @body.css("h1")
      posts = dated_posts.filter_map { |node, date| attributed(node, date) }
      ads, posts = posts.partition { |post| post.author.nil? }
      return self unless dated_above?(posts)

      posts.each { |post| mark(post) }
      mark_member_panels(posts)
      ads.each { |ad| ad.node[REPLACED] = "" }
      self
    end

    # nodes: the selected content. A body selected on its own gets the line
    # inside it.
    def write(nodes)
      bodies = @body.css("[#{AUTHOR}]")
      return if bodies.empty?

      @body.css("[#{REPLACED}]").each do |node|
        node.css("[#{SUBJECT}]").each { |subject| node.add_previous_sibling(subject) }
        node.remove
      end
      selected = nodes.map { |node| Dom.key(node) }
      lines = bodies.map do |body|
        line = line(body[AUTHOR], body[DATE])
        selected.include?(Dom.key(body)) ? body.prepend_child(line) : body.add_previous_sibling(line)
        [line, body]
      end
      Dom.assign_keys(@body)
      lines.each { |line, body| line[LINE] = body[POST] if body[POST] }
    end

    private

    def quoted?(node)
      Dom.ancestors_named(node, "blockquote").any?
    end

    # Each post with the first date in it. A date wrapped in another is read
    # from the inner one, which holds the machine-readable date.
    def dated_posts
      dates = @body.css(DATES).reject { |node| quoted?(node) || node.at_css(DATES) || member_date?(node) }
      @holders = dates.flat_map { |date| date.ancestors.select(&:element?) }.map { |node| Dom.key(node) }.compact.to_set
      @kinds = {}
      posts = dates.each_with_object({}) do |date, found|
        post = post_of(date)
        found[Dom.key(post)] ||= [post, date] if post
      end
      posts = posts.values
      opening = opening_post(dates, posts)
      opening ? [opening] + posts : posts
    end

    # The opening post may stand apart from the replies (Rick Steves:
    # article.topic before section#replies, Vanilla), so it repeats nothing.
    # Keys follow document order.
    def opening_post(dates, posts)
      return if posts.empty?

      first = Dom.key(posts.first[0]).to_i
      replies = posts.flat_map { |post, _| [post] + post.ancestors.select(&:element?) }.map { |node| Dom.key(node) }.to_set
      dates.take_while { |date| Dom.key(date).to_i < first }.each do |date|
        post = opening_of(date, replies)
        return [post, date] if post
      end
      nil
    end

    # The lowest ancestor of the date that names an author and is followed
    # by the replies.
    def opening_of(date, replies)
      date.ancestors.each do |ancestor|
        return if !ancestor.element? || replies.include?(Dom.key(ancestor))

        following = ancestor.next_element
        return ancestor if following && replies.include?(Dom.key(following)) && @authors.include?(Dom.key(ancestor))
      end
      nil
    end

    # Posts repeat: a date's post is its lowest ancestor that has a sibling of
    # the same kind holding a date too, and that names an author.
    def post_of(date)
      date.ancestors.each do |ancestor|
        return if !ancestor.element? || ancestor.name == "body"
        return ancestor if repeated?(ancestor) && @authors.include?(Dom.key(ancestor))
      end
      nil
    end

    # "Joined <time>": the label right before the date, or before the
    # element that holds only the date (<dt>Joined</dt><dd><time></dd>).
    def member_date?(date)
      text = Dom.text(date)
      node = date
      node = node.parent while node.parent.element? && Dom.text(node.parent) == text
      label_before(node).match?(MEMBER_DATE)
    end

    def label_before(node)
      label = +""
      sibling = node.previous_sibling
      while sibling && label.length < MAX_LABELS
        label.prepend(sibling.content)
        sibling = sibling.previous_sibling
      end
      Dom.squish(label)
    end

    # The node holds a date, so it repeats when its parent has another child
    # of its kind that holds one. Counted once per parent: every date in a
    # long thread climbs through the same list of posts.
    def repeated?(node)
      kinds = @kinds[Dom.key(node.parent)] ||= dated_kinds(node.parent)
      kinds.fetch(kind(node), 0) > 1
    end

    def dated_kinds(parent)
      parent.element_children.select { |child| @holders.include?(Dom.key(child)) }.map { |child| kind(child) }.tally
    end

    # The first class, so an opening post marked "b-post--first" still
    # matches the replies' "b-post".
    def kind(node)
      node["class"].to_s.split.first || node.name
    end

    # Keys of the elements that are or hold an author, found in one pass
    # rather than by searching each ancestor on every climb.
    def author_holders
      authors = @body.css("[itemprop~=author], [rel~=author], [class]").select { |node| author?(node) }
      authors.each_with_object(Set.new) do |author, keys|
        ([author] + author.ancestors.to_a).each { |node| break unless node.element? && keys.add?(Dom.key(node)) }
      end
    end

    def author?(node)
      node["itemprop"].to_s.split.include?("author") || node["rel"].to_s.split.include?("author") ||
        Dom.signature(node).match?(AUTHOR_CLASS)
    end

    def attributed(node, date)
      authors = authors_before(node, date)
      return Post.new(node, date) if ad?(authors.first)

      author = authors.find { |candidate| name(candidate) }
      placement = author && placement(date, node)
      Post.new(node, date, author, placement) if placement
    end

    # An ad slot dressed as a post (Invision) is "posted" by "Advertisement":
    # it goes with the headers the lines replace.
    def ad?(author)
      !author.nil? && Dom.text(author).match?(AD)
    end

    # Threads date each post above its body. Q&A sites, and some forum
    # themes, sign it below, where the line would read as the next post's.
    def dated_above?(posts)
      posts.count { |post| text_before(post.date, post.node) * 2 < Dom.text(post.node).length } * 2 > posts.size
    end

    def text_before(date, post)
      node = date
      length = 0
      until Dom.key(node) == Dom.key(post)
        length += preceding_text(node)
        node = node.parent
      end
      length
    end

    def mark(post)
      body = post.placement.body
      body[AUTHOR] = name(post.author)
      shown = date_text(post.date)
      body[DATE] = shown if shown
      subjects = subjects(post, body)
      subjects.each { |subject| subject[SUBJECT] = in_quote?(subject, post.node) ? QUOTED_SUBJECT : "" }
      replaced(post, subjects).each { |node| node[REPLACED] = "" }
    end

    # A heading in the header that holds neither the name nor the date is
    # the post's subject ("Re: The north bridge is closed"); it stays when
    # the header goes, unless it repeats the thread's title, as the opening
    # post's does on vBulletin 5. In a member panel it is the member's rank
    # (XenForo's message-userTitle).
    def subjects(post, body)
      post.node.css(HEADINGS).reject do |heading|
        @authors.include?(Dom.key(heading)) || inside?(post.date, heading) || inside?(heading, body) ||
          quoted?(heading) || repeated_title?(heading) ||
          heading.ancestors.any? { |ancestor| ancestor.element? && MemberPanel.panel?(ancestor) }
      end
    end

    def in_quote?(heading, post_node)
      stop = Dom.key(post_node)
      heading.ancestors.each do |ancestor|
        break if !ancestor.element? || Dom.key(ancestor) == stop
        return true if quote?(ancestor)
      end
      false
    end

    def repeated_title?(heading)
      return false unless title?(heading)

      heading[TITLE] = ""
      true
    end

    def title?(heading)
      text = Dom.text(heading)
      @titles.any? { |title| Dom.key(title) != Dom.key(heading) && Dom.text(title) == text }
    end

    # The line stands in for the header it was read from: the date line, the
    # panel around the name, and copies of the date above the body.
    def replaced(post, subjects)
      placement = post.placement
      header = placement.header if repeats?(placement, post.author, post.date, subjects)
      [header, author_panel(post.author, post.date, placement.body, subjects), *copies(post.node, post.date, placement.body)].compact
    end

    # The member panel beside a post (XenForo's message-user) names the
    # poster again; each is marked with the post it stands beside.
    def mark_member_panels(posts)
      panels = @body.css(PANEL_CANDIDATES).select { |node| MemberPanel.panel?(node) }
      return if panels.empty?

      bodies = posts.group_by { |post| Dom.key(post.node) }.transform_values { |group| group.map { |post| post.placement.body } }
      panels.each { |panel| panel[OWN] = "" if own_panel?(panel, bodies) }
      panel_keys = panels.map { |panel| Dom.key(panel) }.to_set
      posts = posts.reject { |post| in_panel?(post, panel_keys) }
      numbers = {}
      accounts = {}
      names = {}
      posts.each_with_index do |post, index|
        post.placement.body[POST] = [index, href(post.author)].compact.join(" ")
        post.node[OWNER] = ""
        numbers[Dom.key(post.node)] = index.to_s
        accounts[index.to_s] = account(post.author)
        names[index.to_s] = post.placement.body[AUTHOR]
      end
      rows = rows(posts, numbers)
      kinds = posts.flat_map { |post| post_kinds(post.node) }.to_set
      taken = taken(posts)
      owners = {}
      column_keys = {}
      columns = {}
      holds = {}
      described = described_ids
      panels.each do |panel|
        number = panel_number(panel, numbers, rows, kinds, owners, taken, column_keys, columns, holds)
        post = number&.chomp(MORE)
        named = number && MemberPanel.named(panel)
        number = nil if number && (other_name?(named, names[post]) || other_account?(panel, named, accounts[post]) || described?(panel, described))
        panel[PANEL] = number || ""
      end
    end

    def own_panel?(panel, bodies)
      return false if !panel.key?("class") || quoted?(panel)

      panel_key = Dom.key(panel)
      path = []
      node = panel.parent
      while node&.element?
        path << node
        node = node.parent
      end
      keys = path.map { |ancestor| Dom.key(ancestor) }.to_set << panel_key
      path.any? do |ancestor|
        key = Dom.key(ancestor)
        bodies.fetch(key, []).any? { |body| !keys.include?(Dom.key(body)) && !below?(body, panel_key, key) }
      end
    end

    def below?(node, inner, outer)
      until node.nil? || !node.element? || Dom.key(node) == outer
        return true if Dom.key(node) == inner

        node = node.parent
      end
      false
    end

    def other_name?(named, name)
      return true if name.nil?

      text, = named
      text.nil? || !Dom.squish(Dom.squish(text).sub(BY, "")).casecmp?(Dom.squish(name))
    end

    def account(author)
      holder = author.key?(ACCOUNT) ? author : author.at_css("[#{ACCOUNT}]")
      holder && holder[ACCOUNT]
    end

    def other_account?(panel, named, account)
      return false unless account

      _, source = named
      named = source && name_account(source, panel)
      return named[ACCOUNT] != account if named

      ids = panel.css("[#{ACCOUNT}]").map { |node| node[ACCOUNT] }
      ids << panel[ACCOUNT] if panel.key?(ACCOUNT)
      !ids.empty? && !ids.include?(account)
    end

    def name_account(source, panel)
      return source if source.key?(ACCOUNT)

      inner = source.at_css("[#{ACCOUNT}]")
      return inner if inner

      key = Dom.key(panel)
      node = source.parent
      while node&.element? && Dom.key(node) != key
        return node if node.key?(ACCOUNT)

        node = node.parent
      end
      panel if panel.key?(ACCOUNT)
    end

    def described_ids
      @body.css("[aria-describedby], [aria-labelledby]").each_with_object(Set.new) do |node, ids|
        "#{node['aria-describedby']} #{node['aria-labelledby']}".split.each { |id| ids << id }
      end
    end

    def described?(panel, described)
      return false if described.empty?

      described.include?(panel["id"]) || panel.css("[id]").any? { |node| described.include?(node["id"]) }
    end

    def panel_number(panel, numbers, rows, kinds, owners, taken, column_keys, columns, holds)
      return if quote?(panel)

      number = owner(panel, numbers, rows, kinds, owners)
      return unless number

      column = column(panel, taken, column_keys, columns)
      return number if Dom.key(column) == Dom.key(panel)

      held = (holds[Dom.key(column)] ||= column_of(column))
      return if held.quotes.any? { |quote| !inside?(quote, panel) }

      alone_in?(panel, held) ? number : "#{number}#{MORE}"
    end

    Column = Struct.new(:chars, :shown, :parts, :quotes)

    def quote?(node)
      QUOTE_TAGS.include?(node.name) || node["role"].to_s.split.include?("blockquote") || Dom.signature(node).match?(QUOTE)
    end

    def taken(posts)
      posts.each_with_object(Set.new) do |post, keys|
        [post.date, post.placement.body].each do |node|
          node = node.parent while node&.element? && keys.add?(Dom.key(node))
        end
      end
    end

    def column(panel, taken, column_keys, columns)
      passed = []
      node = panel
      until (key = column_keys[Dom.key(node)])
        passed << Dom.key(node)
        parent = node.parent
        if parent.nil? || !parent.element? || taken.include?(Dom.key(parent))
          key = Dom.key(node)
          columns[key] = node
          break
        end
        node = parent
      end
      passed.each { |passed_key| column_keys[passed_key] = key }
      columns[key]
    end

    def column_of(node)
      quotes = node.css(QUOTE_PARTS).select { |candidate| quote?(candidate) }
      Column.new(Dom.char_count(node.content), shown(node), node.css(REPLY_PARTS).size, quotes)
    end

    def shown(node)
      node.css(SHOWN_PARTS).size + (SHOWN.include?(node.name) ? 1 : 0)
    end

    def alone_in?(panel, column)
      Dom.char_count(panel.content) == column.chars && shown(panel) == column.shown &&
        panel.css(REPLY_PARTS).size == column.parts
    end

    def in_panel?(post, panel_keys)
      node = post.placement.body
      until Dom.key(node) == Dom.key(post.node)
        return true if panel_keys.include?(Dom.key(node))

        node = node.parent
      end
      panel_keys.include?(Dom.key(node))
    end

    def rows(posts, numbers)
      posts.each_with_object({}) do |post, rows|
        post.node.ancestors.each do |node|
          break unless node.element?

          key = Dom.key(node)
          break if rows.key?(key) && rows[key].nil?

          rows[key] = rows.key?(key) ? nil : numbers[Dom.key(post.node)]
        end
      end
    end

    def owner(panel, numbers, rows, kinds, owners)
      passed = []
      found = [nil, false, false]
      node = panel.parent
      while node&.element?
        key = Dom.key(node)
        if owners.key?(key)
          found = owners[key]
          break
        end
        if numbers.key?(key) || rows.key?(key)
          found = [numbers[key] || rows[key], numbers.key?(key), false]
          owners[key] = found
          break
        end
        if quote?(node)
          found = [nil, false, false]
          owners[key] = found
          break
        end

        passed << [key, post_kind?(node, kinds)]
        node = node.parent
      end
      number, in_post, reply = found
      passed.reverse_each do |key, kind|
        reply ||= kind
        owners[key] = [number, in_post, reply]
      end
      number unless in_post && reply
    end

    def post_kinds(node)
      kinds = node["class"].to_s.split.map { |token| [node.name, token] }
      stem = id_stem(node)
      stem ? kinds << [node.name, stem] : kinds
    end

    def post_kind?(node, kinds)
      return true if node["class"].to_s.split.any? { |token| kinds.include?([node.name, token]) }

      stem = id_stem(node)
      !stem.nil? && kinds.include?([node.name, stem])
    end

    def id_stem(node)
      id = node["id"].to_s
      "##{id.gsub(/\d+/, '')}" if id.match?(/\d/)
    end

    def href(author)
      source = name_source(author) || author
      link = source if source.name == "a" && source.key?("href")
      link ||= Dom.ancestors_named(source, "a").find { |node| node.key?("href") }
      link ||= source.css("a[href]").find { |candidate| !Dom.text(candidate).empty? }
      link && link["href"]
    end

    # The names before the date, nearest first: a thread's header reads
    # "name, date". Names in quotes belong to the quoted post.
    def authors_before(post, date)
      date_key = Dom.key(date)
      before = post.css("*").take_while { |node| Dom.key(node) != date_key }
      before.reverse.select { |node| author?(node) && !quoted?(node) }
    end

    def name(author)
      text = Dom.text(name_source(author) || author).sub(BY, "")
      text unless text.empty? || text.length > MAX_NAME || label?(text)
    end

    def name_source(author)
      source = author.at_css("[itemprop~=name]") if author["itemprop"].to_s.split.include?("author")
      source || author.css("a[href]").find { |link| !Dom.text(link).empty? }
    end

    # The Pruner would strip a label ("Loading", "Share") from the line,
    # leaving only its date.
    def label?(text)
      text.match?(Patterns::BOILERPLATE_TEXT)
    end

    # Climbs from the date to the first sibling that holds content: the
    # post's body. The ancestor before it is the post's header, and what the
    # climb passed over after the date ("#1", a share link) is its tail.
    def placement(date, post)
      node = date
      before = 0
      tail = []
      until Dom.key(node) == Dom.key(post)
        before += preceding_text(node)
        return if before > MAX_HEADER

        body = following_body(node, tail)
        return Placement.new(node, body, tail) if body

        node = node.parent
      end
      nil
    end

    def preceding_text(node)
      length = 0
      sibling = node.previous_sibling
      while sibling
        length += Dom.text(sibling).length
        sibling = sibling.previous_sibling
      end
      length
    end

    def following_body(node, tail)
      start = tail.size
      sibling = node.next_sibling
      while sibling
        return short_reply(tail, start) if sibling.element? && closing?(sibling)
        return sibling if sibling.element? && body?(sibling)

        tail << sibling
        sibling = sibling.next_sibling
      end
      nil
    end

    def closing?(node)
      node.name == "footer" || Dom.signature(node).match?(CLOSING)
    end

    # A reply too short to pass for a body ("Agreed.") is the first element
    # beside the signature or footer, before it, with words of its own.
    def short_reply(tail, start)
      index = (start...tail.size).find { |position| tail[position].element? && unlinked_text(tail[position]).match?(LETTER) }
      tail.slice!(index..).first if index
    end

    # A one-word reply ("Agreed.") is found by its class, before the footer
    # or signature after it.
    def body?(node)
      Dom.text(node).length >= MIN_BODY || Dom.signature(node).match?(BODY_CLASS) || prose?(node)
    end

    # Is or holds a paragraph, quote, code or table. Nokolexbor answers
    # matches? by searching the whole document, so the node itself is
    # checked by its name.
    def prose?(node)
      BODY_TAGS.include?(node.name) || node["itemprop"].to_s.split.any? { |prop| BODY_PROPS.include?(prop) } ||
        !node.at_css(BODY_PARTS).nil?
    end

    # The header goes when the line says all it said: besides the name, the
    # date and the subject, which stays, it holds a few labels, and after the
    # date only links and numbers ("#1"), not a short reply.
    def repeats?(placement, author, date, subjects)
      return false if placement.tail.any? { |node| unlinked_text(node).match?(LETTER) }

      header = placement.header
      labels = Dom.text(header).length - Dom.text(date).length
      labels -= Dom.text(author).length if inside?(author, header)
      labels -= subjects.sum { |subject| inside?(subject, header) ? Dom.text(subject).length : 0 }
      labels <= MAX_LABELS
    end

    # The highest ancestor of the name that holds neither the date nor the
    # body: its avatar, rank and post count, when that is all it holds
    # besides the post's subject.
    def author_panel(author, date, body, subjects)
      taken = (date.ancestors.to_a + [body] + body.ancestors.to_a).select(&:element?).map { |node| Dom.key(node) }.to_set
      return if taken.include?(Dom.key(author))

      panel = author
      panel = panel.parent until taken.include?(Dom.key(panel.parent))
      length = Dom.text(panel).length - subjects.sum { |subject| inside?(subject, panel) ? Dom.text(subject).length : 0 }
      panel if length <= MAX_PANEL && !prose?(panel)
    end

    def inside?(node, container)
      ([node] + node.ancestors.to_a).any? { |ancestor| Dom.key(ancestor) == Dom.key(container) }
    end

    def unlinked_text(node)
      return node.content if node.text?
      return "" if !node.element? || node.name == "a"

      node.children.map { |child| unlinked_text(child) }.join
    end

    # Some themes show the date again above the body ("April 2, 2024 1 yr"):
    # the outermost element around each copy that holds nothing else, short
    # of the body. A copy inside a phrase ("Posted April 2, 2024") stays, or
    # the phrase would lose its date, and so does one in a quote, one after
    # the body's first words, and one that is all the body holds: a reply
    # that is a date.
    def copies(post, date, body)
      stamp = date["datetime"] || date["content"]
      return [] if stamp.nil?

      stops = [Dom.key(post), Dom.key(body)]
      post.css(DATES).filter_map do |copy|
        next if Dom.key(copy) == Dom.key(date) || (copy["datetime"] || copy["content"]) != stamp || quoted?(copy)

        line = copy
        line = line.parent while !stops.include?(Dom.key(line.parent)) && Dom.text(line.parent) == Dom.text(copy)
        line if Dom.key(line) != Dom.key(copy) && above?(line, body)
      end
    end

    # Before the body, or first in it with more of the post after it. Keys
    # follow document order.
    def above?(line, body)
      return false if inside?(body, line)
      return Dom.key(line).to_i < Dom.key(body).to_i unless inside?(line, body)

      text_before(line, body).zero? && Dom.text(body).length > Dom.text(line).length
    end

    # The date as the page shows it when that is a full date. "1 yr" or
    # "10 hours ago" depends on when the page was saved, so the machine
    # readable date replaces it, without its time down to the millisecond.
    # Without one, the date the page shows ("Yesterday at 10:40") is all
    # there is, and the header the line replaces showed it.
    def date_text(date)
      shown = [Dom.text(date)] + date.element_children.map { |child| Dom.text(child) } + [Dom.squish(date["title"].to_s)]
      text = shown.find { |candidate| candidate.length <= MAX_DATE && candidate.match?(YEAR) }
      return text unless text.nil? || text.match?(ISO_DATE)

      (text || date["datetime"] || date["content"]).to_s[ISO_DATE] || (shown.first if shown.first.length.between?(1, MAX_DATE))
    end

    def line(name, date)
      document = @body.document
      line = document.create_element("p")
      strong = document.create_element("strong")
      strong.content = name
      line.add_child(strong)
      line.add_child(document.create_text_node(" · #{date}")) if date
      line
    end
  end
end
