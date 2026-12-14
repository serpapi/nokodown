# frozen_string_literal: true

module Nokodown
  # Character and link counts for every element under a root, computed in one
  # pass. Counts are non-whitespace characters, so indentation and line breaks
  # in the source do not skew them.
  class Stats
    class Index
      def initialize
        @nodes = nil
        @classes_arr = nil
        @names_arr = nil
        @ids_arr = nil
        @chars_arr = nil
        @lchars_arr = nil
        @subtree_end = nil
        @parent_idx = nil
        @frag_anc = nil
        @removed_arr = nil
        @class_groups = nil
        @heading_indices = nil
        @surviving_el_count = nil
        @shared_cb_group = nil
        @shared_groups = nil
        @main_indices = nil
        @article_indices = nil
        @landmark_indices = nil
        @role_main_indices = nil
        @img_indices = nil
        @thread_arr = nil
        @has_picture = false
        @has_anchors = nil
        @lazy_keys = false
        @keyless_idxs = nil
        @shared_member_idxs = nil
        @shared_member_gids = nil
        @shared_member_gid_map = nil
        @shared_group_live_count = nil
        @shared_group_winner = nil
        @shared_group_order = nil
        @shared_group_pos = nil
        @outer_ancestor_keys = nil
        @node_index_map = nil
      end

      attr_accessor :nodes, :classes_arr, :names_arr, :ids_arr, :chars_arr, :lchars_arr,
                    :subtree_end, :parent_idx, :frag_anc, :removed_arr, :class_groups,
                    :heading_indices, :surviving_el_count, :shared_cb_group, :shared_groups,
                    :main_indices, :article_indices, :landmark_indices,
                    :role_main_indices, :img_indices, :thread_arr, :has_picture,
                    :has_anchors, :lazy_keys, :keyless_idxs,
                    :shared_member_idxs, :shared_member_gids, :shared_member_gid_map,
                    :shared_group_live_count, :shared_group_winner, :shared_group_order, :shared_group_pos,
                    :outer_ancestor_keys, :node_index_map
    end
    FRAGMENT_LINK_WEIGHT = 0.3
    HELD = 16
    # Subtrees up to this size resolve direct text from node.content; larger
    # ones scan direct text siblings so deep trees stay linear.
    DISC_LIMIT = 2000
    TEXT_NODE = Nokolexbor::Node::TEXT_NODE
    CDATA_NODE = Nokolexbor::Node::CDATA_SECTION_NODE
    ELEMENT_NODE = Nokolexbor::Node::ELEMENT_NODE
    COMMENT_NODE = Nokolexbor::Node::COMMENT_NODE
    LANDMARK_MARK = { "H" => "MH", "MH" => "MH", "A" => "MA", "MA" => "MA", "S" => "MS", "MS" => "MS" }.freeze
    PRESCAN_MARKS = {
      "H" => [1, false], "A" => [2, false], "S" => [3, false],
      "L" => [nil, true],
      "MH" => [1, true], "MA" => [2, true], "MS" => [3, true]
    }.freeze
    HIDDEN_WS_BYTES = [9, 10, 11, 12, 13, 32].freeze
    HIDDEN_WS_LUT = Array.new(256, false).tap { |a| HIDDEN_WS_BYTES.each { |b| a[b] = true } }.freeze
    HIDDEN_CORES5 = %w[hidde d-non sr-on scree nvisi print w-for].freeze
    HIDDEN_PAIR_TBL = Array.new(256).tap do |tbl|
      add = lambda do |b0, b1, delta, b3|
        sub = (tbl[b1] ||= Array.new(256))
        cur = sub[b0]
        sub[b0] = cur ? cur + [delta, b3] : [delta, b3]
      end
      HIDDEN_CORES5.each do |core|
        4.times do |off|
          delta = off == 3 ? -2 : 1
          b3 = off == 3 ? core.getbyte(2) : core.getbyte(off + 2)
          add.call(core.getbyte(off), core.getbyte(off + 1), delta, b3)
        end
      end
      HIDDEN_WS_BYTES.each { |wb| add.call(wb, 104, 1, 105) }
      [[104, 105, 1, 100], [105, 100, 1, 101], [100, 101, -2, 105]].each do |b0, b1, delta, b3|
        add.call(b0, b1, delta, b3)
      end
    end.freeze

    attr_reader :has_keyless, :has_template
    attr_reader :index
    attr_accessor :shared_keys, :doc_numbered, :streamed_placed, :streamed_parents, :unnumbered_nodes

    attr_reader :nodes, :classes_arr, :names_arr, :chars_arr, :lchars_arr,
                :subtree_end, :parent_idx, :class_groups, :lazy_keys
    attr_reader :shared_cb_group, :shared_group_winner, :keyless_idxs

    def names_arr=(v)
      @names_arr = v
      @index.names_arr = v if @index
    end
    def ids_arr; @index&.ids_arr; end
    def ids_arr=(v); @index.ids_arr = v if @index; end
    def frag_anc; @index&.frag_anc; end
    def removed_arr; @index&.removed_arr; end
    def removed_arr=(v); @index.removed_arr = v if @index; end
    def heading_indices; @index&.heading_indices; end
    def surviving_el_count; @index&.surviving_el_count; end
    def shared_groups; @index&.shared_groups; end
    def shared_member_gid_map; @index&.shared_member_gid_map; end
    def main_indices; @index&.main_indices; end
    def article_indices; @index&.article_indices; end
    def landmark_indices; @index&.landmark_indices; end
    def role_main_indices; @index&.role_main_indices; end
    def img_indices; @index&.img_indices; end
    def thread_arr; @index&.thread_arr; end
    def thread_arr=(v); @index.thread_arr = v if @index; end
    def has_picture; @index&.has_picture; end
    def has_anchors; @index&.has_anchors; end
    def has_anchors=(v); @index.has_anchors = v if @index; end
    def outer_ancestor_keys; @index&.outer_ancestor_keys; end

    # Maps indexed DOM nodes to their index position in O(1), built lazily
    # when a streamed page needs random-access node-to-index lookup.
    def node_index_map
      index = @index
      return nil unless index

      map = index.node_index_map
      return map if map

      ensure_all_keys! if index.lazy_keys
      map = Dom::NodeMap.new
      nodes = index.nodes
      i = 0
      len = nodes.size
      while i < len
        map[nodes[i]] = i
        i += 1
      end
      index.node_index_map = map
    end

    def indexed?
      @indexed
    end

    # Maps an element index to its Dom.key equivalence class: -1 for keyless
    # nodes, the shared group representative for shared copies, or idx itself.
    def equiv_key(idx)
      keyless = @keyless_idxs
      return -1 if keyless && keyless[idx]

      scg = @shared_cb_group
      scg ? (scg[idx] || idx) : idx
    end

    def initialize(root, collect_classes: false, assign_keys: false, indexed: false,
                   has_template: nil, preprocessor: nil, overwrite_keys: false,
                   lazy_keys: false)
      @root = root
      @collect_classes = collect_classes
      @capture_index = indexed
      @known_has_template = has_template
      @pre = preprocessor
      @overwrite_keys = overwrite_keys
      @want_lazy_keys = lazy_keys && !preprocessor.nil?
      @doc_numbered = false
      @streamed_placed = false
      @streamed_parents = nil
      @unnumbered_nodes = false
      @index = nil
      @nodes = @classes_arr = @names_arr = @chars_arr = @lchars_arr = nil
      @subtree_end = @parent_idx = @class_groups = nil
      @lazy_keys = false
      @shared_cb_group = @shared_group_winner = @keyless_idxs = nil
      if @pre
        assign_and_measure_fused
      elsif assign_keys || indexed
        assign_and_measure(write_keys: assign_keys)
      else
        @indexed = false
        measure_all
      end
    end

    def release_index!
      @index = nil
      @nodes = @classes_arr = @names_arr = @chars_arr = @lchars_arr = nil
      @subtree_end = @parent_idx = @class_groups = nil
      @lazy_keys = false
      @shared_cb_group = @shared_group_winner = @keyless_idxs = nil
      @indexed = false
    end

    # Called when a later pass writes a new attribute through a later copy of a
    # shared formatting element, unlinking the key from that group's attribute
    # list so later lookups treat those copies as keyless.
    def drop_shared_group!(gid)
      index = @index
      return unless index && index.shared_groups

      members = index.shared_groups.delete(gid)
      return unless members

      keyless = (index.keyless_idxs ||= (@keyless_idxs = {}))
      gid_map = index.shared_member_gid_map
      members.each do |c|
        keyless[c] = true
        gid_map.delete(c) if gid_map
      end
      index.shared_groups = nil if index.shared_groups.empty?
      @has_keyless = true
      if index.shared_groups
        index.shared_group_live_count&.delete(gid)
        index.shared_group_winner&.delete(gid)
        index.shared_group_order&.delete(gid)
        index.shared_group_pos&.delete(gid)
        scg = index.shared_cb_group
        if scg
          members.each { |c| scg.delete(c) }
          clear_shared_cb_if_empty!(index)
        end
      else
        clear_shared_eff!(index)
      end
      @shared_keys = !index.shared_groups.nil?
    end

    def write_attr_indexed(idx, attr_name, value)
      index = @index
      node = index.nodes[idx]
      node[attr_name] = value
      probe_key = index.lazy_keys ? Dom::FUSED_KEY : Dom::KEY
      sg = index.shared_groups
      if sg
        return if node.key?(probe_key)

        gid = (scg = index.shared_cb_group) && scg[idx]
        gid ||= (gid_map = index.shared_member_gid_map) && gid_map[idx]
        if gid
          drop_shared_group!(gid)
          return
        end
      end
      return if index.lazy_keys || node.key?(probe_key)

      (index.keyless_idxs ||= (@keyless_idxs = {}))[idx] = true
      @has_keyless = true
    end

    def fused?
      !@pre.nil?
    end

    def live_index?(idx)
      index = @index
      removed_arr = index.removed_arr
      return true unless removed_arr

      parent_idx = index.parent_idx
      p = idx
      while p > 0
        return false if removed_arr[p]

        p = parent_idx[p]
      end
      true
    end

    def outer_ancestor_has_unkeyed?
      outer_keys = @index&.outer_ancestor_keys
      return !@root.parent.nil? && @root.parent.type == ELEMENT_NODE unless outer_keys

      anc = @root.parent
      while anc && anc.type == ELEMENT_NODE
        return true if anc[Dom::KEY].nil?

        anc = anc.parent
      end
      false
    end

    # Indices in the body whose current Dom::KEY matches a pre-existing key on
    # an element ancestor above @root (such as <html>). Returns nil when no
    # outer ancestor carries a key.
    def outer_ancestor_matched_indices
      index = @index
      outer_keys = index&.outer_ancestor_keys
      return nil unless outer_keys

      nodes = index.nodes
      keyless = index.keyless_idxs
      sg = index.shared_groups
      gid_map = index.shared_member_gid_map
      lazy = index.lazy_keys
      key_attr = Dom::KEY
      matched = nil
      unless @write_keys
        outer_set = outer_keys.each_with_object({}) { |kv, h| h[kv] = true }
        nodes.each_with_index do |n, i|
          next if keyless && keyless[i]

          kv = n[key_attr]
          (matched ||= {})[i] = true if kv && outer_set[kv]
        end
        return matched
      end
      outer_keys.each do |kv|
        idx = index_for_key(kv)
        next unless idx && idx < nodes.size
        next if keyless && keyless[idx]

        if sg && gid_map && (gid = gid_map[idx]) && (members = sg[gid])
          if lazy || nodes[gid][key_attr] == kv
            matched ||= {}
            members.each { |m| matched[m] = true }
          end
        elsif lazy || nodes[idx][key_attr] == kv
          (matched ||= {})[idx] = true
        end
      end
      matched
    end

    def chars_at(idx)
      scg = @shared_cb_group
      eff = scg && (gid = scg[idx]) ? @shared_group_winner[gid] : idx
      @chars_arr[eff].to_f
    end

    def text_chars_at(idx)
      scg = @shared_cb_group
      eff = scg && (gid = scg[idx]) ? @shared_group_winner[gid] : idx
      (@chars_arr[eff] - @lchars_arr[eff]).to_f
    end

    def link_density_at(idx)
      scg = @shared_cb_group
      eff = scg && (gid = scg[idx]) ? @shared_group_winner[gid] : idx
      total = @chars_arr[eff]
      total == 0 ? 0.0 : @lchars_arr[eff].to_f / total
    end

    def ensure_all_keys!
      index = @index
      return unless index && index.lazy_keys

      index.lazy_keys = false
      @lazy_keys = false
      nodes = index.nodes
      return unless nodes

      removed_arr = index.removed_arr
      subtree_end = index.subtree_end
      keyless = index.keyless_idxs
      sg = index.shared_groups
      key_attr = Dom::KEY
      key_strings = Dom::KEY_STRINGS
      if sg
        fused_key = Dom::FUSED_KEY
        gid_map = index.shared_member_gid_map
        sg.keys.each do |gid|
          members = sg[gid]
          orig = nodes[gid]
          if orig.key?(fused_key)
            first_live = members.find { |c| live_index?(c) }
            if first_live
              target = nodes[first_live]
              target.remove_attribute(fused_key)
              target[key_attr] = key_strings[first_live] || first_live.to_s.freeze
            else
              orig.remove_attribute(fused_key)
            end
          else
            sg.delete(gid)
            keyless = (index.keyless_idxs ||= (@keyless_idxs = {}))
            members.each do |c|
              keyless[c] = true
              gid_map.delete(c) if gid_map
            end
            index.shared_group_live_count&.delete(gid)
            index.shared_group_winner&.delete(gid)
            index.shared_group_order&.delete(gid)
            index.shared_group_pos&.delete(gid)
            @has_keyless = true
            scg = index.shared_cb_group
            if scg
              members.each { |c| scg.delete(c) }
            end
          end
        end
        index.shared_groups = nil if sg.empty?
        if index.shared_groups
          clear_shared_cb_if_empty!(index)
        else
          clear_shared_eff!(index)
        end
        @shared_keys = !index.shared_groups.nil?
      end
      len = nodes.size
      i = 1
      while i < len
        if removed_arr && removed_arr[i]
          i = subtree_end[i] + 1
          next
        end
        nodes[i][key_attr] = key_strings[i] || i.to_s.freeze unless keyless && keyless[i]
        i += 1
      end
    end

    # Removes the nodes from the tree, leaving the counts a new Stats of the
    # root would make for every element still in it. Only the elements
    # around the nodes are counted again, each from its children in order,
    # so every sum adds the same numbers in the same order. The counts of
    # the removed elements stay, but no element in the tree has their keys.
    # A walk up from a removed node stops at an ancestor an earlier walk
    # cleared, as everything above it was cleared then too. The ancestor is
    # matched by node, not by key: a page can give <html> any key.
    def remove(nodes)
      return self if nodes.empty?

      if @index
        ensure_all_keys!
        release_index!
        nodes.each(&:remove)
        @recent = @places = @listed = nil
        @collect_classes = false
        return measure_all
      end

      cleared = {}
      nodes.each do |node|
        ancestor = node.parent
        while ancestor
          if ancestor.type == ELEMENT_NODE
            key = Dom.key(ancestor)
            break if key && cleared[key] == ancestor

            @counts.delete(key)
            cleared[key] = ancestor if key
          end
          ancestor = ancestor.parent
        end
        node.remove
      end
      @recent = @places = @listed = nil
      @collect_classes = false
      @shared_keys ? measure_all : recount(@root, 0.0)
      self
    end

    # Removes disjoint indexed subtrees and updates ancestor counts in place.
    def remove_indexed(indices, nodes_to_remove)
      return self if indices.empty?

      index = @index
      removed_arr = (index.removed_arr ||= Array.new(index.nodes.size))
      chars_arr = index.chars_arr
      lchars_arr = index.lchars_arr
      parent_idx = index.parent_idx
      frag_anc = index.frag_anc
      j = 0
      rlen = indices.size
      while j < rlen
        idx = indices[j]
        removed_arr[idx] = true
        dc = chars_arr[idx]
        dlc = lchars_arr[idx]
        nodes_to_remove[j].remove
        if dc != 0 || dlc != 0
          subtract_ancestors(parent_idx[idx], dc, dlc, chars_arr, lchars_arr, parent_idx, frag_anc)
        end
        j += 1
      end
      had_shared = !@shared_cb_group.nil?
      update_shared_groups_in_ranges!(indices) if index.shared_groups
      @counts = nil if @counts && had_shared
      @recent = @places = @listed = nil
      @collect_classes = false
      self
    end

    # Removes one indexed node inside root_idx and updates ancestor counts up
    # to root_idx, optionally recording undo state so the subtree can be restored.
    def remove_pruned(idx, node, root_idx, undo_log: nil, saved_counts: nil)
      index = @index
      removed_arr = (index.removed_arr ||= Array.new(index.nodes.size))
      return if removed_arr[idx]

      parent_idx = index.parent_idx
      nodes = index.nodes
      removed_arr[idx] = true
      if undo_log
        pd = parent_idx[idx]
        undo_log.push(idx, node, pd >= 0 ? nodes[pd] : node.parent, node.next_sibling)
      end
      node.remove

      # Do not subtract twice when an ancestor was already removed.
      p = parent_idx[idx]
      while p >= root_idx
        if removed_arr[p]
          update_shared_groups_in_removed_range!(idx, index.subtree_end[idx]) if index.shared_groups
          return
        end
        break if p == root_idx

        p = parent_idx[p]
      end

      had_shared = !@shared_cb_group.nil?
      update_shared_groups_in_removed_range!(idx, index.subtree_end[idx]) if index.shared_groups
      @counts = nil if @counts && had_shared

      chars_arr = index.chars_arr
      dc = chars_arr[idx]
      return if dc.nil?

      lchars_arr = index.lchars_arr
      dlc = lchars_arr[idx]
      return if dc == 0 && dlc == 0

      subtract_ancestors(parent_idx[idx], dc, dlc, chars_arr, lchars_arr, parent_idx, index.frag_anc,
                         root_idx, saved_counts)
    end

    # Reattaches nodes removed through remove_pruned and restores ancestor counts.
    def undo_pruned!(undo_log, saved_counts)
      index = @index
      if saved_counts
        chars_arr = index.chars_arr
        lchars_arr = index.lchars_arr
        saved_counts.each do |p, v|
          chars_arr[p] = v[0]
          lchars_arr[p] = v[1]
        end
      end
      removed_arr = index.removed_arr
      restored = index.shared_groups ? [] : nil
      i = undo_log.size - 4
      while i >= 0
        idx = undo_log[i]
        node = undo_log[i + 1]
        par = undo_log[i + 2]
        nxt = undo_log[i + 3]
        removed_arr[idx] = nil if idx && removed_arr
        restored << idx if restored && idx
        if nxt
          nxt.add_previous_sibling(node)
        elsif par
          par.add_child(node)
        end
        i -= 4
      end
      had_shared = !@shared_cb_group.nil?
      update_shared_groups_in_ranges!(restored) if restored && !restored.empty?
      @counts = nil if @counts && had_shared
      return if index.lazy_keys || undo_log.empty?

      nodes = index.nodes
      se = index.subtree_end
      keyless = index.keyless_idxs
      key_attr = Dom::KEY
      key_strings = Dom::KEY_STRINGS
      j = 0
      while j < undo_log.size
        ridx = undo_log[j]
        if ridx
          k = ridx
          kend = se[ridx]
          while k <= kend
            if removed_arr && removed_arr[k]
              k = se[k] + 1
              next
            end
            if !(keyless && keyless[k]) && !nodes[k].key?(key_attr)
              nodes[k][key_attr] = key_strings[k] || k.to_s.freeze
            end
            k += 1
          end
        end
        j += 4
      end
    end

    # Writing an attribute through a copy of a misnested formatting element
    # can drop a link target as well as a key, so the elements without a key
    # are counted again when next asked.
    def forget_keyless
      @recent = @places = @listed = nil
      self
    end

    def chars(node)
      counts(node)[0]
    end

    def link_chars(node)
      counts(node)[1]
    end

    def text_chars(node)
      c, lc = counts(node)
      c - lc
    end

    def link_density(node)
      total, lc = counts(node)
      total.zero? ? 0.0 : lc / total
    end

    private

    def index_for_key(key)
      idx = key.to_i
      idx if idx >= 0 && (key == Dom::KEY_STRINGS[idx] || key == idx.to_s)
    end

    def subtract_ancestors(parent, dc, dlc, chars_arr, lchars_arr, parent_idx, frag_anc,
                           stop_at = 0, saved_counts = nil)
      while parent >= stop_at
        pc = chars_arr[parent]
        break if pc.nil?

        plc = lchars_arr[parent]
        saved_counts[parent] = [pc, plc] if saved_counts && !saved_counts.key?(parent)
        nc = pc - dc
        nlc = plc - dlc
        if frag_anc && frag_anc[parent]
          nlc = 0 if nlc < 1e-9
          if nlc >= nc - 1e-9
            nlc = nc
          elsif (nlc - nlc.round).abs < 1e-9
            nlc = nlc.round
          end
        elsif nlc == 0
          nlc = 0
        elsif nlc >= nc
          nlc = nc
        end
        chars_arr[parent] = nc
        lchars_arr[parent] = nlc
        break if parent == stop_at

        parent = parent_idx[parent]
      end
    end

    def lookup_key(key)
      if (chars_arr = @chars_arr)
        if (idx = index_for_key(key)) && !chars_arr[idx].nil?
          scg = @shared_cb_group
          if scg && (gid = scg[idx])
            eff = @shared_group_winner[gid]
            return [chars_arr[eff].to_f, @lchars_arr[eff].to_f]
          end
          if @index && @index.shared_groups && !live_index?(idx)
            gid = @index.shared_member_gid_map&.[](idx)
            if gid
              winners = @shared_group_winner
              win = winners && winners[gid]
              return [chars_arr[win].to_f, @lchars_arr[win].to_f] if win

              return @counts && @counts[key]
            end
          end
          return [chars_arr[idx].to_f, @lchars_arr[idx].to_f]
        end
      end
      @counts && @counts[key]
    end

    def counts(node)
      key = Dom.key(node)
      return keyless(node) unless key

      value = lookup_key(key)
      return value unless value.nil?

      @counts ||= {}
      @stored ||= 0
      measure(node, inherited_link_weight(node))
    end

    # Copies of a misnested formatting element share one attribute list,
    # and an attribute written through one copy can drop another's key. An
    # element without a key is counted as the walk from the root counts it,
    # link and all, and nothing is stored under a key for it. Its counts are
    # held until #remove or #forget_keyless, so asking about it again, or
    # about an element around it, does not count it again.
    #
    # Nodes cannot be hashed, so counts are held in lists and found by
    # node. An element asked about again soon is found in the list for its
    # source position, which keeps only its HELD most recently used.
    # Positions restart in every fragment the page parses (each <noscript>),
    # so elements elsewhere can push it out of that list. It is then found
    # at its place: the key of its nearest ancestor with one, how many
    # elements without a key lie between, and its position. Sibling
    # fragments, and copies of a misnested ancestor, which share its key,
    # can put any number of elements at one place, so a place lists them
    # all and pushes none out. So an element in the tree is counted once.
    # link_weight is the element's own, and key and depth its place, when
    # known.
    def keyless(node, link_weight = nil, key = nil, depth = nil)
      position = node.source_location
      recent = (@recent ||= {})[position] ||= []
      entry = held(recent, node)
      return entry[1] if entry

      key, depth = keyless_above(node) unless depth
      places = (@places ||= {})[key] ||= {}
      # Two places sharing a number would only share a list.
      list = places[(position << 32) | depth] ||= []
      entry = at_place(list, node)
      unless entry
        entry = [node, unstored(node, link_weight || link_weight_for(node, inherited_link_weight(node)), key, depth + 1)]
        list << entry
      end
      hold(recent, entry)
      entry[1]
    end

    # The entry for node in the list of its place, if held. A place lists
    # every element asked about there and pushes none out. A short list
    # keeps the most recently used last; a longer one keeps its order and
    # is searched by Listed.
    def at_place(list, node)
      if list.size <= Listed::FINE
        held(list, node)
      else
        ((@listed ||= {}.compare_by_identity)[list] ||= Listed.new(list, node.document)).find(node)
      end
    end

    # Finds an element in a long list of entries, which only grows. Elements
    # are mostly asked about in document order, one way or the other, so one
    # is first looked for beside the last one found. The entries are also
    # put in NodeSets of a COARSE and of a FINE run of them, which compare
    # nodes in C: they tell which run holds the element, and only that FINE
    # run is compared in Ruby. So no search walks the tree. A search costs
    # under a nanosecond per entry; an element not yet listed is looked for
    # in every run, so listing n elements at one place costs about n * n / 2
    # of those, a quarter of a second for 24,000.
    class Listed
      FINE = 32
      COARSE = 1024

      def initialize(entries, document)
        @entries = entries
        @document = document
        @fine = []
        @coarse = []
        @indexed = 0
        @last = 0
      end

      def find(node)
        last = @last
        index =
          if near?(last, node) then last
          elsif near?(last + 1, node) then last + 1
          elsif last.positive? && near?(last - 1, node) then last - 1
          else search(node)
          end
        return unless index

        @last = index
        @entries[index]
      end

      private

      def near?(index, node)
        entry = @entries[index]
        entry && entry[0] == node
      end

      def search(node)
        index_entries
        coarse = @coarse.index { |nodes| nodes.include?(node) }
        return unless coarse

        runs = COARSE / FINE
        fine = coarse * runs + @fine[coarse * runs, runs].index { |nodes| nodes.include?(node) }
        first = fine * FINE
        first + @entries[first, FINE].index { |other, _| other == node }
      end

      # Puts the entries listed since the last search in NodeSets.
      def index_entries
        indexed = @indexed
        while indexed < @entries.size
          @coarse << Nokolexbor::NodeSet.new(@document) if (indexed % COARSE).zero?
          @fine << Nokolexbor::NodeSet.new(@document) if (indexed % FINE).zero?
          node = @entries[indexed][0]
          @coarse.last << node
          @fine.last << node
          indexed += 1
        end
        @indexed = indexed
      end
    end

    # The entry for node, moved to the end as the most recently used.
    def held(list, node)
      index = list.rindex { |other, _| other == node }
      return unless index

      entry = list.delete_at(index)
      list << entry
      entry
    end

    def hold(list, entry)
      list.shift if list.size >= HELD
      list << entry
    end

    # The key of the nearest ancestor with one, and how many elements
    # without a key lie between.
    def keyless_above(node)
      depth = 0
      ancestor = node.parent
      while ancestor && ancestor.type == ELEMENT_NODE
        key = Dom.key(ancestor)
        return [key, depth] if key

        depth += 1
        ancestor = ancestor.parent
      end
      [nil, depth]
    end

    def measure_all
      @counts = {}
      @stored = 0
      @has_keyless = false
      @has_template = @known_has_template.nil? ? !@root.at_css_impl("template").nil? : @known_has_template
      measure(@root, 0.0)
      @shared_keys = @stored != @counts.size
      self
    end

    # Assigns Dom::KEY attributes, measures character and link counts, and
    # records the pre-order element index in one walk. Falls back to
    # measure_all when an element already carries a key.
    def assign_and_measure(write_keys: true)
      @has_keyless = false
      @c = 0
      @lc = 0.0
      @key_idx = 0
      @write_keys = write_keys
      @saw_existing_key = write_keys && !@overwrite_keys && @root.key?(Dom::KEY)
      @root[Dom::KEY] = "0" if write_keys
      @counts = nil
      index = Index.new
      index.class_groups = @collect_classes ? {} : nil
      index.chars_arr = [0]
      index.lchars_arr = [0]
      index.nodes = [@root]
      index.classes_arr = [@root["class"]&.freeze]
      index.subtree_end = [0]
      index.parent_idx = [-1]
      index.names_arr = (@overwrite_keys || !write_keys) ? [@root.name] : nil
      index.img_indices = (@overwrite_keys || !write_keys) ? [] : nil
      index.lazy_keys = false
      if !write_keys && @root[Dom::KEY].nil?
        (index.keyless_idxs ||= {})[0] = true
        @has_keyless = true
      end
      attach_index(index)
      @has_template = @known_has_template.nil? ? !@root.at_css_impl("template").nil? : @known_has_template
      @seen_fmt_keys = write_keys ? nil : {}
      @detached_fmt = nil
      assign_measure_indexed(@root, 0.0, 0, index)
      if @saw_existing_key
        release_index!
        measure_all
      else
        resolve_detached_fmt(index) if @detached_fmt
        recompute_shared_eff_idx! if index.shared_groups
        index.outer_ancestor_keys = read_outer_ancestor_keys
        @shared_keys = !index.shared_groups.nil?
        @indexed = true
      end
      self
    end

    def read_outer_ancestor_keys
      keys = nil
      anc = @root.parent
      while anc && anc.type == ELEMENT_NODE
        kv = anc[Dom::KEY]
        (keys ||= []) << kv if kv
        anc = anc.parent
      end
      keys
    end

    def assign_measure_indexed(node, link_weight, node_idx, index)
      chars = 0
      link_chars = 0
      has_frag = false
      groups = index.class_groups
      key_strings = Dom::KEY_STRINGS
      key_attr = Dom::KEY
      nodes = index.nodes
      classes_arr = index.classes_arr
      subtree_end = index.subtree_end
      chars_arr = index.chars_arr
      lchars_arr = index.lchars_arr
      parent_idx = index.parent_idx
      has_template = @has_template
      write_keys = @write_keys
      overwrite = @overwrite_keys
      names_arr = index.names_arr
      img_indices = index.img_indices
      class_intern = (overwrite || !write_keys) ? (@class_intern ||= {}) : nil
      seen_fmt_keys = @seen_fmt_keys
      formatting = Dom::FORMATTING
      ascii_ws = Dom::ASCII_WHITESPACE
      uni_ws = Dom::WHITESPACE

      child = node.child
      while child
        type = child.type
        if type == ELEMENT_NODE
          cname = child.name
          names_arr[@key_idx + 1] = cname if names_arr
          shared_orig = nil
          if write_keys
            if child.key?(key_attr)
              kv = child[key_attr]
              if (ki = kv.to_i) > 0 && ki <= @key_idx && (orig = nodes[ki]) &&
                 kv == (key_strings[ki] || ki.to_s) && formatting.include?(cname)
                child[key_attr] = "X"
                if orig[key_attr] == "X"
                  child[key_attr] = kv
                  shared_orig = ki
                else
                  child[key_attr] = kv
                  @saw_existing_key = true unless overwrite
                end
              elsif !overwrite
                @saw_existing_key = true
              end
            end
          else
            ek = child[key_attr]
            if ek.nil?
              (index.keyless_idxs ||= (@keyless_idxs = {}))[@key_idx + 1] = true
              @has_keyless = true
            elsif formatting.include?(cname)
              if (orig_idx = seen_fmt_keys[ek])
                shared_orig = orig_idx
              else
                seen_fmt_keys[ek] = @key_idx + 1
              end
            end
          end
          n = (@key_idx += 1)
          child[key_attr] = key_strings[n] || n.to_s.freeze if write_keys
          if write_keys && shared_orig.nil? && formatting.include?(cname) && child[key_attr].nil?
            (@detached_fmt ||= []) << n
          end
          record_shared_copy(index, shared_orig, n) if shared_orig
          nodes[n] = child
          parent_idx[n] = node_idx
          img_indices << n if img_indices && cname == "img"
          if has_template && cname == "template"
            child_chars = 0
            chars_arr[n] = 0
            lchars_arr[n] = 0
            subtree_end[n] = n
          else
            child_weight = if cname == "a" && (href = child["href"])
                             href.start_with?("#") ? FRAGMENT_LINK_WEIGHT : 1.0
                           else
                             link_weight
                           end
            if child.first_element_child.nil? && (child_weight == 0.0 || child_weight == 1.0)
              s = child.content
              child_chars = if s.empty?
                              0
                            elsif s.ascii_only?
                              s.bytesize - s.count(ascii_ws)
                            else
                              s.length - s.count(uni_ws)
                            end
              chars_arr[n] = child_chars
              lchars_arr[n] = child_weight == 1.0 ? child_chars : 0
              subtree_end[n] = n
              chars += child_chars
              link_chars += child_chars if child_weight == 1.0
            else
              assign_measure_indexed(child, child_weight, n, index)
              child_chars = @c
              chars += child_chars
              if @hf
                link_chars = link_chars.to_f if link_chars.is_a?(Integer)
                link_chars += @lc
                has_frag = true
              else
                link_chars += @lc
              end
            end
          end
          if groups
            classes = child["class"]
            if classes
              entry = groups[classes]
              if entry
                entry[0] += 0x1_0000_0000 + child_chars
                classes_arr[n] = entry[1]
              else
                frozen_cl = classes.freeze
                groups[frozen_cl] = [0x1_0000_0000 + child_chars, frozen_cl]
                classes_arr[n] = frozen_cl
              end
            else
              classes_arr[n] = nil
            end
          elsif class_intern
            classes = child["class"]
            classes_arr[n] = classes ? (class_intern[classes] || (class_intern[classes.freeze] = classes)) : nil
          end
        elsif type == TEXT_NODE || type == CDATA_NODE
          s = child.content
          count = if s.empty?
                    0
                  elsif s.ascii_only?
                    s.bytesize - s.count(ascii_ws)
                  else
                    s.length - s.count(uni_ws)
                  end
          if count > 0
            chars += count
            if link_weight == 1.0
              link_chars += count
            elsif link_weight != 0.0
              link_chars = link_chars.to_f if link_chars.is_a?(Integer)
              link_chars += count * link_weight
              has_frag = true
            end
          end
        end
        child = child.next_sibling
      end
      @c = chars
      @lc = link_chars
      @hf = has_frag
      (index.frag_anc ||= {})[node_idx] = true if has_frag
      chars_arr[node_idx] = chars
      lchars_arr[node_idx] = link_chars
      subtree_end[node_idx] = @key_idx
      nil
    end

    def record_shared_copy(index, shared_orig, idx)
      scg = (index.shared_cb_group ||= (@shared_cb_group = {}))
      sg = (index.shared_groups ||= {})
      gid_map = (index.shared_member_gid_map ||= {})
      gid = scg[shared_orig] || (scg[shared_orig] = shared_orig)
      scg[idx] = gid
      gid_map[shared_orig] = gid
      gid_map[idx] = gid
      (sg[gid] ||= [shared_orig]) << idx
    end

    # A formatting copy whose attribute tail was detached by an earlier pass
    # cannot attach a new key until a later live copy writes one; link it to
    # its shared group or mark it keyless after the walk finishes.
    def resolve_detached_fmt(index)
      nodes = index.nodes
      key_attr = Dom::KEY
      len = nodes.size
      relinked = false
      @detached_fmt.each do |idx|
        kv = nodes[idx][key_attr]
        if kv.nil?
          (index.keyless_idxs ||= (@keyless_idxs = {}))[idx] = true
          @has_keyless = true
        else
          ki = kv.to_i
          if ki > 0 && ki < len && ki != idx && nodes[ki][key_attr] == kv
            record_shared_copy(index, ki, idx)
            relinked = true
          end
        end
      end
      index.shared_groups.each_value(&:sort!) if relinked && index.shared_groups
      @detached_fmt = nil
    end

    def recompute_shared_eff_idx!
      index = @index
      sg = index.shared_groups
      unless sg
        clear_shared_eff!(index)
        return
      end

      se = index.subtree_end
      index.shared_cb_group = @shared_cb_group = nil
      pairs = []
      gid_map = {}
      live_counts = index.shared_group_live_count = {}
      winners = index.shared_group_winner = @shared_group_winner = {}
      orders = index.shared_group_order = {}
      positions = index.shared_group_pos = {}
      sg.each do |gid, members|
        members.each do |c|
          pairs << [c, gid]
          gid_map[c] = gid
        end
        orders[gid] = members.sort_by { |c| [-se[c], c] }
        refresh_shared_group!(index, gid, members, se, live_counts, winners, orders, positions)
      end
      pairs.sort_by!(&:first)
      index.shared_member_idxs = pairs.map(&:first)
      index.shared_member_gids = pairs.map(&:last)
      index.shared_member_gid_map = gid_map
    end

    def clear_shared_eff!(index)
      index.shared_cb_group = nil
      index.shared_member_idxs = nil
      index.shared_member_gids = nil
      index.shared_member_gid_map = nil
      index.shared_group_live_count = nil
      index.shared_group_winner = nil
      index.shared_group_order = nil
      index.shared_group_pos = nil
      @shared_cb_group = nil
      @shared_group_winner = nil
    end

    def clear_shared_cb_if_empty!(index)
      if index.shared_cb_group && index.shared_cb_group.empty?
        index.shared_cb_group = nil
        @shared_cb_group = nil
      end
    end

    def update_shared_groups_in_ranges!(indices)
      index = @index
      sg = index.shared_groups
      return unless sg

      m_idxs = index.shared_member_idxs
      return recompute_shared_eff_idx! unless m_idxs

      se = index.subtree_end
      m_gids = index.shared_member_gids
      mlen = m_idxs.size
      touched = nil
      indices.each do |lo|
        hi = se[lo]
        pos = m_idxs.bsearch_index { |c| c >= lo }
        next unless pos

        while pos < mlen && m_idxs[pos] <= hi
          (touched ||= {})[m_gids[pos]] = true
          pos += 1
        end
      end
      return unless touched

      refresh_shared_groups!(index, touched)
    end

    def update_shared_groups_in_removed_range!(lo, hi)
      index = @index
      sg = index.shared_groups
      return unless sg

      m_idxs = index.shared_member_idxs
      live_counts = index.shared_group_live_count
      winners = index.shared_group_winner
      orders = index.shared_group_order
      positions = index.shared_group_pos
      return recompute_shared_eff_idx! unless m_idxs && live_counts && winners && orders && positions

      pos = m_idxs.bsearch_index { |c| c >= lo }
      return unless pos

      m_gids = index.shared_member_gids
      mlen = m_idxs.size
      scg = index.shared_cb_group
      scg_changed = false
      while pos < mlen && m_idxs[pos] <= hi
        c = m_idxs[pos]
        gid = m_gids[pos]
        if sg[gid] && (scg&.key?(c) || winners[gid] == c)
          if scg
            scg.delete(c)
            scg_changed = true
          end
          lc = live_counts[gid] - 1
          live_counts[gid] = lc
          if lc <= 0
            winners.delete(gid)
            positions[gid] = orders[gid].size
          else
            if winners[gid] == c
              order = orders[gid]
              olen = order.size
              p = positions[gid] + 1
              p += 1 while p < olen && !live_index?(order[p])
              positions[gid] = p
              if p < olen
                winners[gid] = order[p]
              else
                winners.delete(gid)
              end
            end
            if lc == 1 && scg
              win = winners[gid]
              scg.delete(win) if win
              scg_changed = true
            end
          end
        end
        pos += 1
      end
      clear_shared_cb_if_empty!(index) if scg_changed
    end

    def refresh_shared_groups!(index, touched)
      sg = index.shared_groups
      se = index.subtree_end
      live_counts = (index.shared_group_live_count ||= {})
      winners = (index.shared_group_winner ||= (@shared_group_winner = {}))
      orders = (index.shared_group_order ||= {})
      positions = (index.shared_group_pos ||= {})
      touched.each_key do |gid|
        members = sg[gid]
        next unless members

        refresh_shared_group!(index, gid, members, se, live_counts, winners, orders, positions)
      end
      clear_shared_cb_if_empty!(index)
    end

    def refresh_shared_group!(index, gid, members, se, live_counts, winners, orders, positions)
      order = (orders[gid] ||= members.sort_by { |c| [-se[c], c] })
      live_count = 0
      winner = nil
      win_pos = order.size
      order.each_with_index do |c, oi|
        next unless live_index?(c)

        if live_count == 0
          winner = c
          win_pos = oi
        end
        live_count += 1
      end
      live_counts[gid] = live_count
      positions[gid] = win_pos
      if winner
        winners[gid] = winner
      else
        winners.delete(gid)
      end
      scg = index.shared_cb_group
      if live_count < 2
        if scg
          order.each { |c| scg.delete(c) }
        end
      else
        scg ||= (index.shared_cb_group = @shared_cb_group = {})
        order.each do |c|
          if live_index?(c)
            scg[c] = gid
          else
            scg.delete(c)
          end
        end
      end
    end

    def attach_index(index)
      @index = index
      @nodes = index.nodes
      @classes_arr = index.classes_arr
      @names_arr = index.names_arr
      @chars_arr = index.chars_arr
      @lchars_arr = index.lchars_arr
      @subtree_end = index.subtree_end
      @parent_idx = index.parent_idx
      @class_groups = index.class_groups
      @lazy_keys = index.lazy_keys
      @shared_cb_group = index.shared_cb_group
      @shared_group_winner = index.shared_group_winner
      @keyless_idxs = index.keyless_idxs
    end

    def hidden_attr_code_for(node)
      return 1 if node.key?("hidden")
      return 2 if node["aria-hidden"] == "true"
      return 3 if (st = node["style"]) && st.match?(Preprocessor::HIDDEN_STYLE)

      nil
    end

    def landmark_attr_for?(node)
      return true if node["role"] == "main"
      return false unless (ip = node["itemprop"])

      ip.include?("articleBody") && ip.split(Dom::HTML_WS).include?("articleBody")
    end

    def fragment_leaf_link_chars(node, child_chars, child_weight)
      gc = node.child
      return child_chars * child_weight unless gc && gc.next_sibling

      child_lc = 0.0
      while gc
        gt = gc.type
        child_lc += Dom.char_count(gc.content) * child_weight if gt == TEXT_NODE || gt == CDATA_NODE
        gc = gc.next_sibling
      end
      child_lc
    end

    def measure(node, link_weight)
      chars = 0.0
      link_chars = 0.0
      child = node.child
      while child
        type = child.type
        if type == TEXT_NODE || type == CDATA_NODE
          count = Dom.char_count(child.content)
          chars += count
          link_chars += count * link_weight
        elsif type == ELEMENT_NODE
          child_chars, child_link_chars = measure(child, link_weight_for(child, link_weight))
          chars += child_chars
          link_chars += child_link_chars
        end
        child = child.next_sibling
      end
      store(node, chars, link_chars)
    end

    # As measure counts node, storing nothing under a key. key and depth are
    # the place of a child without a key, when node has none either.
    def unstored(node, link_weight, key = nil, depth = nil)
      chars = 0.0
      link_chars = 0.0
      child = node.child
      while child
        type = child.type
        if type == TEXT_NODE || type == CDATA_NODE
          count = Dom.char_count(child.content)
          chars += count
          link_chars += count * link_weight
        elsif type == ELEMENT_NODE
          child_weight = link_weight_for(child, link_weight)
          child_chars, child_link_chars =
            if Dom.key(child)
              unstored(child, child_weight)
            elsif depth
              keyless(child, child_weight, key, depth)
            else
              keyless(child, child_weight, Dom.key(node), 0)
            end
          chars += child_chars
          link_chars += child_link_chars
        end
        child = child.next_sibling
      end
      [chars, link_chars]
    end

    # As measure counts node, reading the counts it still has.
    def recount(node, link_weight)
      chars = 0.0
      link_chars = 0.0
      child = node.child
      while child
        type = child.type
        if type == TEXT_NODE || type == CDATA_NODE
          count = Dom.char_count(child.content)
          chars += count
          link_chars += count * link_weight
        elsif type == ELEMENT_NODE
          key = Dom.key(child)
          child_chars, child_link_chars = (key && @counts[key]) || recount(child, link_weight_for(child, link_weight))
          chars += child_chars
          link_chars += child_link_chars
        end
        child = child.next_sibling
      end
      store(node, chars, link_chars)
    end

    def store(node, chars, link_chars)
      counts = [chars, link_chars]
      key = Dom.key(node)
      unless key
        @has_keyless = true
        return counts
      end

      @counts[key.freeze] = counts
      @stored += 1
      counts
    end

    def link_weight_for(node, inherited)
      href = node["href"]
      return inherited unless href && node.name == "a"

      href.start_with?("#") ? FRAGMENT_LINK_WEIGHT : 1.0
    end

    def inherited_link_weight(node)
      ancestor = node.parent
      while ancestor
        return link_weight_for(ancestor, 0.0) if ancestor.type == ELEMENT_NODE && ancestor.name == "a" && ancestor["href"]

        ancestor = ancestor.parent
      end
      0.0
    end
  end
end
