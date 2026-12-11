# frozen_string_literal: true

module Nokodown
  class ContainerCheck
    # Evaluates candidate containers against the counts in TreeIndex.
    class IndexedChecker
      include SharedChecks

      def initialize(root, content_length, tree, stats:, strict_ws: false)
        @root = root
        @half_limit = content_length * 0.5
        @half_limit_floor = @half_limit.floor
        @tree = tree
        @memo = { root: root }
        @has_table = tree.has_table
        @has_thread = tree.has_thread
        @cand_nodes = tree.cand_nodes
        @cand_packed_a = tree.cand_packed_a
        @cand_packed_b = tree.cand_packed_b
        @cand_packed_c = tree.cand_packed_c
        @cand_flags = tree.cand_flags
        @cand_outer_tables = tree.cand_outer_tables
        @cand_parent = tree.cand_parent
        @cand_thread_post = tree.cand_thread_post
        @post_idx_map = tree.post_idx_map
        @cand_node_idx = tree.cand_node_idx
        @table_verdicts = nil
        @table_holders = nil
        @post_lengths = nil
        @stats_nodes = stats.nodes
        @stats_names = stats.names_arr
        @stats_se = stats.subtree_end
        @stats_obj = stats
        @chars_arr = stats.chars_arr
        @lchars_arr = stats.lchars_arr
        @classes_arr = stats.classes_arr
        @ids_arr = (stats.ids_arr ||= Array.new(stats.nodes.size))
        @frag_anc = stats.frag_anc
        @strict_ws = strict_ws
        @has_anchors = stats.has_anchors != false
        @cw_nil = {}.compare_by_identity
        @cw_player = {}.compare_by_identity
      end

      def remove?(id)
        fl = @cand_flags[id]
        return false if (fl & TreeIndex::F_IN_CODE) != 0

        @id = id
        @node = @cand_nodes[id]
        @flags = fl
        @ca = @cand_packed_a[id]
        @cb = @cand_packed_b[id]
        @cc = @cand_packed_c[id]
        @raw_content = nil
        @text = nil
        @list = nil
        @link_density = nil
        @embeds = nil

        @fidx = @cand_node_idx[id]
        c = @chars_arr[@fidx]
        @c = c || -1
        @lc = c ? @lchars_arr[@fidx] : -1

        return false if majority? || (@has_thread && forum_post?)

        if @has_table
          otables = @cand_outer_tables && @cand_outer_tables[id]
          return false if data_table_involved?(otables)
        end

        w = cleaning_weight
        return true if w.negative?
        return false if player?

        want = if suspicious?(w) && !image_gallery?
                 true
               else
                 c = @c
                 if c == 0 || (@strict_ws && (c < 2 || c > 13 || ((AD_LEN_MASK >> c) & 1) == 0))
                   false
                 else
                   ad_or_loading_word?
                 end
               end
        return false unless want
        return false if (@c < 0 || @c >= 10) && raw_content.count(",") >= 10
        return false if video_embed?

        true
      end

      def forget(id)
        if @has_table
          fl = @cand_flags[id]
          otables = @cand_outer_tables && @cand_outer_tables[id]
          has_inner_table = ((@cand_packed_c[id] >> TreeIndex::BC_TABLE) & TreeIndex::MASK_15) > 0
          if (fl & TreeIndex::F_IS_TABLE) != 0 || otables || has_inner_table
            @table_verdicts = nil
            @table_holders = nil
          end
        end
        @tree.on_remove(id)
        @post_lengths = nil if @has_thread && (@cand_flags[id] & TreeIndex::F_IS_THREAD) != 0
      end

      private

      def cleaning_weight
        ignore = PLAYER_CLASS if player?
        total = 0
        cl = @classes_arr[@fidx]
        if cl && !cl.empty?
          cache = ignore ? @cw_player : @cw_nil
          cw = cache[cl]
          if cw.nil?
            cw = Scorer.cleaning_value_weight(cl, ignore)
            cache[cl] = cw
          end
          total += cw
        end
        id = @ids_arr[@fidx]
        if id.nil?
          id = @node["id"]
          @ids_arr[@fidx] = id || false
        end
        if id && !id.empty?
          idw = Scorer.cleaning_value_weight(id, ignore)
          total += idw if idw != 0 && (!@has_anchors || !@node.key?(Dom::ANCHOR))
        end
        total
      end

      def text_empty?
        return @c == 0 if @c >= 0 && (@c == 0 || @strict_ws)

        @text ? @text.empty? : blank_content?(raw_content)
      end

      def majority?
        if @c >= 0
          return false if @c == 0 || (2 * @c - 1) <= @half_limit_floor
          return true if @strict_ws && @c > @half_limit
        end
        raw = raw_content
        return false if raw.bytesize <= @half_limit
        return true if Dom.squishes_longer?(raw, @half_limit_floor)

        text.length > @half_limit
      end

      def player?
        ((@cc >> TreeIndex::BC_PLAYER) & TreeIndex::MASK_15) > 0
      end

      def video_embed?
        return true if player?
        return false if ((@cc >> TreeIndex::BC_EMBED) & TreeIndex::MASK_15) == 0

        @embeds ||= @node.css_impl(EMBEDS)
        has_video_embed?(@embeds)
      end

      def ad_or_loading_word?
        return false if @c == 0 || (@strict_ws && (@c < 2 || @c > 13 || ((AD_LEN_MASK >> @c) & 1) == 0))
        return false if Dom.squishes_longer?(raw_content, 16)

        t = text
        !t.empty? && (t.match?(AD_WORDS) || t.match?(LOADING_WORDS))
      end

      def ld_bounds_ok?
        @strict_ws && @c >= 0 && (@flags & TreeIndex::F_BAD_A) == 0 && !(@frag_anc && @frag_anc[@fidx])
      end

      def link_density_gt?(threshold)
        return @link_density > threshold if @link_density

        if @strict_ws && @c >= 0 && (@flags & TreeIndex::F_BAD_A) == 0
          return false if @c == 0

          if @frag_anc && @frag_anc[@fidx]
            lc_hi = @lc + 1e-6
            lc_lo = @lc > 1e-6 ? @lc - 1e-6 : 0.0
          else
            return false if @lc == 0.0

            lc_hi = lc_lo = @lc
          end
          return false if 2.0 * lc_hi <= threshold * @c
          return true if lc_lo > threshold * (2 * @c - 1)

          tlen = text.length
          return false if tlen == 0 || 2.0 * lc_hi <= threshold * tlen
          return true if lc_lo > threshold * tlen
        end
        link_density > threshold
      end

      def link_density_pos?
        return @link_density.positive? if @link_density
        return @c > 0 && @lc > 0.0 if ld_bounds_ok?
        if @strict_ws && @c >= 0 && (@flags & TreeIndex::F_BAD_A) == 0 && @frag_anc && @frag_anc[@fidx]
          return false if @c == 0
          return true if @lc > 1e-6
        end

        link_density.positive?
      end

      def suspicious?(weight)
        ca = @ca
        cb = @cb
        cc = @cc
        imgs = (ca >> TreeIndex::BA_IMG) & TreeIndex::MASK_20
        paras = ca & TreeIndex::MASK_20
        return true if (@flags & TreeIndex::F_IN_FIGURE) == 0 && imgs > 1 && paras.fdiv(imgs) < 0.5

        lis = (ca >> TreeIndex::BA_LI) & TreeIndex::MASK_20
        return true if lis > 100 && lis - 100 > paras && !list?

        inputs = (cb >> TreeIndex::BB_INPUT) & TreeIndex::MASK_20
        return true if inputs > 0 && inputs > paras / 3

        has_a = (cb & TreeIndex::MASK_20) > 0
        if has_a && (imgs == 0 || imgs > 2) && (@flags & TreeIndex::F_IN_FIGURE) == 0 &&
           !(@strict_ws && @c >= 25) &&
           (@c == 0 || (@c > 0 && 2 * @c - 1 < 25) || (!Dom.squishes_longer?(raw_content, 24) && text.length < 25)) &&
           !list? && heading_density < 0.9 && link_density_pos?
          return true
        end

        if has_a
          if weight < 25
            if ld_bounds_ok? && (@c == 0 || @lc == 0.0 || 2.0 * @lc <= 0.2 * @c)
            elsif !list? && link_density_gt?(0.2)
              return true
            end
          elsif link_density_gt?(0.5)
            return true
          end
        end

        emb_cnt = (cc >> TreeIndex::BC_EMBED) & TreeIndex::MASK_15
        return true if emb_cnt > 1 || (emb_cnt == 1 && !(@strict_ws && @c >= 75) &&
          (@c == 0 || (@c > 0 && 2 * @c - 1 < 75) || (!Dom.squishes_longer?(raw_content, 74) && text.length < 75)))

        # PARAGRAPH_BREAKERS is a subset of TEXTISH_NAMES, so any non-blank text
        # is either own text or inside a TEXTISH descendant.
        imgs == 0 && text_empty?
      end

      def list?
        return @list unless @list.nil?
        return @list = true if (@flags & TreeIndex::F_IS_UL) != 0

        has_lists = ((@cb >> TreeIndex::BB_UL_OL) & TreeIndex::MASK_20) > 0
        @list = has_lists && list_density > 0.9
      end

      def heading_density
        return 0.0 if ((@cc >> TreeIndex::BC_H) & TreeIndex::MASK_15) == 0 || text_empty?

        density(HEADINGS)
      end

      def link_density
        return @link_density if @link_density
        return @link_density = 0.0 if text_empty?

        nodes = @stats_nodes
        names = @stats_names
        chars = @chars_arr
        lchars = @lchars_arr
        se_arr = @stats_se
        rem = @stats_obj.removed_arr
        frag_anc = @frag_anc
        no_outer_a = (@flags & TreeIndex::F_IN_A) == 0 && (@flags & TreeIndex::F_BAD_A) == 0
        j = @fidx + 1
        end_j = se_arr[@fidx]
        linked = 0.0
        terms = frag_anc && frag_anc[@fidx] ? [] : nil
        in_a_end = -1
        while j <= end_j
          if rem && rem[j]
            j = se_arr[j] + 1
            next
          end
          if names[j] == "a"
            cc = chars[j]
            if cc != 0
              anchor = nodes[j]
              c = anchor.content
              unless c.empty?
                len = Dom.squish!(c).length
                if len > 0
                  if no_outer_a && j > in_a_end && lchars[j] == cc && !(frag_anc && frag_anc[j])
                    if terms
                      terms << len.to_f
                    else
                      linked += len
                    end
                  else
                    href = anchor["href"]
                    w = href && href.getbyte(0) == 35 ? Stats::FRAGMENT_LINK_WEIGHT : 1.0
                    if terms
                      terms << (len * w)
                    else
                      linked += len * w
                    end
                  end
                end
              end
            end
            ae = se_arr[j]
            in_a_end = ae if ae > in_a_end
          end
          j += 1
        end
        linked = terms.sum.to_f if terms
        @link_density = linked / text.length
      end

      def list_density
        return 0.0 if text_empty?

        nodes = @stats_nodes
        names = @stats_names
        chars = @chars_arr
        se_arr = @stats_se
        rem = @stats_obj.removed_arr
        j = @fidx + 1
        end_j = se_arr[@fidx]
        sum = 0
        while j <= end_j
          if rem && rem[j]
            j = se_arr[j] + 1
            next
          end
          nm = names[j]
          if (nm == "ul" || nm == "ol") && chars[j] != 0
            c = nodes[j].content
            sum += Dom.squish!(c).length unless c.empty?
          end
          j += 1
        end
        sum.fdiv(text.length)
      end

      def image_gallery?
        imgs = (@ca >> TreeIndex::BA_IMG) & TreeIndex::MASK_20
        lis = (@ca >> TreeIndex::BA_LI) & TreeIndex::MASK_20
        return false unless imgs == lis
        if (@flags & TreeIndex::F_IS_UL) == 0 && ((@cb >> TreeIndex::BB_UL_OL) & TreeIndex::MASK_20) == 0
          return false
        end

        list? && single_element_items?
      end

      def data_table_involved?(outer_tables)
        is_table = (@flags & TreeIndex::F_IS_TABLE) != 0
        has_inner = ((@cc >> TreeIndex::BC_TABLE) & TreeIndex::MASK_15) > 0
        return false unless is_table || outer_tables || has_inner
        return true if is_table && data_table?(@node)
        return true if has_inner && holders_of_data_tables[@id]

        outer_tables ? outer_tables.any? { |table| data_table?(table) } : false
      end

      def holders_of_data_tables
        return @table_holders if @table_holders

        holders = {}
        cand_nodes = @cand_nodes
        parents = @cand_parent
        @tree.tables.each do |tid|
          next unless @tree.live?(tid)
          next unless data_table?(cand_nodes[tid])

          holders[tid] = true
          aid = parents[tid]
          while aid >= 0
            break if holders[aid]

            holders[aid] = true
            aid = parents[aid]
          end
        end
        @table_holders = holders
      end

      def data_table?(table)
        verdicts = (@table_verdicts ||= {}.compare_by_identity)
        v = verdicts[table]
        return v unless v.nil?

        verdicts[table] = Tables.data_table?(table)
      end

      def forum_post?
        return false if (@flags & TreeIndex::F_IS_THREAD) == 0
        return true if (@flags & TreeIndex::F_IS_POST) != 0

        post = @cand_thread_post && @cand_thread_post[@id]
        return false unless post

        if @c >= 0 && @strict_ws &&
           @stats_obj.shared_cb_group.nil? && @stats_obj.keyless_idxs.nil?
          pidx = @post_idx_map && @post_idx_map[post]
          pc = pidx ? (@chars_arr[pidx] || -1) : -1
          if pc > 0
            return false if (2 * @c - 1) < pc * POST_BODY_SHARE
            return true if @c >= (2 * pc - 1) * POST_BODY_SHARE
          end
        end
        plen = post_length(post)
        if @c >= 0
          return plen == 0 if @c == 0
          return false if (2 * @c - 1) < plen * POST_BODY_SHARE
          return true if @strict_ws && @c >= plen * POST_BODY_SHARE
        end
        text.length >= plen * POST_BODY_SHARE
      end

      def post_length(post)
        if @stats_obj.shared_cb_group || @stats_obj.keyless_idxs
          @stats_obj.ensure_all_keys! if @stats_obj.lazy_keys
          lengths = (@post_lengths ||= {})
          return lengths[Dom.key(post)] ||= Dom.text(post).length
        end
        lengths = (@post_lengths ||= {}.compare_by_identity)
        lengths[post] ||= Dom.text(post).length
      end
    end
  end
end
