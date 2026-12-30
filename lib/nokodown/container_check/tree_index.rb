# frozen_string_literal: true

module Nokodown
  class ContainerCheck
    # Precomputed subtree counts for conditional cleaning: packs tag counts for
    # each candidate container into three integers and updates ancestors as
    # containers are removed.
    class TreeIndex
      # Pack A: three 20-bit counters (p, img, li).
      BA_P     = 0
      BA_IMG   = 20
      BA_LI    = 40
      MASK_20  = (1 << 20) - 1
      ONE_P    = 1 << BA_P
      ONE_IMG  = 1 << BA_IMG
      ONE_LI   = 1 << BA_LI

      # Pack B: three 20-bit counters (a, input, ul/ol).
      BB_A     = 0
      BB_INPUT = 20
      BB_UL_OL = 40
      ONE_A     = 1 << BB_A
      ONE_INPUT = 1 << BB_INPUT
      ONE_UL_OL = 1 << BB_UL_OL

      # Pack C: four 15-bit counters (h, embed, player, table).
      BC_H      = 0
      BC_EMBED  = 15
      BC_PLAYER = 30
      BC_TABLE  = 45
      MASK_15   = (1 << 15) - 1
      ONE_H      = 1 << BC_H
      ONE_EMBED  = 1 << BC_EMBED
      ONE_PLAYER = 1 << BC_PLAYER
      ONE_TABLE  = 1 << BC_TABLE
      MAX_15_LANE = MASK_15

      F_IN_CODE   = 1
      F_IN_FIGURE = 2
      F_REMOVED   = 4
      F_IS_UL     = 8
      F_IS_TABLE  = 16
      F_IS_PARA   = 32
      F_BAD_A     = 64
      F_IN_A      = 128
      F_IS_THREAD = 256
      F_IS_POST   = 512

      TAG_CODE = {
        "p" => 1,
        "img" => 2,
        "li" => 3,
        "input" => 4,
        "ol" => 5,
        "h1" => 6, "h2" => 6,
        "h3" => 7, "h4" => 7, "h5" => 7, "h6" => 7,
        "object" => 8, "embed" => 8, "iframe" => 8,
        "video" => 9, "audio" => 9,
        "blockquote" => 10, "dl" => 10,
        "div" => 16,
        "ul" => 17,
        "table" => 18,
        "form" => 19, "fieldset" => 19,
        "a" => 20,
        "code" => 21,
        "pre" => 22,
        "figure" => 23
      }.freeze

      attr_reader :forms, :tables, :uls, :divs, :has_table, :has_thread,
                  :cand_nodes, :cand_packed_a, :cand_packed_b, :cand_packed_c,
                  :cand_parent, :cand_flags, :cand_outer_tables,
                  :cand_node_idx, :headings, :cand_thread_post, :post_idx_map,
                  :root_has_table

      def self.build(root, root_idx, stats, has_thread: true)
        index = new(root)
        index.build(root_idx, stats, has_thread: has_thread) ? index : nil
      end

      def initialize(root)
        @root = root
        @forms = []
        @tables = []
        @uls = []
        @divs = []
        @cand_nodes = []
        @cand_packed_a = []
        @cand_packed_b = []
        @cand_packed_c = []
        @cand_parent = []
        @cand_flags = []
        @cand_outer_tables = nil
        @cand_thread_post = nil
        @post_idx_map = nil
        @has_table = false
        @root_has_table = false
        @has_thread = false
        @cand_node_idx = nil
        @headings = nil
      end

      def build(root_idx, stats, has_thread: true)
        nodes = stats.nodes
        names_arr = (stats.names_arr ||= Array.new(nodes.size))
        chars_arr = stats.chars_arr
        lchars_arr = stats.lchars_arr
        subtree_end = stats.subtree_end
        removed_arr = stats.removed_arr
        root_end = subtree_end[root_idx]
        return false if root_end - root_idx >= MAX_15_LANE

        root_name = names_arr[root_idx] || (names_arr[root_idx] = @root.name)
        root_flags = 0
        root_flags |= F_IN_CODE if root_name == "code" || root_name == "pre"
        root_flags |= F_IN_FIGURE if root_name == "figure"
        root_in_a = root_name == "a"
        root_tables = nil
        if root_name == "table"
          root_tables = [@root]
          @has_table = true
          @root_has_table = true
        end

        thread_arr = stats.thread_arr
        has_thread_known = !thread_arr.nil?
        has_thread = false if thread_arr == false
        classes_arr = stats.classes_arr
        ids_arr = has_thread ? (stats.ids_arr ||= Array.new(nodes.size)) : nil
        has_anchors = stats.has_anchors != false

        anc = @root.parent
        root_post = if has_thread && (has_thread_known ? thread_arr[root_idx] : Dom.thread?(@root)) &&
                       secondary_at?(@root, root_idx, classes_arr, ids_arr, has_anchors)
                      @root
                    end
        anc_tables = nil
        while anc
          if anc.type == Stats::ELEMENT_NODE
            aname = anc.name
            root_flags |= F_IN_CODE if aname == "code" || aname == "pre"
            root_flags |= F_IN_FIGURE if aname == "figure"
            root_in_a = true if aname == "a"
            if aname == "table"
              (anc_tables ||= []) << anc
              @has_table = true
            end
            root_post ||= anc if has_thread && Dom.thread_post?(anc)
          end
          anc = anc.parent
        end
        root_tables = root_tables ? root_tables + anc_tables : anc_tables if anc_tables
        # Check Stats' original parent chain too, since root may have been
        # unlinked: an ancestor <a> gave descendants inherited link weight.
        unless root_in_a
          pidx = stats.parent_idx[root_idx]
          while pidx >= 0
            pname = names_arr[pidx] || (names_arr[pidx] = nodes[pidx].name)
            if pname == "a"
              root_in_a = true
              break
            end
            pidx = stats.parent_idx[pidx]
          end
        end
        root_flags |= F_BAD_A if root_in_a

        if !has_thread
          @has_thread = false
        elsif has_thread_known
          @has_thread = true
        else
          @has_thread = !@root[Dom::THREAD].nil? || !@root.at_css_impl("[data-nokodown-thread]").nil?
        end
        has_thread = @has_thread
        @cand_thread_post = {} if has_thread
        post_idx_map = has_thread ? (@post_idx_map = {}.compare_by_identity) : nil
        post_idx_map[@root] = root_idx if post_idx_map && root_post == @root
        @cand_node_idx = []
        @headings = nil
        return true if root_end == root_idx

        has_shared = !stats.shared_cb_group.nil? || !stats.keyless_idxs.nil?
        shared_para_keys = has_shared ? build_shared_para_keys(root_idx, root_end, stats) : nil
        in_a_depth = root_in_a ? 1 : 0

        s_end = [root_end]
        s_code = [0]
        s_flags = [root_flags]
        s_tables = [root_tables]
        s_post = has_thread ? [root_post] : nil
        s_cand = [-1]
        s_my_id = [-1]
        s_brk = [false]
        s_bad_a = [false]
        s_cnt_a = [0]
        s_cnt_b = [0]
        s_cnt_c = [0]
        top = 0

        cand_nodes = @cand_nodes
        cand_node_idx = @cand_node_idx
        cand_packed_a = @cand_packed_a
        cand_packed_b = @cand_packed_b
        cand_packed_c = @cand_packed_c
        cand_flags = @cand_flags
        cand_parent = @cand_parent
        divs = @divs
        uls = @uls
        tables = @tables
        forms = @forms
        tag_code = TAG_CODE
        headings = nil
        cand_outer_tables = nil
        cand_thread_post = @cand_thread_post
        has_table = false

        i = root_idx + 1
        while i <= root_end
          if removed_arr && removed_arr[i]
            i = subtree_end[i] + 1
            next
          end

          while top > 0 && i > s_end[top]
            code = s_code[top]
            my_id = s_my_id[top]
            has_breaker = s_brk[top]
            bad_a = s_bad_a[top]
            cnt_a = s_cnt_a[top]
            cnt_b = s_cnt_b[top]
            cnt_c = s_cnt_c[top]
            top -= 1
            if my_id >= 0
              cand_packed_a[my_id] = cnt_a
              cand_packed_b[my_id] = cnt_b
              cand_packed_c[my_id] = cnt_c
              is_para = if shared_para_keys
                          shared_para_keys[stats.equiv_key(cand_node_idx[my_id])]
                        else
                          code == 16 && !has_breaker
                        end
              fl_add = (is_para ? F_IS_PARA : 0) | (bad_a ? F_BAD_A : 0)
              cand_flags[my_id] |= fl_add if fl_add != 0
              cnt_a += ONE_P if is_para
              if code == 16
                s_brk[top] = true
              elsif code == 17
                s_brk[top] = true
                cnt_b += ONE_UL_OL
              elsif code == 18
                s_brk[top] = true
                cnt_c += ONE_TABLE
              elsif has_breaker
                s_brk[top] = true
              end
            elsif code == 20
              in_a_depth -= 1
              cnt_b += ONE_A
              s_brk[top] = true if has_breaker
            elsif code == 22
              s_brk[top] = true
            elsif has_breaker
              s_brk[top] = true
            end
            s_bad_a[top] = true if bad_a
            s_cnt_a[top] += cnt_a if cnt_a != 0
            s_cnt_b[top] += cnt_b if cnt_b != 0
            s_cnt_c[top] += cnt_c if cnt_c != 0
          end

          cname = names_arr[i] || (names_arr[i] = nodes[i].name)
          se = subtree_end[i]
          tc = tag_code[cname]
          if tc.nil?
            if has_thread && se > i
              node_i = nodes[i]
              if thread_post_at?(node_i, i, has_thread_known, thread_arr, classes_arr, ids_arr, has_anchors)
                nt = top + 1
                s_end[nt] = se
                s_code[nt] = 0
                s_flags[nt] = s_flags[top]
                s_tables[nt] = s_tables[top]
                s_post[nt] = node_i
                post_idx_map[node_i] = i
                s_cand[nt] = s_cand[top]
                s_my_id[nt] = -1
                s_brk[nt] = false
                s_bad_a[nt] = false
                s_cnt_a[nt] = 0
                s_cnt_b[nt] = 0
                s_cnt_c[nt] = 0
                top = nt
                i += 1
                next
              end
            end
            i += 1
            next
          end

          if tc < 16
            case tc
            when 1
              s_brk[top] = true
              s_cnt_a[top] += ONE_P
            when 2
              s_brk[top] = true
              s_cnt_a[top] += ONE_IMG
            when 3
              s_cnt_a[top] += ONE_LI
            when 4
              s_cnt_b[top] += ONE_INPUT unless Dom.task_checkbox?(nodes[i])
            when 5
              s_brk[top] = true
              s_cnt_b[top] += ONE_UL_OL
            when 6
              (headings ||= []) << i
              s_cnt_c[top] += ONE_H
            when 7
              s_cnt_c[top] += ONE_H
            when 8
              s_cnt_c[top] += ONE_EMBED
            when 9
              s_cnt_c[top] += ONE_PLAYER
            else
              s_brk[top] = true
            end
            if has_thread && se > i
              node_i = nodes[i]
              if thread_post_at?(node_i, i, has_thread_known, thread_arr, classes_arr, ids_arr, has_anchors)
                next_post = node_i
                post_idx_map[next_post] = i
                nt = top + 1
                s_end[nt] = se
                s_code[nt] = 0
                s_flags[nt] = s_flags[top]
                s_tables[nt] = s_tables[top]
                s_post[nt] = next_post
                s_cand[nt] = s_cand[top]
                s_my_id[nt] = -1
                s_brk[nt] = false
                s_bad_a[nt] = false
                s_cnt_a[nt] = 0
                s_cnt_b[nt] = 0
                s_cnt_c[nt] = 0
                top = nt
              end
            end
            i += 1
            next
          end

          if tc == 20
            if in_a_depth > 0
              s_bad_a[top] = true
            else
              ac = chars_arr[i]
              if ac && ac > 0
                alc = lchars_arr[i]
                if alc == 0 || (alc != ac && se > i && nodes[i]["href"].nil?)
                  s_bad_a[top] = true
                end
              end
            end
            if se == i
              s_cnt_b[top] += ONE_A
              i += 1
              next
            end
            in_a_depth += 1
            next_post = if has_thread && thread_post_at?(nodes[i], i, has_thread_known, thread_arr, classes_arr, ids_arr, has_anchors)
                          post_idx_map[nodes[i]] = i
                          nodes[i]
                        elsif has_thread
                          s_post[top]
                        end
            nt = top + 1
            s_end[nt] = se
            s_code[nt] = 20
            s_flags[nt] = s_flags[top] | F_IN_A
            s_tables[nt] = s_tables[top]
            s_post[nt] = next_post if has_thread
            s_cand[nt] = s_cand[top]
            s_my_id[nt] = -1
            s_brk[nt] = false
            s_bad_a[nt] = false
            s_cnt_a[nt] = 0
            s_cnt_b[nt] = 0
            s_cnt_c[nt] = 0
            top = nt
            i += 1
            next
          end

          if se == i
            if tc == 16
              s_brk[top] = true
              s_cnt_a[top] += ONE_P
            elsif tc <= 19
              node_i = nodes[i]
              is_thread = has_thread && (has_thread_known ? thread_arr[i] : !node_i[Dom::THREAD].nil?)
              is_post = is_thread && secondary_at?(node_i, i, classes_arr, ids_arr, has_anchors)
              id = cand_nodes.length
              cand_nodes << node_i
              cand_node_idx << i
              cand_packed_a << 0
              cand_packed_b << 0
              cand_packed_c << 0
              cand_parent << s_cand[top]
              fl = s_flags[top]
              if tc == 17
                fl |= F_IS_UL
                uls << id
                s_cnt_b[top] += ONE_UL_OL
                s_brk[top] = true
              elsif tc == 18
                fl |= F_IS_TABLE
                tables << id
                has_table = true
                s_cnt_c[top] += ONE_TABLE
                s_brk[top] = true
              else
                forms << id
              end
              if shared_para_keys && shared_para_keys[stats.equiv_key(i)]
                fl |= F_IS_PARA
                s_cnt_a[top] += ONE_P
              end
              if is_thread
                fl |= F_IS_THREAD
                if is_post
                  fl |= F_IS_POST
                elsif (cur_post = s_post[top])
                  cand_thread_post[id] = cur_post
                end
              end
              cand_flags << fl
              if (ot = s_tables[top])
                (cand_outer_tables ||= {})[id] = ot
              end
            elsif tc == 22
              s_brk[top] = true
            end
            i += 1
            next
          end

          in_fl = s_flags[top]
          otables = s_tables[top]
          parent_cand = s_cand[top]
          is_thread = has_thread && (has_thread_known ? thread_arr[i] : !nodes[i][Dom::THREAD].nil?)
          is_post = is_thread && secondary_at?(nodes[i], i, classes_arr, ids_arr, has_anchors)
          cur_post = has_thread ? s_post[top] : nil
          next_post = if is_post
                        post_idx_map[nodes[i]] = i
                        nodes[i]
                      else
                        cur_post
                      end

          if tc <= 19
            node_i = nodes[i]
            id = cand_nodes.length
            cand_nodes << node_i
            cand_node_idx << i
            cand_packed_a << 0
            cand_packed_b << 0
            cand_packed_c << 0
            cand_parent << parent_cand
            fl = in_fl
            if tc == 16
              divs << id
              next_tables = otables
            elsif tc == 17
              fl |= F_IS_UL
              uls << id
              next_tables = otables
            elsif tc == 18
              fl |= F_IS_TABLE
              tables << id
              has_table = true
              next_tables = otables ? [node_i, *otables] : [node_i]
            else
              forms << id
              next_tables = otables
            end
            if is_thread
              fl |= F_IS_THREAD
              if is_post
                fl |= F_IS_POST
              elsif cur_post
                cand_thread_post[id] = cur_post
              end
            end
            cand_flags << fl
            (cand_outer_tables ||= {})[id] = otables if otables
            next_cand = id
            next_fl = in_fl
          else
            id = -1
            next_cand = parent_cand
            next_tables = otables
            next_fl = tc == 23 ? (in_fl | F_IN_FIGURE) : (in_fl | F_IN_CODE)
          end

          nt = top + 1
          s_end[nt] = se
          s_code[nt] = tc
          s_flags[nt] = next_fl
          s_tables[nt] = next_tables
          s_post[nt] = next_post if has_thread
          s_cand[nt] = next_cand
          s_my_id[nt] = id
          s_brk[nt] = false
          s_bad_a[nt] = false
          s_cnt_a[nt] = 0
          s_cnt_b[nt] = 0
          s_cnt_c[nt] = 0
          top = nt
          i += 1
        end

        while top > 0
          code = s_code[top]
          my_id = s_my_id[top]
          has_breaker = s_brk[top]
          bad_a = s_bad_a[top]
          cnt_a = s_cnt_a[top]
          cnt_b = s_cnt_b[top]
          cnt_c = s_cnt_c[top]
          top -= 1
          if my_id >= 0
            cand_packed_a[my_id] = cnt_a
            cand_packed_b[my_id] = cnt_b
            cand_packed_c[my_id] = cnt_c
            is_para = if shared_para_keys
                        shared_para_keys[stats.equiv_key(cand_node_idx[my_id])]
                      else
                        code == 16 && !has_breaker
                      end
            fl_add = (is_para ? F_IS_PARA : 0) | (bad_a ? F_BAD_A : 0)
            cand_flags[my_id] |= fl_add if fl_add != 0
            cnt_a += ONE_P if is_para
            if code == 16
              s_brk[top] = true
            elsif code == 17
              s_brk[top] = true
              cnt_b += ONE_UL_OL
            elsif code == 18
              s_brk[top] = true
              cnt_c += ONE_TABLE
            elsif has_breaker
              s_brk[top] = true
            end
          elsif code == 20
            in_a_depth -= 1
            cnt_b += ONE_A
            s_brk[top] = true if has_breaker
          elsif code == 22
            s_brk[top] = true
          elsif has_breaker
            s_brk[top] = true
          end
          s_bad_a[top] = true if bad_a
          s_cnt_a[top] += cnt_a if cnt_a != 0
          s_cnt_b[top] += cnt_b if cnt_b != 0
          s_cnt_c[top] += cnt_c if cnt_c != 0
        end

        @headings = headings
        @cand_outer_tables = cand_outer_tables
        if has_table
          @has_table = true
          @root_has_table = true
        end

        true
      end

      def build_shared_para_keys(root_idx, root_end, stats)
        nodes = stats.nodes
        names_arr = stats.names_arr
        subtree_end = stats.subtree_end
        removed_arr = stats.removed_arr
        breakers = Dom::PARAGRAPH_BREAKERS

        order = []
        stack_end = []
        stack_idx = []
        i = root_idx + 1
        while i <= root_end
          if removed_arr && removed_arr[i]
            i = subtree_end[i] + 1
            next
          end
          while !stack_end.empty? && i > stack_end[-1]
            order << stack_idx.pop
            stack_end.pop
          end
          se = subtree_end[i]
          if se == i
            order << i
          else
            stack_idx << i
            stack_end << se
          end
          i += 1
        end
        order << stack_idx.pop until stack_idx.empty?
        order << root_idx

        breaks = Array.new(root_end + 2, false)
        para_keys = Array.new(root_end + 2, false)
        order.each do |idx|
          nm = names_arr[idx] || (names_arr[idx] = nodes[idx].name)
          k = stats.equiv_key(idx)
          se = subtree_end[idx]
          broken = false
          if se > idx
            c = idx + 1
            while c <= se
              if removed_arr && removed_arr[c]
                c = subtree_end[c] + 1
                next
              end
              cnm = names_arr[c] || (names_arr[c] = nodes[c].name)
              if breakers.include?(cnm) || breaks[stats.equiv_key(c)]
                broken = true
                break
              end
              c = subtree_end[c] + 1
            end
          end
          breaks[k] = broken
          para_keys[k] = true if nm == "p" || (nm == "div" && !broken)
        end
        para_keys
      end

      def thread_post_at?(node_i, idx, has_thread_known, thread_arr, classes_arr, ids_arr, has_anchors)
        (has_thread_known ? thread_arr[idx] : !node_i[Dom::THREAD].nil?) &&
          secondary_at?(node_i, idx, classes_arr, ids_arr, has_anchors)
      end

      def secondary_at?(node, idx, classes_arr, ids_arr, has_anchors)
        cl = classes_arr[idx]
        id = ids_arr[idx]
        if id.nil?
          id = node["id"]
          ids_arr[idx] = id || false
        elsif id == false
          id = nil
        end
        return false if cl.nil? && id.nil?

        name_id = id && (!has_anchors || !node.key?(Dom::ANCHOR)) ? id : nil
        Dom.secondary_signature?(name_id.nil? ? Dom.class_signature(cl) : Dom.signature_for(cl, name_id))
      end

      def on_remove(id)
        fl = @cand_flags[id]
        @cand_flags[id] = fl | F_REMOVED
        da = @cand_packed_a[id]
        da += ONE_P if (fl & F_IS_PARA) != 0
        db = @cand_packed_b[id]
        db += ONE_UL_OL if (fl & F_IS_UL) != 0
        dc = @cand_packed_c[id]
        dc += ONE_TABLE if (fl & F_IS_TABLE) != 0
        return if da == 0 && db == 0 && dc == 0

        pa = @cand_packed_a
        pb = @cand_packed_b
        pc = @cand_packed_c
        parents = @cand_parent
        flags = @cand_flags
        aid = parents[id]
        while aid >= 0
          if (flags[aid] & F_REMOVED) == 0
            pa[aid] -= da if da != 0
            pb[aid] -= db if db != 0
            pc[aid] -= dc if dc != 0
          end
          aid = parents[aid]
        end
      end

      def live?(id)
        flags = @cand_flags
        return false if (flags[id] & F_REMOVED) != 0

        parents = @cand_parent
        aid = parents[id]
        while aid >= 0
          return false if (flags[aid] & F_REMOVED) != 0

          aid = parents[aid]
        end
        true
      end
    end
  end
end
