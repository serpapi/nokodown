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
    ELEMENT_NODE = Nokolexbor::Node::ELEMENT_NODE
    TEXT_NODE = Nokolexbor::Node::TEXT_NODE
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
    BODY_PARTS_IS = ":is(#{BODY_PARTS})".freeze

    def initialize(body, stats: nil)
      @body = body
      @stats = stats
      @indexed = !!(stats && stats.indexed?)
    end

    def call
      prev = nil
      unless @indexed
        prev = @stats
        @stats = Stats.new(@body, collect_classes: true, indexed: true)
        if prev
          @stats.doc_numbered = prev.doc_numbered
          @stats.streamed_placed = prev.streamed_placed
          @stats.streamed_parents = prev.streamed_parents
        end
        @indexed = @stats.indexed?
      end
      run
      prev.doc_numbered = true if prev && @stats.doc_numbered
      self
    end

    # nodes: the selected content. A body selected on its own gets the line
    # inside it.
    def write(nodes, assign_keys: true)
      bodies = @body.css_impl("[#{AUTHOR}]").to_a
      return false if bodies.empty?

      key_match = @stats && (@stats.shared_keys || @stats.has_keyless)
      @stats.ensure_all_keys! if key_match
      @body.css_impl("[#{REPLACED}]").to_a.each do |node|
        node.css_impl("[#{SUBJECT}]").to_a.each { |subject| node.add_previous_sibling(subject) }
        node.remove
      end
      if key_match
        selected = nodes.map { |node| Dom.key(node) }
        bodies.each do |body|
          line = line(body[AUTHOR], body[DATE])
          selected.include?(Dom.key(body)) ? body.prepend_child(line) : body.add_previous_sibling(line)
        end
      else
        bodies.each do |body|
          line = line(body[AUTHOR], body[DATE])
          nodes.any? { |n| n == body } ? body.prepend_child(line) : body.add_previous_sibling(line)
        end
      end
      Dom.assign_keys(@body) if assign_keys
      true
    end

    private

    def run
      nodes = @stats.nodes
      classes_arr = @stats.classes_arr
      parent_idx = @stats.parent_idx
      subtree_end = @stats.subtree_end
      removed_arr = @stats.removed_arr
      names_arr = (@stats.names_arr ||= Array.new(nodes.size))
      len = nodes.size

      has_ip_date = !@body.at_css_impl(":is([itemprop~=datePublished], [itemprop~=dateCreated])").nil?
      raw_date_indices = []
      i = 1
      while i < len
        if removed_arr && removed_arr[i]
          i = subtree_end[i] + 1
          next
        end
        name = names_arr[i] || (names_arr[i] = nodes[i].name)
        if name == "time"
          raw_date_indices << i
        elsif has_ip_date && (ip = nodes[i]["itemprop"])
          if (ip.include?("datePublished") || ip.include?("dateCreated")) &&
             ip.split(Dom::HTML_WS).any? { |t| t == "datePublished" || t == "dateCreated" }
            raw_date_indices << i
          end
        end
        i += 1
      end
      raw_date_indices_sorted = raw_date_indices
      if @stats.streamed_placed && raw_date_indices.size > 1
        raw_date_indices = order_indices_by_css(raw_date_indices, @body.css(DATES))
      end
      if raw_date_indices.empty?
        if !@stats.doc_numbered && !@body.at_css_impl("[itemprop~=author], [rel~=author], [class]").nil?
          @stats.doc_numbered = true
        end
        return self
      end
      @stats.doc_numbered = true

      @f_nodes = nodes
      @f_classes = classes_arr
      @f_names = names_arr
      @f_parent = parent_idx
      @f_se = subtree_end
      @f_removed = removed_arr
      @f_raw_dates = raw_date_indices_sorted
      @f_scg = @stats.shared_cb_group
      @f_sg = @stats.shared_groups
      @f_keyless = @stats.keyless_idxs
      @f_outer_matched = @stats.outer_ancestor_matched_indices
      @f_outer_has_nil = @stats.outer_ancestor_has_unkeyed?
      @f_author_holders = build_author_holders

      @f_title_indices = []
      @f_title_texts = nil
      if (h_idxs = @stats.heading_indices)
        h_idxs.each do |hi|
          @f_title_indices << hi if @stats.live_index?(hi) && (names_arr[hi] || (names_arr[hi] = nodes[hi].name)) == "h1"
        end
      else
        j = 1
        while j < len
          if removed_arr && removed_arr[j]
            j = subtree_end[j] + 1
            next
          end
          @f_title_indices << j if names_arr[j] == "h1"
          j += 1
        end
      end

      posts = dated_posts(raw_date_indices).filter_map { |post_idx, date_idx| attributed(post_idx, date_idx) }
      ads, posts = posts.partition { |post| post.author.nil? }
      return self unless dated_above?(posts)

      posts.each { |post| mark(post) }
      ads.each { |ad| @stats.write_attr_indexed(ad.node, REPLACED, "") }
      self
    end

    def build_author_holders
      nodes = @f_nodes
      classes_arr = @f_classes
      parent_idx = @f_parent
      removed_arr = @f_removed
      subtree_end = @f_se
      ids_arr = (@stats.ids_arr ||= Array.new(nodes.size))
      len = nodes.size

      author_classes = {}.compare_by_identity
      @stats.class_groups.each_key do |cl|
        author_classes[cl] = if !Patterns.might_be_author_raw?(cl)
                               false
                             else
                               Dom.class_signature(cl).match?(AUTHOR_CLASS)
                             end
      end

      has_ip_auth = !@body.at_css_impl("[itemprop]").nil?
      has_rel_auth = !@body.at_css_impl("[rel]").nil?
      has_id = !@body.at_css_impl("[id]").nil?

      author_indices = []
      holder_indices = []
      i = 1
      while i < len
        if removed_arr && removed_arr[i]
          i = subtree_end[i] + 1
          next
        end
        cl = classes_arr[i]
        is_auth = cl && author_classes[cl]
        css_holder = !cl.nil?
        if has_ip_auth && (ip = nodes[i]["itemprop"])
          if ip.include?("author")
            if ip.split(Dom::HTML_WS).include?("author")
              is_auth = true
              css_holder = true
            elsif !is_auth && ip.split.include?("author")
              is_auth = true
            end
          end
        end
        if (!is_auth || !css_holder) && has_rel_auth && (rel = nodes[i]["rel"])
          if rel.include?("author")
            if rel.split(Dom::HTML_WS).include?("author")
              is_auth = true
              css_holder = true
            elsif !is_auth && rel.split.include?("author")
              is_auth = true
            end
          end
        end
        if has_id
          id = ids_arr[i]
          if id.nil?
            id = nodes[i]["id"]
            ids_arr[i] = id || false
          elsif id == false
            id = nil
          end
          if !is_auth && id &&
             Patterns.might_be_author_raw?(id) &&
             !nodes[i].key?(Dom::ANCHOR)
            id_sig = Dom.signature_of(id)
            is_auth = !id_sig.empty? && id_sig.match?(AUTHOR_CLASS)
          end
        end
        author_indices << i if is_auth
        holder_indices << i if is_auth && css_holder
        i += 1
      end
      @author_indices = author_indices

      marked = {}
      if @stats.outer_ancestor_keys
        @stats.ensure_all_keys! if @stats.lazy_keys
        auth_nodes = if @stats.streamed_placed
                       order_indices_by_css(
                         holder_indices, @body.css("[itemprop~=author], [rel~=author], [class]")
                       ).map { |idx| nodes[idx] }
                     else
                       holder_indices.map { |idx| nodes[idx] }
                     end
        keys = Set.new
        auth_nodes.each do |author|
          ([author] + author.ancestors.to_a).each { |node| break unless node.element? && keys.add?(Dom.key(node)) }
        end
        nodes.each_with_index { |n, idx| marked[idx] = true if keys.include?(Dom.key(n)) }
        return marked
      elsif @f_sg || @f_keyless
        scg = @f_scg
        sg = @f_sg
        keyless = @f_keyless
        parent_idx = @f_parent
        ordered_auth = if @stats.streamed_placed
                         order_indices_by_css(
                           holder_indices, @body.css("[itemprop~=author], [rel~=author], [class]")
                         )
                       else
                         holder_indices
                       end
        ordered_auth.each do |idx|
          cur = idx
          while cur >= 0
            key = keyless && keyless[cur] ? -1 : (scg ? (scg[cur] || cur) : cur)
            break if marked[key]

            marked[key] = true
            cur = parent_idx[cur]
          end
          marked[-1] = true if cur < 0 && @f_outer_has_nil
        end
        if sg
          sg.each { |gid, members| members.each { |c| marked[c] = true } if marked[gid] }
        end
        keyless.each_key { |c| marked[c] = true } if keyless && marked[-1]
      else
        holder_indices.each { |idx| mark_ancestors(marked, idx) }
      end
      marked
    end

    def order_indices_by_css(indices, css_nodes)
      @stats.ensure_all_keys! if @stats.lazy_keys
      nodes = @stats.nodes
      by_node = Dom::NodeMap.new
      indices.each do |idx|
        by_node[nodes[idx]] = idx
      end
      ordered = []
      css_nodes.each do |node|
        idx = by_node[node]
        ordered << idx if idx
      end
      ordered
    end

    def mark_ancestors(set, idx)
      parent_idx = @f_parent
      cur = idx
      while cur >= 0
        break if set[cur]

        set[cur] = true
        cur = parent_idx[cur]
      end
    end

    def key_of(idx)
      @stats.equiv_key(idx)
    end

    def doc_key_of(idx)
      return 0 if @f_keyless && @f_keyless[idx]
      return idx unless @f_scg && (gid = @f_scg[idx])

      members = @f_sg && @f_sg[gid]
      return idx unless members

      j = members.size - 1
      while j >= 0
        c = members[j]
        return c if @stats.live_index?(c)

        j -= 1
      end
      idx
    end

    def inside_idx?(idx, container_idx)
      if @f_keyless && @f_keyless[container_idx]
        return true if @f_outer_has_nil

        parent_idx = @f_parent
        cur = idx
        while cur >= 0
          return true if @f_keyless[cur]

          cur = parent_idx[cur]
        end
        return false
      end
      return true if @f_outer_matched && @f_outer_matched[container_idx]
      return idx >= container_idx && idx <= @f_se[container_idx] unless @f_scg && @f_scg[container_idx]

      target = @f_scg[container_idx]
      parent_idx = @f_parent
      cur = idx
      while cur >= 0
        return true if @f_scg[cur] == target

        cur = parent_idx[cur]
      end
      false
    end

    def ancestor_named_idx?(idx, tag)
      parent_idx = @f_parent
      names_arr = @f_names
      cur = parent_idx[idx]
      while cur >= 0
        return true if names_arr[cur] == tag

        cur = parent_idx[cur]
      end
      false
    end

    def quoted_idx?(idx)
      ancestor_named_idx?(idx, "blockquote")
    end

    def in_pre_idx?(idx)
      ancestor_named_idx?(idx, "pre")
    end

    def dated_posts(raw_dates)
      nodes = @f_nodes
      se_arr = @f_se
      parent_idx = @f_parent
      dates = []
      rlen = raw_dates.size
      j = 0
      streamed = @stats.streamed_placed
      while j < rlen
        di = raw_dates[j]
        nested_date = streamed ? !nodes[di].at_css(DATES).nil? : (j + 1 < rlen && raw_dates[j + 1] <= se_arr[di])
        unless quoted_idx?(di) || nested_date || member_date?(nodes[di])
          dates << di
        end
        j += 1
      end
      @f_holders = {}
      dates.each { |di| mark_ancestors(@f_holders, parent_idx[di]) }
      if (sg = @f_sg)
        sg.each_value do |members|
          members.each { |c| @f_holders[c] = true } if members.any? { |c| @f_holders[c] }
        end
      end
      if (keyless = @f_keyless)
        keyless.each_key { |c| @f_holders.delete(c) }
      end
      if @f_outer_matched && !dates.empty?
        @f_outer_matched.each_key { |oi| @f_holders[oi] = true }
      end
      @f_kinds = {}
      posts_map = {}
      dates.each do |di|
        pi = post_of(di)
        if pi
          pk = key_of(pi)
          posts_map[pk] ||= [pi, di]
        end
      end
      posts = posts_map.values
      opening = opening_post(dates, posts)
      opening ? [opening] + posts : posts
    end

    def opening_post(dates, posts)
      return nil if posts.empty?

      first = doc_key_of(posts.first[0])
      parent_idx = @f_parent
      replies = {}
      posts.each { |pi, _| mark_ancestors(replies, pi) }
      if (sg = @f_sg)
        sg.each_value do |members|
          members.each { |c| replies[c] = true } if members.any? { |c| replies[c] }
        end
      end
      if @f_keyless && (@f_outer_has_nil || @f_keyless.each_key.any? { |c| replies[c] })
        @f_keyless.each_key { |c| replies[c] = true }
      end
      if @f_outer_matched
        @f_outer_matched.each_key { |oi| replies[oi] = true }
      end
      dates.each do |di|
        break unless doc_key_of(di) < first

        pi = opening_of(di, replies)
        return [pi, di] if pi
      end
      nil
    end

    def opening_of(di, replies)
      parent_idx = @f_parent
      se_arr = @f_se
      removed_arr = @f_removed
      authors = @f_author_holders
      cur = parent_idx[di]
      while cur >= 0
        return nil if replies[cur]

        p = parent_idx[cur]
        if p >= 0
          p_end = se_arr[p]
          nxt = se_arr[cur] + 1
          while nxt <= p_end && removed_arr && removed_arr[nxt]
            nxt = se_arr[nxt] + 1
          end
          return cur if nxt <= p_end && replies[nxt] && authors[cur]
        end
        cur = p
      end
      nil
    end

    def post_of(di)
      parent_idx = @f_parent
      authors = @f_author_holders
      cur = parent_idx[di]
      while cur > 0
        return cur if repeated?(cur) && authors[cur]

        cur = parent_idx[cur]
      end
      nil
    end

    def repeated?(idx)
      p = @f_parent[idx]
      pk = key_of(p)
      kinds = @f_kinds[pk] ||= dated_kinds(p)
      kinds.fetch(kind(idx), 0) > 1
    end

    def dated_kinds(p)
      counts = Hash.new(0)
      se_arr = @f_se
      removed_arr = @f_removed
      holders = @f_holders
      p_end = se_arr[p]
      ci = p + 1
      while ci <= p_end
        unless removed_arr && removed_arr[ci]
          counts[kind(ci)] += 1 if holders[ci]
        end
        ci = se_arr[ci] + 1
      end
      counts
    end

    def kind(idx)
      cl = @f_classes[idx]
      if cl && !cl.empty?
        tok = cl[/\S+/]
        return tok if tok
      end
      @f_names[idx]
    end

    def attributed(post_idx, date_idx)
      nodes = @f_nodes
      author_idxs = authors_before(post_idx, date_idx)
      return Post.new(post_idx, date_idx) if !author_idxs.empty? && ad?(nodes[author_idxs.first])

      author_idx = author_idxs.find { |ci| name(nodes[ci]) }
      pl = author_idx && placement(date_idx, post_idx)
      Post.new(post_idx, date_idx, author_idx, pl) if pl
    end

    def authors_before(post_idx, date_idx)
      lo = @author_indices.bsearch_index { |idx| idx > post_idx }
      return [] unless lo

      date_group = @f_scg && @f_scg[date_idx]
      date_keyless = @f_keyless && @f_keyless[date_idx]
      found = []
      j = lo
      alen = @author_indices.size
      while j < alen
        idx = @author_indices[j]
        break if idx >= date_idx || (date_group && @f_scg[idx] == date_group)
        break if date_keyless && @f_keyless[idx]

        found << idx unless quoted_idx?(idx)
        j += 1
      end
      found.reverse!
      found
    end

    def placement(date_idx, post_idx)
      nodes = @f_nodes
      parent_idx = @f_parent
      cur = date_idx
      post_key = key_of(post_idx)
      before = 0
      tail = []
      while cur >= 0 && key_of(cur) != post_key
        node = nodes[cur]
        before += preceding_text(node)
        return nil if before > MAX_HEADER

        body_idx = following_body(cur, tail)
        return Placement.new(cur, body_idx, tail) if body_idx

        cur = parent_idx[cur]
      end
      nil
    end

    def following_body(cur_idx, tail)
      nodes = @f_nodes
      se_arr = @f_se
      removed_arr = @f_removed
      p = @f_parent[cur_idx]
      p_end = p >= 0 ? se_arr[p] : -1
      start = tail.size
      node = nodes[cur_idx]
      sibling = node.next_sibling
      nxt_idx = se_arr[cur_idx] + 1
      while sibling
        if sibling.type == ELEMENT_NODE
          while nxt_idx <= p_end && removed_arr && removed_arr[nxt_idx]
            nxt_idx = se_arr[nxt_idx] + 1
          end
          si = nxt_idx <= p_end ? nxt_idx : nil
          nxt_idx = se_arr[nxt_idx] + 1 if si
          if closing?(sibling, si)
            return short_reply(tail, start)
          end
          return si if body?(sibling, si)

          tail << [sibling, si]
        elsif sibling.type != Stats::COMMENT_NODE
          tail << [sibling, nil]
        end
        sibling = sibling.next_sibling
      end
      nil
    end

    def closing?(node, idx)
      name = idx ? @f_names[idx] : node.name
      return true if name == "footer"

      signature_at(node, idx).match?(CLOSING)
    end

    def short_reply(tail, start)
      index = (start...tail.size).find do |pos|
        nd = tail[pos][0]
        nd.type == ELEMENT_NODE && unlinked_text(nd).match?(LETTER)
      end
      if index
        entry = tail.slice!(index..).first
        entry[1]
      end
    end

    def body?(node, idx)
      return true if idx && @stats.chars_arr[idx] >= MIN_BODY
      return true if Dom.text(node).length >= MIN_BODY
      return true if signature_at(node, idx).match?(BODY_CLASS)

      prose?(node)
    end

    def signature_at(node, idx)
      return Dom.signature(node) unless idx

      cl = @f_classes[idx]
      id = id_at(node, idx)
      id && !node.key?(Dom::ANCHOR) ? Dom.signature_for(cl, id) : (cl ? Dom.class_signature(cl) : "")
    end

    def id_at(node, idx)
      ids_arr = @stats.ids_arr
      return node["id"] unless ids_arr

      val = ids_arr[idx]
      if val.nil?
        val = node["id"]
        ids_arr[idx] = val || false
      end
      val || nil
    end

    def dated_above?(posts)
      nodes = @f_nodes
      above = posts.count do |post|
        text_before(post.date, post.node) * 2 < Dom.text(nodes[post.node]).length
      end
      above * 2 > posts.size
    end

    def text_before(idx, container_idx)
      nodes = @f_nodes
      parent_idx = @f_parent
      cur = idx
      container_key = key_of(container_idx)
      length = 0
      while cur >= 0 && key_of(cur) != container_key
        length += preceding_text(nodes[cur])
        cur = parent_idx[cur]
      end
      length
    end

    def mark(post)
      nodes = @f_nodes
      body_idx = post.placement.body
      author_name = name(nodes[post.author])
      @stats.write_attr_indexed(body_idx, AUTHOR, author_name)
      shown = date_text(nodes[post.date])
      @stats.write_attr_indexed(body_idx, DATE, shown) if shown
      @f_scg = @stats.shared_cb_group
      @f_sg = @stats.shared_groups
      @f_keyless = @stats.keyless_idxs
      @f_outer_matched = @stats.outer_ancestor_matched_indices
      subj_idxs = subjects(post, body_idx)
      subj_idxs.each { |si| @stats.write_attr_indexed(si, SUBJECT, "") }
      replaced(post, subj_idxs, author_name).each { |ri| @stats.write_attr_indexed(ri, REPLACED, "") }
      @f_scg = @stats.shared_cb_group
      @f_sg = @stats.shared_groups
      @f_keyless = @stats.keyless_idxs
      @f_outer_matched = @stats.outer_ancestor_matched_indices
    end

    def subjects(post, body_idx)
      post_idx = post.node
      post_end = @f_se[post_idx]
      date_idx = post.date
      body_end = @f_se[body_idx]
      se_arr = @f_se
      authors = @f_author_holders
      h_idxs = @stats.heading_indices
      found = []
      if h_idxs
        lo = h_idxs.bsearch_index { |hi| hi > post_idx }
        return found unless lo

        j = lo
        hlen = h_idxs.size
        while j < hlen
          hi = h_idxs[j]
          break if hi > post_end

          if @stats.live_index?(hi) &&
             !authors[hi] &&
             !inside_idx?(date_idx, hi) &&
             !inside_idx?(hi, body_idx) &&
             !quoted_idx?(hi) && !title?(hi) && !inside_panel?(hi)
            found << hi
          end
          j += 1
        end
      else
        nodes = @f_nodes
        names_arr = @f_names
        removed_arr = @f_removed
        hi = post_idx + 1
        while hi <= post_end
          if removed_arr && removed_arr[hi]
            hi = se_arr[hi] + 1
            next
          end
          if Dom::HEADINGS.include?(names_arr[hi] || (names_arr[hi] = nodes[hi].name)) &&
             !authors[hi] &&
             !inside_idx?(date_idx, hi) &&
             !inside_idx?(hi, body_idx) &&
             !quoted_idx?(hi) && !title?(hi) && !inside_panel?(hi)
            found << hi
          end
          hi += 1
        end
      end
      found
    end

    def inside_panel?(idx)
      parent_idx = @f_parent
      nodes = @f_nodes
      cur = parent_idx[idx]
      while cur >= 0
        return true if MemberPanel.panel?(nodes[cur])

        cur = parent_idx[cur]
      end
      false
    end

    def title?(hi)
      return false if @f_title_indices.empty?

      nodes = @f_nodes
      text = Dom.text(nodes[hi])
      @f_title_texts ||= @f_title_indices.map { |ti| [ti, Dom.text(nodes[ti])] }
      hk = key_of(hi)
      @f_title_texts.any? { |ti, t| key_of(ti) != hk && t == text }
    end

    def replaced(post, subj_idxs, author_name)
      pl = post.placement
      header = pl.header if repeats?(pl, post.author, post.date, subj_idxs)
      [header, author_panel(post.author, post.date, pl.body, subj_idxs),
       *member_panels(post.node, pl.body, author_name),
       *copies(post.node, post.date, pl.body)].compact
    end

    def repeats?(pl, author_idx, date_idx, subj_idxs)
      return false if pl.tail.any? { |entry| unlinked_text(entry[0]).match?(LETTER) }

      nodes = @f_nodes
      h_idx = pl.header
      labels = Dom.text(nodes[h_idx]).length - Dom.text(nodes[date_idx]).length
      labels -= Dom.text(nodes[author_idx]).length if inside_idx?(author_idx, h_idx)
      subj_idxs.each do |si|
        labels -= Dom.text(nodes[si]).length if inside_idx?(si, h_idx)
      end
      labels <= MAX_LABELS
    end

    def author_panel(author_idx, date_idx, body_idx, subj_idxs)
      parent_idx = @f_parent
      taken = {}
      if @f_scg || @f_keyless
        mark_ancestor_keys(taken, parent_idx[date_idx])
        mark_ancestor_keys(taken, body_idx)
        taken[-1] = true if @f_keyless && @f_outer_has_nil
        @f_outer_matched&.each_key { |oi| taken[key_of(oi)] = true }
        return nil if taken[key_of(author_idx)]

        panel_idx = author_idx
        panel_idx = parent_idx[panel_idx] until taken[key_of(parent_idx[panel_idx])]
      else
        mark_ancestors(taken, parent_idx[date_idx])
        mark_ancestors(taken, body_idx)
        @f_outer_matched&.each_key { |oi| taken[oi] = true }
        return nil if taken[author_idx]

        panel_idx = author_idx
        panel_idx = parent_idx[panel_idx] until taken[parent_idx[panel_idx]]
      end
      nodes = @f_nodes
      panel = nodes[panel_idx]
      length = Dom.text(panel).length
      subj_idxs.each do |si|
        length -= Dom.text(nodes[si]).length if inside_idx?(si, panel_idx)
      end
      panel_idx if length <= MAX_PANEL && !prose?(panel)
    end

    def mark_ancestor_keys(set, idx)
      parent_idx = @f_parent
      cur = idx
      while cur >= 0
        set[@stats.equiv_key(cur)] = true
        cur = parent_idx[cur]
      end
    end

    def member_panels(post_idx, body_idx, author)
      se_arr = @f_se
      post_end = se_arr[post_idx]
      pidx = panel_indices
      lo = pidx.bsearch_index { |idx| idx > post_idx }
      return [] unless lo

      nodes = @f_nodes
      found = []
      j = lo
      plen = pidx.size
      while j < plen
        idx = pidx[j]
        break if idx > post_end

        unless inside_idx?(idx, body_idx) || inside_idx?(body_idx, idx)
          if !quoted_idx?(idx) && !in_pre_idx?(idx)
            node = nodes[idx]
            found << idx unless names_other?(node, author)
          end
        end
        j += 1
      end
      found
    end

    def panel_indices
      @panel_indices ||= begin
        classes_arr = @f_classes
        nodes = @f_nodes
        ids_arr = (@stats.ids_arr ||= Array.new(nodes.size))
        removed_arr = @f_removed
        subtree_end = @f_se
        panel_classes = {}.compare_by_identity
        @stats.class_groups.each_key do |cl|
          panel_classes[cl] = if !Patterns.might_be_panel_raw?(cl)
                                false
                              else
                                Dom.class_signature(cl).match?(Patterns::MEMBER_PANEL)
                              end
        end
        list = []
        len = classes_arr.size
        i = 1
        while i < len
          if removed_arr && removed_arr[i]
            i = subtree_end[i] + 1
            next
          end
          cl = classes_arr[i]
          if cl
            if panel_classes[cl]
              list << i
            else
              id = ids_arr[i]
              if id.nil?
                id = nodes[i]["id"]
                ids_arr[i] = id || false
              elsif id == false
                id = nil
              end
              if id && Patterns.might_be_panel_raw?(id) && !nodes[i].key?(Dom::ANCHOR)
                id_sig = Dom.signature_of(id)
                list << i if !id_sig.empty? && id_sig.match?(Patterns::MEMBER_PANEL)
              end
            end
          end
          i += 1
        end
        list
      end
    end

    def copies(post_idx, date_idx, body_idx)
      nodes = @f_nodes
      date = nodes[date_idx]
      stamp = date["datetime"] || date["content"]
      return [] if stamp.nil?

      se_arr = @f_se
      parent_idx = @f_parent
      post_end = se_arr[post_idx]
      raw_dates = @f_raw_dates
      lo = raw_dates.bsearch_index { |idx| idx > post_idx }
      return [] unless lo

      date_key = key_of(date_idx)
      post_key = key_of(post_idx)
      body_key = key_of(body_idx)
      found = []
      j = lo
      rlen = raw_dates.size
      while j < rlen
        ci = raw_dates[j]
        break if ci > post_end

        if key_of(ci) != date_key
          copy = nodes[ci]
          if (copy["datetime"] || copy["content"]) == stamp && !quoted_idx?(ci)
            line_idx = ci
            copy_text = Dom.text(copy)
            while (pi = parent_idx[line_idx]) && pi >= 0
              break if key_of(pi) == post_key || key_of(pi) == body_key || Dom.text(nodes[pi]) != copy_text

              line_idx = pi
            end
            found << line_idx if key_of(line_idx) != key_of(ci) && above?(line_idx, body_idx)
          end
        end
        j += 1
      end
      found
    end

    def above?(line_idx, body_idx)
      return false if inside_idx?(body_idx, line_idx)
      return doc_key_of(line_idx) < doc_key_of(body_idx) unless inside_idx?(line_idx, body_idx)

      nodes = @f_nodes
      text_before(line_idx, body_idx).zero? && Dom.text(nodes[body_idx]).length > Dom.text(nodes[line_idx]).length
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
        label.prepend(sibling.content) unless sibling.type == Stats::COMMENT_NODE
        sibling = sibling.previous_sibling
      end
      Dom.squish(label)
    end

    # An ad slot dressed as a post (Invision) is "posted" by "Advertisement":
    # it goes with the headers the lines replace.
    def ad?(author)
      !author.nil? && Dom.text(author).match?(AD)
    end

    # A letter avatar ("M" for Marlowe) or "@marlowe" names the poster too.
    def names_other?(panel, author)
      name = MemberPanel.name(panel, streamed: @stats.streamed_placed)&.sub(BY, "")&.downcase
      return false if name.nil? || name.empty?

      own = author.downcase
      !own.start_with?(name) && !name.start_with?(own)
    end

    def name(author)
      source = author.at_css("[itemprop~=name]") if author["itemprop"].to_s.split.include?("author")
      source ||= author.css("a[href]").find { |link| !Dom.text(link).empty? }
      text = Dom.text(source || author).sub(BY, "")
      text unless text.empty? || text.length > MAX_NAME || label?(text)
    end

    # The Pruner would strip a label ("Loading", "Share") from the line,
    # leaving only its date.
    def label?(text)
      text.match?(Patterns::BOILERPLATE_TEXT)
    end

    def preceding_text(node)
      length = 0
      sibling = node.previous_sibling
      while sibling
        length += Dom.text(sibling).length unless sibling.type == Stats::COMMENT_NODE
        sibling = sibling.previous_sibling
      end
      length
    end

    # Is or holds a paragraph, quote, code or table. Nokolexbor answers
    # matches? by searching the whole document, so the node itself is
    # checked by its name.
    def prose?(node)
      BODY_TAGS.include?(node.name) ||
        ((ip = node["itemprop"]) && ip.split.any? { |prop| BODY_PROPS.include?(prop) }) ||
        !node.at_css_impl(BODY_PARTS_IS).nil?
    end

    def unlinked_text(node)
      type = node.type
      return node.content if type == TEXT_NODE
      return "" if type != ELEMENT_NODE || node.name == "a"

      buf = +""
      child = node.child
      while child
        buf << unlinked_text(child)
        child = child.next_sibling
      end
      buf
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
