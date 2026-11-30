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
    PROFILE_LABEL = /\A(?:(?:view|visit|open|see|show)\s+)?(?:(?:the|this|my|your|his|her|their|poster|author|member|user)(?:['’]s)?\s+)?(?:(?:member|user|poster|author|forum|public)\s+)?(?:profile|account)(?:\s+page)?\z/i.freeze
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
    ACCOUNTS = %w[data-user-id data-member-id data-author-id].freeze
    ACCOUNT = ACCOUNTS.map { |attribute| "[#{attribute}]" }.join(", ")
    TITLE = "data-nokodown-title"
    HEADINGS = "h1, h2, h3, h4, h5, h6"
    POST = "data-nokodown-post"
    DOUBT = "nokodown:doubt"
    INLINE_MARKS = %w[span b strong em i small a abbr].freeze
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
    NUMBERED_ROUTE = %r{(?:\A|/)(?:members?|users?|profile|u)/(?:[^/]*\.)?\d+(?:[-/.]|\z)}i.freeze
    MEMBER_ROUTE_NUMBER = %r{(?:\A|/)(?:members/(?:[^/]*\.(\d+)|(\d+))|(?:member|users?|profile|u)/(?:(\d+)|[^/]*\.(\d+)))(?=[-/.]|\z)}i.freeze
    BOARD_SCRIPT = /\A(?:index|default|main|home|portal|app|forums?|board|community|memberlist|members?|users?|userinfo|profile|viewprofile|
                      account|author|people|directory|viewtopic|viewforum|showthread|showpost|forumdisplay|topic|thread|ucp|usercp|private|pm|
                      posting|search|misc)\.(?:php\d?|aspx?|cgi|pl|jsp)\z/ix.freeze
    FILE_HREF = %r{(?:avatar\.php|/download/|\.(?:png|jpe?g|gif|webp|svg|bmp|avif|jxl|heic|heif|tiff?|ico)(?:[?#]|\z))}i.freeze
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
        return false unless node.name == "hr" && !themed?(node)

        narrow = ->(element) { element["class"].to_s.split.any? { |name| name.match?(/\Ad-(?:sm|md|lg|xl|xxl)-none\z/) } }
        holder = node.parent
        return true if header_rule?(holder)

        holder, node = node, holder if narrow.call(node) && holder&.element? && holder["class"].to_s.split.include?("postbody")
        body = holder&.parent
        panel = body&.element? ? body.previous_element : nil
        first = body&.element? ? body.element_children.first : nil
        first = first.next_element while first && first.name == "div" && first.element_children.empty? &&
                                          Dom.text(first).empty? && first["class"].to_s.split.include?("vr") &&
                                          first["class"].to_s.split.include?("d-none")
        holder&.element? && (holder.name == "hr" || holder.element_children.size == 1) && narrow.call(holder) && !themed?(holder) &&
          body&.element? && body.name == "div" && body["class"].to_s.split.include?("postbody") &&
          first && Dom.key(first) == Dom.key(holder) && panel && panel.key?(MemberPanel::BOOTLIKE)
      end

      def themed?(node)
        MemberPanel::THEME.any? { |name| node.key?(name) } ||
          node.attribute_nodes.any? { |attribute| attribute.name.start_with?("data-") && !attribute.name.start_with?("data-nokodown-") }
      end

      def header_rule?(holder)
        content = holder&.element? ? holder.parent : nil
        body = content&.element? ? content.parent : nil
        panel = body&.element? ? body.previous_element : nil
        rule = holder&.element? ? holder.first_element_child : nil
        holder&.element? && holder.name == "div" && holder["class"].to_s.split.include?("opacity-50") &&
          holder.element_children.size == 1 && Dom.text(holder).empty? && !themed?(holder) &&
          rule.name == "hr" && rule["class"].to_s.split.include?("m-0") &&
          content.name == "div" && content["id"].to_s.match?(/\Apost_content\d+\z/) &&
          Dom.key(content.element_children.first) == Dom.key(holder) &&
          body&.element? && body.name == "div" && body["class"].to_s.split.include?("postbody") &&
          panel && panel.key?(MemberPanel::BOOTLIKE)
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
        return false unless node[SUBJECT] == "" || node[TITLE] || bootlike_title?(node, repeat)
        return false if other_post_link?(node, repeat)

        key = Dom.key(node.parent)
        repeat.ancestors.none? { |ancestor| ancestor.element? && Dom.key(ancestor) == key }
      end

      def other_post_link?(node, repeat)
        links = node.name == "a" ? [node] : node.css("a[href^='#p']")
        targets = links.map { |link| link["href"].to_s }.grep(/\A#p\d+\z/)
        return false if targets.empty?

        post = repeat.ancestors.find { |ancestor| ancestor.element? && ancestor["id"].to_s.match?(/\Ap\d+\z/) }
        post.nil? || targets.any? { |target| target != "##{post['id']}" }
      end

      def bootlike_title?(node, repeat)
        return false unless repeat.key?(MemberPanel::BOOTLIKE) && node.name == "a" && node["class"].to_s.split == ["post-title"] && !themed?(node)

        post = repeat.ancestors.find { |ancestor| ancestor.element? && ancestor["id"].to_s.match?(/\Ap\d+\z/) }
        !post.nil? && node["href"].to_s == "##{post["id"]}"
      end

      def same_line?(repeat, line, urls)
        number, href = mark(repeat)
        own_number, own_href = mark(line)
        return false unless number == own_number && same_profile?(href, own_href, urls)

        name, date = parts(repeat)
        own_name, own_date = parts(line)
        return false if name.nil? || own_name.nil?

        name.sub(BY, "").strip.casecmp?(own_name) &&
          (date.empty? || (repeat.key?(MemberPanel::LOOSE) && ["dl", MemberPanel::SOURCE].include?(repeat[MemberPanel::LOOSE])) ||
           date.casecmp?(own_date))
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

    def initialize(body, urls = nil)
      @body = body
      @urls = urls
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

      @other_post = {}
      @post_marks = {}

      bodies = posts.group_by { |post| Dom.key(post.node) }.transform_values { |group| group.map { |post| post.placement.body } }
      panels.each { |panel| panel[OWN] = "" if own_panel?(panel, bodies) }
      panel_keys = panels.map { |panel| Dom.key(panel) }.to_set
      posts = posts.reject { |post| in_panel?(post, panel_keys) }
      numbers = {}
      accounts = {}
      hrefs = {}
      authors = {}
      names = {}
      nodes = {}
      posts.each_with_index do |post, index|
        hrefs[index.to_s] = href(post.author)
        authors[index.to_s] = post.author
        nodes[index.to_s] = post.node
        post.placement.body[POST] = [index, hrefs[index.to_s]].compact.join(" ")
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
        number = nil if number && (other_name?(named, names[post]) || other_account?(panel, named, accounts[post]) ||
                                   other_kind?(panel, named, accounts[post], hrefs[post], authors[post]) || described?(panel, described) ||
                                   other_post_inside?(panel, nodes[post]))
        panel[PANEL] = number || ""
      end
    end

    def other_post_inside?(panel, node = nil)
      post = panel.ancestors.find { |ancestor| ancestor.element? && ancestor["id"].to_s.match?(/\Ap\d+\z/) }
      post ||= node
      return false unless post

      key = Dom.key(post)
      memo = (@other_post ||= {})
      linked = memo.key?(key) ? memo[key] : (memo[key] = other_post_linked?(post))
      return true if linked

      marks = @post_marks[key] ||= post.css("[id^='p']").select { |inner| bookmark?(inner, post) }
      marks.any? { |inner| !Dom.ancestors_named(panel, inner.name).include?(inner) && !Dom.ancestors_named(inner, panel.name).include?(panel) }
    end

    def other_post_linked?(post)
      linked = post.css("a[href*='#']").any? do |link|
        target = unreserved(link["href"])[/#(p\d+)\z/, 1]
        !target.nil? && target != post["id"] &&
          (link["id"] == target || link.ancestors.any? { |ancestor| ancestor.element? && ancestor["id"] == target })
      end
      number = post["id"].to_s[/\d+/].to_s
      fragments = nil
      by_post = nil
      strict = nil
      bookmarked = nil
      linked ||= post.css("[id^='p'], [id^='P'], a[name^='p'], a[name^='P']").any? do |mark|
        owns = [mark["id"], mark["name"]].map { |value| value.to_s[/\Ap(?:ost|id)?[-_]?(\d+)\z/i, 1] }.compact.uniq
        next false if owns.empty?

        backlinks = []
        links = if mark.name == "a" && mark.key?("href")
                  [mark]
                elsif mark.name == "a" && mark.element_children.empty? && Dom.text(mark).empty?
                  fragments ||= post.css("a[href*='#']").group_by { |link| unreserved(link["href"])[/#([^#]*)\z/, 1].to_s.sub(TEXT_DIRECTIVE, "") }
                  found = [mark["id"], mark["name"]].compact.uniq.flat_map { |name| fragments.fetch(name, []) }
                  bookmarked ||= bookmarks_by_number(post)
                  if found.empty?
                    by_post ||= post.css("a[href]").each_with_object({}) do |link, map|
                      post_numbers(link).each { |found| (map[found] ||= []) << link }
                    end
                    owns.flat_map { |own| by_post.fetch(own.to_i, []) + bookmarked.fetch(own.to_i, []) }.uniq
                  else
                    backlinks = found
                    by_post ||= post.css("a[href]").each_with_object({}) do |link, map|
                      post_numbers(link).each { |found| (map[found] ||= []) << link }
                    end
                    away = owns.flat_map { |own| by_post.fetch(own.to_i, []) }.select do |link|
                      href = link["href"].to_s
                      other_host?(href) || foreign_board?(href) || parent_script?(href)
                    end
                    (found + owns.flat_map { |own| bookmarked.fetch(own.to_i, []) } + away).uniq
                  end
                else
                  found = mark.css("a[href]")
                  shown = found.reject do |candidate|
                    Dom.text(candidate).empty? && candidate.at_css("img, svg").nil? && candidate["aria-label"].to_s.strip.empty? && candidate["title"].to_s.strip.empty? &&
                      !candidate.key?(MemberPanel::LABEL) && !candidate["rel"].to_s.downcase.split.include?("bookmark")
                  end
                  shown.empty? ? found : shown
                end
        bookmarks = links.select { |link| link["rel"].to_s.downcase.split.include?("bookmark") }
        next false unless !links.empty? &&
                          (links.first == mark || Dom.text(mark).length <= links.sum { |link| Dom.text(link).length } + 40 ||
                           mark.at_css("p, div, blockquote, ul, ol, dl, table, pre, section, article, h1, h2, h3, h4, h5, h6").nil? ||
                           (!bookmarks.empty? && owns.any? { |own| bookmarks.any? { |link| carries?(link, [own]) } }))

        owns.any? do |own|
          if own == number
            carrying = links.select { |link| carries?(link, [own]) }
            away = carrying.select { |link| foreign_board?(link["href"].to_s) || parent_script?(link["href"].to_s) }
            !away.empty? && (away.any? { |link| other_host?(link["href"].to_s) } ||
                             (carrying - away - backlinks).none? { |link| post_numbers(link, true).include?(own.to_i) })
          else
            (links.first == mark && unreserved(mark["href"]).match?(/#p(?:ost|id)?[-_]?\d+\z/i)) || links.any? { |link| carries?(link, [own]) }
          end
        end
      end
      unless linked || number.empty?
        bookmarked ||= bookmarks_by_number(post)
        away = bookmarked.fetch(number.to_i, []).select { |link| foreign_board?(link["href"].to_s) || parent_script?(link["href"].to_s) }
        unless away.empty?
          strict ||= post.css("a[href]").each_with_object({}) do |link, map|
            post_numbers(link, true).each { |found| (map[found] ||= []) << link }
          end
          linked = away.any? { |link| other_host?(link["href"].to_s) } ||
                   strict.fetch(number.to_i, []).none? { |link| !foreign_board?(link["href"].to_s) && !parent_script?(link["href"].to_s) }
        end
      end
      unless linked
        bookmarked ||= bookmarks_by_number(post)
        elsewhere = Hash.new { |memo, href| memo[href] = foreign_board?(href) || parent_script?(href) }
        local = {}
        linked = bookmarked.values.flatten.uniq.any? do |link|
          href = link["href"].to_s
          numbers = post_numbers(link, :php)
          numbers = post_numbers(link) if numbers.empty?
          numbers = directive_numbers(href).then { |found| found.size > 1 ? found - [number.to_i] : found } if numbers.empty?
          numbers = carried_numbers(link) if numbers.empty?
          next false if numbers.empty? || numbers.include?(number.to_i) || !elsewhere[href]

          strict ||= post.css("a[href]").each_with_object({}) do |each, map|
            post_numbers(each, true).each { |found| (map[found] ||= []) << each }
          end
          other_host?(href) ||
            numbers.all? do |found|
              next !local[found] if local.key?(found)

              local[found] = strict.fetch(found, []).any? { |each| !elsewhere[each["href"].to_s] }
              !local[found]
            end
        end
      end
      linked
    end

    def bookmarks_by_number(post)
      post.css("a[href][rel]").each_with_object({}) do |link, map|
        next unless link["rel"].to_s.downcase.split.include?("bookmark")

        numbers = carried_numbers(link)
        numbers = directive_numbers(link["href"]) if numbers.empty?
        numbers.each { |found| (map[found] ||= []) << link }
      end
    end

    def parent_script?(href)
      target = @urls&.target(href).to_s
      page = @urls&.target("?").to_s
      site = page[%r{\A[a-z][a-z0-9+.-]*://[^/?#]*}i]
      return false unless site && target.downcase.start_with?(site.downcase)

      path = target[site.length..][/\A[^?#]*/].to_s
      here = page[site.length..][/\A[^?#]*/].to_s
      file = path[%r{[^/]*\z}]
      own = here[%r{[^/]*\z}]
      folder = path[0, path.length - file.length]
      file.match?(/\.[a-z][a-z0-9]*\z/i) && own.match?(/\.[a-z][a-z0-9]*\z/i) &&
        folder.length < here.length - own.length && here.start_with?(folder)
    end

    def carries?(link, owns)
      numbers = carried_numbers(link)
      owns.any? { |own| numbers.include?(own.to_i) }
    end

    STRICT_POST = %r{(?:(?:\A|[^a-z])(?:p|pid|posts?)|post_?id)[=/_-]?(\d+)(?!\d)}i.freeze
    LOOSE_POST = %r{(?:(?:\A|[^a-z])(?:p|pid|posts?|msg|comment|reply)|post_?id)[=/_-]?(\d+)(?!\d)}i.freeze
    TOPIC_ROUTE = %r{(?:\A|/)(?:t/(?:[^/]+/)?\d+|d/\d+(?:-[^/]*)?|n/[^/]+/\d+(?:/context)?|raw/\d+|posts/by_number/\d+)/(\d+)(?:\.(?:md|json|rss|html))?/?\z}i.freeze
    TEXT_DIRECTIVE = /:~:.*\z/m.freeze
    def post_numbers(link, strict = false)
      pattern = strict ? STRICT_POST : LOOSE_POST
      base, _, fragment = unreserved(link["href"]).partition("#")
      fragment = fragment.sub(TEXT_DIRECTIVE, "")
      path, _, query = base.partition("?")
      route = path.match(TOPIC_ROUTE)
      found = (route ? path[0, route.begin(0)] : path).scan(pattern).flatten + fragment.scan(pattern).flatten
      found << route[1] if route && !strict
      last = {}
      if strict
        query.split(/[&;]/).zip(php_params(query)).each do |param, (name, array, value)|
          next unless name&.match?(/\A(?:p|pid|posts?|post_?id)\z/)

          written, equals, raw = param.partition("=")
          cast = php_int(raw) unless array || equals.empty?
          last[name] = if strict == :php
                         (cast.to_s if cast.is_a?(Integer) && cast.positive?)
                       elsif written == name && (digits = raw[/\A\d+/]) && cast == digits.to_i
                         digits
                       end
        end
      end
      query.split(/[&;]/).each do |param|
        name, equals, value = param.partition("=")
        if strict
          found.concat(name.scan(pattern).flatten) if equals.empty?
        else
          found.concat((name + equals + value[/\A\d*/].to_s).scan(pattern).flatten)
          found << value[/\A\d+\.msg(\d+)/i, 1] if name.casecmp?("topic")
        end
      end
      found.concat(last.values)
      found = found.compact.map(&:to_i).uniq
      comment = fragment[/\Acomment[-_]?(\d+)\z/i, 1]&.to_i if strict
      return [comment] if comment && strict == :php
      return found if comment.nil? || found.empty?

      found == [comment] ? found : []
    end

    def carried_numbers(link)
      base, mark, fragment = unreserved(link["href"]).partition("#")
      fragment = fragment.sub(TEXT_DIRECTIVE, "")
      (base.gsub(%r{(?:\A|[^a-z])page[=/-]?\d+}i, "") + mark + fragment).scan(/(?<!\d)\d+(?!\d)/).map(&:to_i).uniq
    end

    def foreign_board?(href)
      target = @urls&.target(href).to_s
      site = target[%r{\A(?:[a-z][a-z0-9+.-]*:)?//[^/?#]*}i]
      return false unless site

      page = @urls.target("./").to_s
      page_site = page[%r{\A[a-z][a-z0-9+.-]*://[^/?#]*}i]
      return true unless page_site && page_site.downcase == site.downcase

      path = target[site.length..][/\A[^?#]*/].to_s
      folder = path[%r{\A.*/}].to_s
      here = page[page_site.length..].to_s
      return false if here.start_with?(folder)

      script = @urls.target("?").to_s[page_site.length..].to_s[/\A[^?#]*/].to_s[%r{[^/]*\z}].match?(/\.[a-z][a-z0-9]*\z/i)
      !folder.start_with?(here) || script || path[folder.length..].to_s.match?(/\.[a-z][a-z0-9]*\z/i)
    end

    def other_host?(href)
      return false unless @urls

      site = @urls.target(href).to_s[%r{\A[a-z][a-z0-9+.-]*://[^/?#]*}i]
      page = @urls.target("?").to_s[%r{\A[a-z][a-z0-9+.-]*://[^/?#]*}i]
      !site.nil? && !page.nil? && !site.casecmp?(page)
    end

    def host(url)
      url.to_s[%r{\A[a-z][a-z0-9+.-]*://([^/?#]*)}i, 1]&.downcase
    end

    def installation_folder(href)
      target = @urls&.target(href) || href
      installation(target.to_s.sub(%r{\A(?:[a-z][a-z0-9+.-]*:)?//[^/?#]*}i, "")).to_s[/\A[^?#]*/].downcase
    end

    def installation_key(href)
      target = @urls&.target(href) || href
      installation(target.to_s.sub(%r{\A(?:[a-z][a-z0-9+.-]*:)?//[^/?#]*}i, "")).to_s
    end

    def outside_installation?(href)
      page = @urls&.target("?").to_s
      site = page[%r{\A[a-z][a-z0-9+.-]*://[^/?#]*}i]
      target = @urls&.target(href).to_s
      return false unless site && target.downcase.start_with?(site.downcase) && ["", "/", "?", "#"].include?(target[site.length].to_s)

      folder = installation_folder(href)
      return false if folder.empty?

      !"#{page[site.length..][/\A[^?#]*/]}/".downcase.start_with?("/#{folder}/")
    end

    def bookmark?(inner, post)
      inner["id"].match?(/\Ap\d+\z/) && inner["id"] != post["id"] && !inner.at_css("time") &&
        ((inner.name == "a" && inner.key?("href")) || !inner.at_css("a[href]").nil?)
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
      holder = account_of(author) ? author : author.at_css(ACCOUNT)
      holder ||= account_around(author)
      holder && accounts_of(holder).join(" ")
    end

    def account_around(author)
      text = Dom.text(author)
      node = author.parent
      while node&.element? && Dom.text(node) == text
        return node if account_of(node)

        node = node.parent
      end
      nil
    end

    def account_of(node)
      ACCOUNTS.each { |attribute| return node[attribute] if node.key?(attribute) }
      nil
    end

    def accounts_of(node)
      ACCOUNTS.filter_map { |attribute| node[attribute] if node.key?(attribute) }.uniq
    end

    def other_account?(panel, named, account)
      return false unless account

      _, source = named
      named = source && name_account(source, panel)
      return accounts_of(named) != [account] if named

      ids = panel.css(ACCOUNT).map { |node| account_of(node) }
      ids << account_of(panel) if account_of(panel)
      !ids.empty? && !ids.include?(account)
    end

    def other_kind?(panel, named, account, href, author)
      _, source = named
      return false if source.nil? || author.nil?
      return true if href == DOUBT
      return true if account && href && (number = member_number(href, true, true)) && account.split != [number]
      return true if account && href && href != DOUBT && !member_number(href, true) && other_number?(panel, account, named)
      return other_number?(panel, account, named) if account && href

      panel_account = name_account(source, panel)
      return !panel_account.nil? && MemberPanel.link_around(source, panel).nil? if href
      return false if account && panel_account
      return true if panel_account || MemberPanel.person_id(panel, source).is_a?(String)
      return false unless account || marked?(author)
      return true if MemberPanel.link_around(source, panel) || !MemberPanel.identity(panel.css("a[href]")).nil?
      return true if account && other_number?(panel, account, named)

      !MemberPanel.prosilver_panel?(panel) && !MemberPanel.bootlike_panel?(panel)
    end

    def other_number?(panel, account, named)
      text, source = named
      profile = MemberPanel.profile_href(panel, text, source)
      own = profile.is_a?(String) ? member_number(profile, true) : nil
      numbers = []
      board = []
      panel.css("a[href]").each do |link|
        numbers << "#" if unreserved(link["href"]).partition("#")[2].match?(/(?:\A|[?&;])(?:u|user|member|author)(?:_?(?:id|number|no))?=\d/i)
        number = member_number(link["href"], MemberPanel.author_rel?(link), true)
        next unless number

        numbers << number
        board << number unless MemberPanel.shows_address?(link)
      end
      if own
        avatar = panel.css("a[href]").find { |link| link["href"] == profile }
        file = avatar && (MemberPanel.avatar_link?(avatar) || member_number(profile, false).nil? || profile.match?(FILE_HREF))
        return true if avatar && !MemberPanel.author_rel?(avatar) && !(board - account.split - [own]).empty?
        return true if file && !MemberPanel.author_rel?(avatar) && !(board - account.split).empty?
        return true if routed?(profile) && !(board - account.split - [own]).empty?
        return true if activity?(profile) && !(board - account.split - [own]).empty?
        return true if profile.strip.start_with?("#")
        profile_host = host(@urls&.target(profile))
        profile_folder = installation_key(profile)
        beside = lambda do
          panel.css("a[href]").any? do |link|
            href = link["href"].to_s
            host(@urls&.target(href)) == profile_host && installation_key(href) != profile_folder &&
              ![nil, own].include?(member_number(href, MemberPanel.author_rel?(link), true))
          end
        end
        if foreign_board?(profile) || parent_script?(profile) || outside_installation?(profile) || beside.call
          known = host(@urls&.target("/"))
          local = panel.css("a[href]").select do |link|
            href = link["href"].to_s
            host(@urls&.target(href)) != profile_host || (known && !foreign_board?(href)) || installation_key(href) != profile_folder
          end
          return true unless (local.filter_map { |link| member_number(link["href"], MemberPanel.author_rel?(link), true) } - [own]).empty?
        end

        return !account.split.include?(own)
      end
      !numbers.empty? && (board.empty? || !(board - account.split).empty?)
    end

    def member_number(href, own, loose = false)
      query_only = href.to_s.strip.start_with?("?")
      href = @urls.target(href) if @urls && query_only
      value = unreserved(href)
      base, _, fragment = value.partition("#")
      path, mark, rest = base.partition("?")
      query = mark + rest
      route = rest[/\A[^&;=]*/] if rest.match?(%r{\A/?(?:members?|users?|profile|u)/}i)
      path += "/#{route}" if route
      pairs = query.scan(/(?:\A\?|[&;])((?:u|user|member|author)(?:_?(?:id|number|no))?)=(\d+)(?=[&;]|\z)/i)
      return loose ? "#" : nil if pairs.map(&:last).uniq.size > 1

      generic = pairs.find { |name, _| !name.match?(/[A-Z]/) }&.last
      shouted = pairs.first&.last unless generic
      number = member_route_number(href, own, loose, path, query, route, fragment, generic, query_only)
      if number.nil? && path.match?(%r{(?:\A|/)(?:memberlist|member|profile)\.php\z}i) &&
         (shouted || (path.match?(%r{(?:\A|/)memberlist\.php\z}i) && query.match?(/(?:\A\?|[&;])id=\d+(?:[&;]|\z)/i)))
        return loose ? "#" : nil
      end
      return number unless shouted
      return shouted if number.nil? || number == shouted

      loose ? "#" : nil
    end

    def member_route_number(href, own, loose, path, query, route, fragment, generic, query_only)
      profile_script = path.match?(%r{(?:\A|/)(?:memberlist|member|profile)\.php\z}i) ||
                       query.match?(/(?:\A\?|[&;])(?:action=profile|mode=viewprofile)(?:[&;]|\z)/i)
      if profile_script && !route
        casts = php_casts(query)
        doubt = casts.include?(:doubt) || casts.size > 1 || query.match?(/(?:\A\?|[&;])(?:u|user|member|author)(?:_?(?:id|number|no))?(?:\[|%5[bB])/) ||
                username_lookup?(query)
        return loose ? "#" : nil if doubt

        unless casts.empty? || path.match?(%r{(?:\A|/)memberlist\.php\z}i)
          tail = path.sub(%r{\A.*\.php(?=/|\z)}i, "")
          routes = tail.scan(MEMBER_ROUTE_NUMBER).flatten.compact |
                   tail.scan(%r{(?:\A|/)(?:members?|users?|profile|u)/(?:[^/]*\.)?(\d+)(?=[-/.]|\z)}i).flatten
          routes << path[%r{(?:\A|/)member\.php/(\d+)(?:[-/]|\z)}i, 1] << path[%r{(?:\A|/)user-(\d+)\.html?\z}i, 1]
          routes << query[/\A\?(\d+)(?:[-&;]|\z)/, 1] if path.match?(%r{(?:\A|/)member\.php\z}i)
          return loose ? "#" : nil if routes.compact.any? { |number| number.to_i != casts.first }
        end
        generic ||= casts.first&.to_s
        unless path.match?(%r{(?:\A|/)(?:memberlist|member|profile)\.php\z}i)
          routed = router_route(path, query, true)
          routed &&= routed == "#" ? [routed] : routed.scan(MEMBER_ROUTE_NUMBER).flatten.compact |
                                               routed.scan(%r{(?:\A|/)(?:members?|users?|profile|u)/(?:[^/]*\.)?(\d+)(?=[-/.]|\z)}i).flatten
          return loose ? "#" : nil if routed && generic && routed.any? { |number| number != generic }
        end
      end
      return generic if generic && profile_script && !route
      router = router_route(path, query, loose)
      return "#" if router == "#"

      path = "/#{router[router.rindex(%r{(?:\A|/)(?:members?|users?|profile|u)/(?:[^/]*\.)?\d+(?:[-/.]|\z)}i)..]}" if router
      path = "" if !router && router_route(path, query, true)
      unless router || path.empty?
        numbered = query_only && (generic || (own && query.match?(/(?:\A\?|[&;])id=\d+(?:[&;]|\z)/i))) &&
                   !path.match?(%r{(?:\A|/)(?:members?|users?|profile|u)/[^/]+/?\z}i)
        path = route ? "/#{route.sub(%r{\A/}, "")}" : (numbered ? "/#{path[%r{[^/]*\z}]}" : path)
      end
      (generic unless router || route) ||
        path.match(%r{(?:\A|/)(?:members/(?:[^/]*\.(\d+)|(\d+))|(?:member|users?|profile|u)/(?:(\d+)|[^/]*\.(\d+)))(?:[-/.]|\z)}i)&.captures&.compact&.first ||
        generic ||
        (path.match?(%r{(?:\A|/)member\.php\z}i) && query[/\A\?(\d+)(?:[-&;]|\z)/, 1]) ||
        path[%r{(?:\A|/)member\.php/(\d+)(?:[-/]|\z)}i, 1] ||
        path[%r{(?:\A|/)user-(\d+)\.html?\z}i, 1] ||
        (own && !path.match?(%r{(?:\A|/)memberlist\.php\z}i) && query[/(?:\A\?|[&;])id=(\d+)(?:[&;]|\z)/i, 1]) ||
        fragment[/\A(?:members?|users?)-?(\d+)\z/i, 1] ||
        fragment.match(%r{\A!?/(?:[^?]*/)?(?:members/(?:[^/?]*\.(\d+)|(\d+))|(?:member|users?|profile|u)/(?:(\d+)|[^/?]*\.(\d+)))(?:[-/?.]|\z)}i)&.captures&.compact&.first ||
        (member_number(@urls.target(href).partition("#").first, own, loose) if own && @urls && href.to_s.strip.start_with?("#"))
    end

    def php_params(query)
      decode = ->(text) { text.b.tr("+", " ").gsub(/%([0-9a-f]{2})/i) { Regexp.last_match(1).hex.chr } }
      query.sub(/\A\?/, "").split(/[&;]/).map do |param|
        name, equals, value = param.partition("=")
        name = decode.call(name).sub(/\A +/, "").sub(/\0.*/m, "")
        array = name.include?("[")
        name = name[/\A[^\[]*/].tr(" .", "__")
        [name, array, equals.empty? ? "" : decode.call(value)] unless name.empty?
      end
    end

    def username_lookup?(query)
      _, array, value = php_params(query).reverse.find { |name, _, _| name == "un" }
      !value.nil? && !array && !value.delete("\0").gsub(/\A[ \t\n\r\v]+|[ \t\n\r\v]+\z/, "").empty?
    end

    def php_casts(query)
      found = query.sub(/\A\?/, "").split(/[&;]/).zip(php_params(query)).filter_map do |param, (name, array, _)|
        next unless name&.match?(/\A(?:u|user|member|author)(?:_?(?:id|number|no))?\z/)
        next :doubt if array

        php_int(param.partition("=").last)
      end.uniq
      found.size > 1 && found.include?(:none) ? (found - [:none]) | [:doubt] : found - [:none]
    end

    def php_int(value)
      text = value.tr("+", " ").gsub(/%(2[0bB]|09|0[a-dA-D])/) { Regexp.last_match(1).hex.chr }
      cast = text.match(/\A[ \t\n\r\v\f]*([+-]?)(?:(\d+)(?:\.(\d*))?|\.(\d+))(?:[eE]([+-]?\d+))?/)
      return value[/\A(?:\+|%2[bB]|%20|%09|%0[a-dA-D])*(\d+)/, 1]&.to_i || :none unless cast

      sign, whole, fraction, decimals, exponent = cast.captures
      whole = whole.to_s
      digits = whole + (fraction || decimals).to_s
      lead = digits.index(/[1-9]/)
      return 0 if lead.nil?
      return :doubt if sign == "-"

      if fraction.nil? && decimals.nil? && exponent.nil?
        number = whole.to_i
      else
        power = whole.length - lead - 1 + exponent.to_i
        return :doubt if power > 18
        return 0 if power.negative?

        number = Float("0.#{digits[lead..]}e#{power + 1}").truncate
      end
      number < 2**63 ? number : :doubt
    end

    def router_route(path, query, loose = false)
      path = path.sub(%r{\A(?:[a-z][a-z0-9+.-]*:)?//[^/?#]*}i, "")
      segments = path.split("/").reject(&:empty?)
      search = segments.any? { |segment| segment.match?(/\A(?:search|find|results?|lookup|query)(?:\.|\z)/i) }
      front = segments.empty? || segments.last.casecmp?("index.php") || (path.end_with?("/") && !segments.last.include?("."))

      params = Hash.new { |hash, key| hash[key] = [] }
      query = query.gsub(/%5b/i, "[").gsub(/%5d/i, "]")
      query.sub(/\A\?/, "").split(/[&;]/).zip(php_params(query)).each do |param, (name, _, _)|
        next unless %w[rest_route routestring route q].include?(name)

        written, _, value = param.partition("=")
        params[name] << written[/(?:\[[^\]=&;]*\])*\z/] + value.sub(/(?:\?|%3f).*/im, "")
      end
      member_route = %r{(?:\A|/)(?:members?|users?|profile|u)/(?:[^/]*\.)?\d+(?:[-/.]|\z)}i
      routed = ->(value) { value.gsub(/%2f/i, "/").sub(/\A(?:\[[^\]]*\])+/, "").match?(member_route) }
      if params["rest_route"].any?(&routed)
        params = params.slice("rest_route")
      else
        params.delete("rest_route")
      end
      if params.values.flatten.any? { |value| value.start_with?("[") } && params.values.flatten.any?(&routed)
        return loose ? "#" : nil
      end
      found = params.filter_map do |name, values|
        next if values.none?(&routed)
        return loose ? "#" : nil if values.uniq.size > 1 || values.any? { |value| value.start_with?("[") }

        routes = values.filter_map do |value|
          next if name == "q" && value.match?(%r{\A/?search(?:/|%2f|\z)}i)
          next if !loose && (search || (name == "q" && (!front || value.match?(/%2f/i))))

          value = value.gsub(/%2f/i, "/")
          value if value.match?(%r{\A/?(?:[^/]+/)*(?:members?|users?|profile|u)/(?:[^/]*\.)?\d+(?:[-/.]|\z)}i)
        end
        next if routes.empty?
        return loose ? "#" : nil unless routes.uniq.size == 1

        routes.first
      end
      return found.first if found.uniq.size <= 1

      loose ? "#" : nil
    end

    def routed?(href)
      path, mark, rest = unreserved(href).partition("#").first.partition("?")
      !router_route(path, mark + rest, true).nil?
    end

    def activity?(href)
      href = @urls.target(href) if @urls && href.to_s.strip.start_with?("?")
      path, _, query = unreserved(href).partition("#").first.partition("?")
      path = path.sub(%r{\A(?:[a-z][a-z0-9+.-]*:)?//[^/?#]*}i, "")
      rest = path[%r{(?:\A|/)(?:members?|users?|profile|u)/(?:[^/]*\.)?\d+(?:[-.][^/]*)?(/.*)?\z}i, 1]
      return false unless rest || path.match?(%r{(?:\A|/)(?:members?|users?|profile|u)/(?:[^/]*\.)?\d+(?:[-.][^/]*)?/?\z}i)

      !rest.to_s.delete("/").empty? || !query.empty?
    end

    def directive_numbers(href)
      directive = href.to_s[/:~:.*\z/m].to_s
      return [] if directive.empty?

      words = directive.gsub(/%([0-9a-f]{2})/i) { Regexp.last_match(1).hex.chr }.force_encoding(Encoding::UTF_8).scrub("")
      Dom.squish(words).tr(" ", "-").scan(LOOSE_POST).flatten.map(&:to_i).uniq
    end

    def unreserved(href)
      href.to_s.strip.gsub(/%([2-7][0-9a-f])/i) do
        escape = Regexp.last_match(0)
        char = Regexp.last_match(1).hex.chr
        char.match?(/[A-Za-z0-9\-._~]/) ? char : escape
      end
    end

    def marked?(author)
      text = Dom.text(author)
      node = author
      while node&.element? && (Dom.text(node).length <= text.length + 40 || (INLINE_MARKS.include?(node.name) && node.css("p, time").empty?))
        props = "#{node['itemprop']} #{node['property']} #{node['rel']}".split.map { |prop| prop.sub(%r{\A.*[:/#]}, "").downcase }
        return true if props.any? { |prop| %w[author creator].include?(prop) }

        node = node.parent
      end
      false
    end

    def name_account(source, panel)
      return source if account_of(source)

      inner = source.at_css(ACCOUNT)
      return inner if inner

      key = Dom.key(panel)
      node = source.parent
      while node&.element? && Dom.key(node) != key
        return node if account_of(node)

        node = node.parent
      end
      panel if account_of(panel)
    end

    def described_ids
      @body.css("[aria-describedby], [aria-labelledby], [aria-details]").each_with_object(Set.new) do |node, ids|
        "#{node['aria-describedby']} #{node['aria-labelledby']} #{node['aria-details']}".split.each { |id| ids << id }
      end
    end

    def described?(panel, described)
      return false if described.empty?

      return true if described.include?(panel["id"]) || panel.css("[id]").any? { |node| described.include?(node["id"]) }

      text = Dom.text(panel)
      node = panel.parent
      while node&.element? && Dom.text(node) == text
        return true if described.include?(node["id"])

        node = node.parent
      end
      false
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
      return DOUBT if link && (mine = account(author)) && other_account_link?(source, link, mine.split)
      unless link
        own = Dom.text(source)
        cites = ([source] + Dom.ancestors_named(source, "cite")).select { |node| node.name == "cite" }
        around = cites.select { |node| Dom.text(node) == own }.map { |node| Dom.key(node) }
        wide = cites.map { |node| Dom.key(node) } - around
        region = name_region(source)
        authors = region.css("a[href][rel]").select { |candidate| MemberPanel.author_rel?(candidate) }
        return DOUBT if authors.any? { |candidate| Dom.ancestors_named(candidate, "cite").any? { |node| wide.include?(Dom.key(node)) } }
        if (mine = account(author))
          mine = mine.split
          return DOUBT if authors.any? { |candidate| foreign_account?(candidate, name_region(source), mine) }
        end

        labelled = lambda do |node|
          Dom.text(node).empty? && ([node] + node.css("a[href], img, svg")).any? do |item|
            next true if item[MemberPanel::ALT].to_s.split("\n").any? { |alt| alt != own }

            marks = item[MemberPanel::LABEL].to_s.split("\n")
            others = (marks + %w[aria-label aria-description title].map { |key| item[key].to_s.strip }).reject { |label| label.empty? || label == own }
            next false if marks.include?(own) && others.all? { |label| label.match?(PROFILE_LABEL) }

            %w[aria-label aria-description title].any? { |key| !(label = item[key].to_s.strip).empty? && label != own } ||
              marks.any? { |label| label != own }
          end
        end
        return DOUBT if authors.any? { |candidate| Dom.ancestors_named(candidate, "cite").any? { |node| !around.include?(Dom.key(node)) && labelled.call(node) } }

        cited, beside = authors.partition { |candidate| Dom.ancestors_named(candidate, "cite").any? { |node| !around.include?(Dom.key(node)) && !Dom.text(node).empty? } }
                               .map { |links| links.map { |candidate| candidate["href"] } }
        unless beside.empty?
          keys = beside.map { |value| profile_key(value) }.uniq
          return DOUBT unless (cited.map { |value| profile_key(value) } - keys).empty?

          person = person_scope(source, region)
          return (keys.size == 1 ? beside.first : DOUBT) if person.nil?
          return person if person != DOUBT && keys == [profile_key(person)]

          return DOUBT
        end
      end
      link ? link["href"] : person_scope(source, region)
    end

    def other_account_link?(source, link, mine)
      region = name_region(source)
      key = nil
      region.css("a[href][rel]").any? do |candidate|
        next false if candidate == link || !MemberPanel.author_rel?(candidate)
        next false unless foreign_account?(candidate, region, mine)

        (key ||= profile_key(link["href"])) == profile_key(candidate["href"])
      end
    end

    def foreign_account?(candidate, region, mine)
      stop = Dom.key(region)
      ids = ([candidate] + candidate.css(ACCOUNT)).flat_map { |node| accounts_of(node) }
      node = candidate.parent
      while node&.element? && Dom.key(node) != stop
        ids.concat(accounts_of(node))
        node = node.parent
      end
      mine.uniq.size > 1 ? !ids.empty? : !(ids - mine).empty?
    end

    def profile_key(href)
      value = href.to_s.strip
      value = @urls&.target(value) || value
      host = value[%r{\A(?:[a-z][a-z0-9+.-]*:)?//([^/?#]*)}i, 1].to_s.downcase
      value = value.sub(%r{\A(?:[a-z][a-z0-9+.-]*:)?//[^/?#]*}i, "")
      number = member_number(value, true)
      return "#{host} #{installation(value)} member:#{number}" if number

      "#{host} #{value.sub(%r{/(?=[?#]|\z)}, '')}"
    end

    def installation(value)
      base, _, fragment = unreserved(value).partition("#")
      path, mark, rest = base.partition("?")
      query = mark + rest
      router_value = router_route(path, query)
      route = path =~ NUMBERED_ROUTE unless router_value || query.match?(/(?:\A\?|[&;])(?:u|user|member|author)(?:_?(?:id|number|no))?=\d+(?:[&;]|\z)/i) ||
                                            query.match?(%r{\A\?/?(?:members?|users?|profile|u)/}i)
      path = path[0, route] if route
      segments = path.split("/").reject { |segment| segment.empty? || segment == "." }
      segments.pop if !segments.empty? && segments.last.match?(BOARD_SCRIPT)
      segments.pop while route && !segments.empty? && segments.last.match?(/\A(?:index|app)\.php\d?\z/i)
      segments.pop if !route && !segments.empty? && path.end_with?(segments.last) && segments.last.match?(/\.(?:x?html?|shtml|xml|txt)\z/i)
      client = fragment[%r{\A!?/((?:[^?]*/)?)(?:members?|users?|profile|u)/(?:[^/?]*\.)?\d+(?:[-/?.]|\z)}i, 1].to_s.split("/").reject(&:empty?)
      router = router_value.to_s[%r{\A/?((?:[^/]+/)*)(?:members?|users?|profile|u)/(?:[^/]*\.)?\d+(?:[-/.]|\z)}i, 1].to_s.split("/").reject(&:empty?)
      folder = segments.join("/")
      folder = "#{folder}?#{router.join('/')}" unless router.empty?
      client.empty? ? folder : "#{folder}##{client.join('/')}"
    end

    def person_scope(source, region = nil)
      holder = source
      unless MemberPanel.typed_person?(source)
        text = Dom.text(source)
        inner = source.css("[itemscope], [typeof]").find { |node| Dom.text(node) == text }
        source = inner if inner
      end
      return DOUBT if MemberPanel.related?(source, region || name_region(holder))

      MemberPanel.person_around(source)
    end

    def name_region(node)
      limit = Dom.text(node).length + MAX_LABELS
      node = node.parent while node.parent&.element? && Dom.text(node.parent).length <= limit
      node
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
      key = Dom.key(container)
      ([node] + node.ancestors.to_a).any? { |ancestor| Dom.key(ancestor) == key }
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
