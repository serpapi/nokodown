# frozen_string_literal: true

module Nokodown
  class Pruner
    module LinkClusters
      private

      # Navigation that survived as unlabeled markup: several links, almost no
      # other text, and no link long enough to be a headline. Menus that show
      # where the reader is go too, after the clusters, so a menu does not
      # split the cluster around it ("Posted in News | Tagged a, b | Comment")
      # and leave pieces of it behind.
      def remove_link_clusters(root)
        return remove_link_clusters_dom(root) if root_streamed?(root)

        @sentence_text = {}
        tables = {}
        clusters, cluster_idxs, candidates, cp_links = find_link_clusters(tables)
        # Removal can only start at one of these, so none means nothing to remove.
        unless clusters.empty?
          return if clusters_dominate?(root, cluster_idxs)

          nodes = @stats.nodes
          subtree_end = @stats.subtree_end
          cluster_set = nil
          if clusters.size < candidates.size
            cluster_set = {}
            cluster_idxs.each { |ci| cluster_set[ci] = true }
          end
          removed_ranges = nil
          candidates.each do |idx|
            next unless live_at?(idx, @root_idx)

            node = nodes[idx]
            is_confirmed = cluster_set.nil? || cluster_set[idx]
            if is_confirmed
              se = subtree_end[idx]
              dirty = false
              if removed_ranges
                j = 0
                len = removed_ranges.size
                while j < len
                  r = removed_ranges[j]
                  if r > idx && r <= se
                    dirty = true
                    break
                  end
                  j += 1
                end
              end
              if !dirty
                (removed_ranges ||= []) << idx if remove_at(idx, node)
                next
              end
            end
            if link_cluster?(idx, node) && !in_data_table?(node, tables) && remove_at(idx, node)
              (removed_ranges ||= []) << idx
            end
          end
        end
        remove_menus(root, current_page_menus_from_links(cp_links, tables)) if cp_links
      end

      def remove_link_clusters_dom(root)
        @sentence_text = {}
        @stats.ensure_all_keys! if @stats && @stats.lazy_keys
        clusters = root.css(CLUSTER_CONTAINERS).select { |node| link_cluster_dom?(node) && !in_data_table?(node) }
        unless clusters.empty?
          return if clusters_dominate_dom?(root, clusters)

          root.css(CLUSTER_CONTAINERS).reverse_each do |node|
            remove(node) if link_cluster_dom?(node) && !in_data_table?(node)
          end
        end
        remove_menus_dom(root, current_page_menus_dom(root))
      end

      def link_cluster_dom?(node)
        links = node.css("a[href]")
        return false if links.size < 3

        text_length = Dom.text(node).length
        lengths = links.map { |link| Dom.text(link).length }
        text_length.positive? && lengths.max < 30 && lengths.sum.fdiv(text_length) >= 0.7 && !in_sentence?(node)
      end

      def clusters_dominate_dom?(root, clusters)
        index = outermost_dom(clusters).reject do |node|
          %w[header footer].include?(node.name) || Dom.ancestors_named(node, "header", "footer").any?
        end
        length = index.sum { |node| Dom.text(node).length }
        length >= MIN_INDEX_LENGTH && length >= Dom.text(root).length * 0.5
      end

      def outermost_dom(nodes)
        keys = nodes.map { |node| Dom.key(node) }.to_set
        nodes.reject do |node|
          node.ancestors.any? { |ancestor| ancestor.element? && keys.include?(Dom.key(ancestor)) }
        end
      end

      def current_page_menus_dom(root)
        return [] unless @urls

        link_counts = {}
        tables = {}
        holders = root.xpath(LINKS_XPATH).filter_map do |link|
          link_holder_dom(link, root, link_counts) if @urls.current_page?(link["href"])
        end
        holders.uniq { |holder| Dom.key(holder) }.select do |holder|
          holder.name != "p" && !in_sentence?(holder) && menu_entries?(holder) && !in_data_table?(holder, tables)
        end
      end

      def link_holder_dom(link, root, link_counts)
        root_key = Dom.key(root)
        link.ancestors.each do |ancestor|
          return unless ancestor.element?

          key = Dom.key(ancestor)
          return if key == root_key
          return ancestor if (link_counts[key] ||= ancestor.xpath(LINKS_XPATH).size) >= 3
        end
        nil
      end

      def remove_menus_dom(root, menus)
        return if menus.empty?

        total = Dom.text(root).length
        menus = outermost_dom(menus).filter_map do |menu|
          length = Dom.text(menu).length
          [menu, length] if length * 2 <= total
        end
        return if menus.empty? || total - menus.sum(&:last) < MIN_LEFT

        menus.each { |menu, _| remove(menu) }
      end

      def find_link_clusters(tables)
        stats = @stats
        nodes = stats.nodes
        names_arr = (stats.names_arr ||= Array.new(nodes.size))
        chars_arr = stats.chars_arr
        lchars_arr = stats.lchars_arr
        subtree_end = stats.subtree_end
        removed_arr = stats.removed_arr
        root_idx = @root_idx
        root_end = @root_end
        cnames = CLUSTER_CONTAINER_HASH
        urls = @urls
        strict_ws = @strict_ws

        clusters = []
        cluster_idxs = []
        candidates = []
        cp_links = nil
        return [clusters, cluster_idxs, candidates, nil] if root_idx >= root_end

        s_idx = [root_idx]
        s_end = [root_end]
        s_is_a = [false]
        s_cnt = [0]
        s_sum = [0]
        s_mx = [0]
        s_hit = [false]
        top = 0
        in_a_end = -1
        i = root_idx + 1

        while i <= root_end
          if removed_arr && removed_arr[i]
            i = subtree_end[i] + 1
            next
          end
          while i > s_end[top]
            cp_links = pop_link_cluster_frame(
              top, s_idx, s_is_a, s_cnt, s_sum, s_mx, s_hit,
              nodes, chars_arr, strict_ws, urls, tables, clusters, cluster_idxs, candidates, cp_links
            )
            top -= 1
          end

          name = names_arr[i] || (names_arr[i] = nodes[i].name)
          i_end = subtree_end[i]
          if name == "a"
            if i_end == i
              ac = chars_arr[i]
              # Outside an ancestor <a>, text with zero link chars cannot have an href.
              if !(ac > 0 && lchars_arr[i] == 0 && i > in_a_end)
                anode = nodes[i]
                href = anode["href"]
                unless href.nil?
                  (cp_links ||= []) << i if urls && urls.current_page?(href)
                  if ac == 0
                    len = 0
                  elsif strict_ws && ac >= 30
                    len = 30
                  else
                    c = anode.content
                    len = c.empty? ? 0 : Dom.squish!(c).length
                  end
                  s_cnt[top] += 1
                  s_sum[top] += len
                  s_mx[top] = len if len > s_mx[top]
                end
              end
            else
              in_a_end = i_end if i_end > in_a_end
              top += 1
              s_idx[top] = i
              s_end[top] = i_end
              s_is_a[top] = true
              s_cnt[top] = 0
              s_sum[top] = 0
              s_mx[top] = 0
              s_hit[top] = false
            end
          elsif i_end > i && cnames[name]
            top += 1
            s_idx[top] = i
            s_end[top] = i_end
            s_is_a[top] = false
            s_cnt[top] = 0
            s_sum[top] = 0
            s_mx[top] = 0
            s_hit[top] = false
          end
          i += 1
        end

        while top > 0
          cp_links = pop_link_cluster_frame(
            top, s_idx, s_is_a, s_cnt, s_sum, s_mx, s_hit,
            nodes, chars_arr, strict_ws, urls, tables, clusters, cluster_idxs, candidates, cp_links
          )
          top -= 1
        end

        [clusters, cluster_idxs, candidates, cp_links]
      end

      def pop_link_cluster_frame(
        top, s_idx, s_is_a, s_cnt, s_sum, s_mx, s_hit,
        nodes, chars_arr, strict_ws, urls, tables, clusters, cluster_idxs, candidates, cp_links
      )
        pidx = s_idx[top]
        cnt = s_cnt[top]
        sum = s_sum[top]
        mx = s_mx[top]
        hit = s_hit[top]
        parent = top - 1

        if s_is_a[top]
          pnode = nodes[pidx]
          href = pnode["href"]
          unless href.nil?
            (cp_links ||= []) << pidx if urls && urls.current_page?(href)
            ac = chars_arr[pidx]
            len = if ac == 0
                    0
                  elsif strict_ws && ac >= 30
                    30
                  else
                    c = pnode.content
                    c.empty? ? 0 : Dom.squish!(c).length
                  end
            cnt += 1
            sum += len
            mx = len if len > mx
          end
          s_hit[parent] = true if hit
        else
          if cnt >= 3 && mx < 30
            pc = chars_arr[pidx]
            unless strict_ws && pc > 0 && sum.fdiv(pc) < 0.7
              pnode = nodes[pidx]
              c = pnode.content
              text_length = c.empty? ? 0 : Dom.squish!(c).length
              if text_length.positive? && sum.fdiv(text_length) >= 0.7 &&
                 !in_sentence?(pnode) && !in_data_table?(pnode, tables)
                clusters << pnode
                cluster_idxs << pidx
                hit = true
              end
            end
          end
          if hit
            s_hit[parent] = true
            candidates << pidx
          end
        end
        s_cnt[parent] += cnt
        s_sum[parent] += sum
        s_mx[parent] = mx if mx > s_mx[parent]
        cp_links
      end

      def current_page_menus_from_links(cp_links, tables)
        nodes = @stats.nodes
        names_arr = @stats.names_arr
        root_idx = @root_idx
        use_eq = !!(@stats.shared_cb_group || @stats.keyless_idxs)
        link_counts = nil
        holder_idxs = nil
        seen = nil
        cp_links.each do |idx|
          next unless live_at?(idx, root_idx)

          link_counts ||= {}
          hidx = link_holder(idx, root_idx, link_counts, use_eq)
          next unless hidx
          hk = use_eq ? @stats.equiv_key(hidx) : hidx
          next if seen && seen[hk]

          (seen ||= {})[hk] = true
          (holder_idxs ||= []) << hidx
        end
        return [] unless holder_idxs

        holder_idxs.select do |hidx|
          holder = nodes[hidx]
          (names_arr[hidx] || (names_arr[hidx] = holder.name)) != "p" &&
            !in_sentence?(holder) && menu_entries?(holder) && !in_data_table?(holder, tables)
        end
      end

      def link_holder(idx, root_idx, link_counts, use_eq = false)
        parent_idx = @stats.parent_idx
        root_key = use_eq ? @stats.equiv_key(root_idx) : root_idx
        cur = parent_idx[idx]
        while cur && cur > root_idx
          ck = use_eq ? @stats.equiv_key(cur) : cur
          return nil if use_eq && ck == root_key

          cnt = link_counts[ck]
          if cnt.nil?
            cnt = link_counts[ck] = count_links(cur)
          end
          return cur if cnt >= 3

          cur = parent_idx[cur]
        end
        nil
      end

      def count_links(anc_idx)
        nodes = @stats.nodes
        names = @stats.names_arr
        se = @stats.subtree_end
        rem = @stats.removed_arr
        end_j = se[anc_idx]
        cnt = 0
        j = anc_idx + 1
        while j <= end_j
          if rem && rem[j]
            j = se[j] + 1
            next
          end
          if names[j] == "a" && !nodes[j]["href"].nil?
            cnt += 1
            return cnt if cnt >= 3
          end
          j += 1
        end
        cnt
      end

      def remove_menus(root, menu_idxs)
        return if menu_idxs.empty?

        nodes = @stats.nodes
        total = Dom.text(root).length
        kept = []
        outermost(menu_idxs).each do |idx|
          menu = nodes[idx]
          length = Dom.text(menu).length
          kept << [idx, menu, length] if length * 2 <= total
        end
        return if kept.empty? || total - kept.sum(&:last) < MIN_LEFT

        kept.each { |idx, menu, _| remove_at(idx, menu) }
      end

      def clusters_dominate?(root, cluster_idxs)
        nodes = @stats.nodes
        length = 0
        outermost(cluster_idxs).each do |idx|
          node = nodes[idx]
          cur = node
          in_hf = false
          while cur&.element?
            if cur.name == "header" || cur.name == "footer"
              in_hf = true
              break
            end
            cur = cur.parent
          end
          length += Dom.text(node).length unless in_hf
        end
        length >= MIN_INDEX_LENGTH && length >= Dom.text(root).length * 0.5
      end

      def outermost(idxs)
        return idxs if idxs.empty?
        return [] if (outer = @stats.outer_ancestor_matched_indices) && idxs.any? { |idx| outer[idx] }
        return idxs if idxs.size <= 1

        if @stats.shared_cb_group || @stats.keyless_idxs
          parent_idx = @stats.parent_idx
          keys = {}
          idxs.each { |idx| keys[@stats.equiv_key(idx)] = true }
          outer_has_nil = @stats.outer_ancestor_has_unkeyed?
          return idxs.reject do |idx|
            next true if keys[-1] && outer_has_nil

            p = parent_idx[idx]
            found = false
            while p && p >= 0
              if keys[@stats.equiv_key(p)]
                found = true
                break
              end
              p = parent_idx[p]
            end
            found
          end
        end

        se = @stats.subtree_end
        sorted = idxs.sort
        out = []
        prev_end = -1
        sorted.each do |idx|
          next if idx <= prev_end

          out << idx
          prev_end = se[idx]
        end
        out
      end

      def link_cluster?(idx, node)
        stats = @stats
        nodes = stats.nodes
        names = stats.names_arr
        chars = stats.chars_arr
        se = stats.subtree_end
        rem = stats.removed_arr
        end_j = se[idx]
        cnt = 0
        sum = 0
        j = idx + 1
        while j <= end_j
          if rem && rem[j]
            j = se[j] + 1
            next
          end
          if names[j] == "a"
            anode = nodes[j]
            unless anode["href"].nil?
              cnt += 1
              if chars[j] != 0
                c = anode.content
                unless c.empty?
                  len = Dom.squish!(c).length
                  return false if len >= 30

                  sum += len
                end
              end
            end
          end
          j += 1
        end
        return false if cnt < 3

        c = node.content
        text_length = c.empty? ? 0 : Dom.squish!(c).length
        return false unless text_length.positive?

        sum.fdiv(text_length) >= 0.7 && !in_sentence?(node)
      end

      # Alike entries of one link each, perhaps with a count beside it, and
      # separators between them. Cards that link to their title, category and
      # author, or a post header whose title links to itself, are no menu. A
      # label may lead the entries ("Tags:"), but words between them make a
      # sentence or a list of names. A list right after a heading or a
      # paragraph is content, as a sitemap's list of pages, and a "<" opens
      # the arguments of a type in an API's docs ("Comparable<UUID>").
      def menu_entries?(holder)
        previous = holder.previous_element
        return false if previous && (Dom.heading?(previous) || previous.name == "p")

        entries = []
        lead = 0
        holder.children.each do |child|
          next if child.type == Stats::COMMENT_NODE

          if child.element? && (child.name == "a" || child.at_css("a[href]"))
            entries << child
          elsif entries.empty?
            lead += label_length(Dom.text(child))
          elsif (text = Dom.text(child)).match?(LETTER) || text.include?("<")
            return false
          end
        end
        return false if lead > MAX_LABEL || entries.size < 3 || entries.map(&:name).uniq.size > 1

        entries.all? { |entry| one_link?(entry) }
      end

      # A gallery's thumbnails link to each picture without a word. A link
      # around blocks is a card, and a checkbox beside it makes a task.
      def one_link?(entry)
        links = entry.name == "a" ? [entry] : entry.css("a[href]")
        return false if links.size != 1 || entry.at_css(CONTROLS) || links.first.css("*").any? { |node| Dom.block?(node) }

        label = Dom.text(links.first)
        !label.empty? && !Dom.text(entry).sub(label, "").match?(LETTER)
      end

      def label_length(text)
        text.length + text.scan(WIDE).size * 2
      end

      # Links that a sentence names ("Become a member by purchasing
      # <span><a>Standard</a>, <a>Premium</a></span>!") are part of it. The
      # groups of links in one parent share its text, which is counted once.
      def in_sentence?(node)
        parent = node.parent
        return false if Dom.block?(node) || !parent&.element?

        text = known(@sentence_text, parent) do
          parent.children.sum { |child| child.text? ? Dom.char_count(child.content) : 0 }
        end
        text >= SENTENCE_TEXT
      end

      def in_data_table?(node, verdicts = {})
        tables = node.name == "table" ? [node] : []
        tables.concat(Dom.ancestors_named(node, "table"))
        tables.any? { |table| known(verdicts, table) { Tables.data_table?(table) } }
      end
    end
    include LinkClusters
  end
end
