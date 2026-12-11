# frozen_string_literal: true

module Nokodown
  class Boilerplate
    module CardGroups
      private

      def card_classes?(idx, node, raw_classes)
        classes = base_classes(raw_classes)
        @card_bases.any? { |base| (base - classes).empty? } && card_candidate?(idx, node)
      end

      def base_classes(classes)
        classes.to_s.split.reject { |token| token.include?("--") }
      end

      def prose_part_classes?(classes)
        classes.split.any? { |token| @prose_blocks.any? { |block| token.start_with?("#{block}_", "#{block}-") } }
      end

      def card_classes
        min_chars = @stats.chars_at(0) * CARD_RUN_SHARE
        min_chars_i = min_chars.ceil
        candidates = nil
        need_id = nil
        has_shared = !@stats.shared_cb_group.nil?
        @stats.class_groups.each do |classes, entry|
          packed = entry[0]
          next if packed < 0x3_0000_0000 || (!has_shared && (packed & 0xFFFF_FFFF) < min_chars_i)

          entry_k = raw_kind(classes, Thread.current[Dom::CLASS_SIGNATURES])
          if entry_k
            sig = entry_k[1]
            next if sig.match?(Patterns::PLACE)
            next if sig.match?(Patterns::OVERLAY) && sig.gsub(DRAWER, " ").match?(Patterns::NOISE)

            (candidates ||= {}.compare_by_identity)[classes] = []
          else
            (need_id ||= {}.compare_by_identity)[classes] = []
          end
        end
        return Set.new unless candidates || need_id

        if candidates.nil?
          @pending_need_id = need_id
          @card_min_chars = min_chars
          @card_bases_resolved = false
          @pending_need_id_match_cache = nil
          return Set.new
        end

        if need_id
          need_id.delete_if do |classes, _|
            sig = Dom.class_signature(classes)
            !sig.empty? && (sig.match?(Patterns::PLACE) ||
              (sig.match?(Patterns::OVERLAY) && sig.gsub(DRAWER, " ").match?(Patterns::NOISE)))
          end
          need_id = nil if need_id.empty?
        end

        nodes = @stats.nodes
        classes_arr = @stats.classes_arr
        removed_arr = @stats.removed_arr
        subtree_end = @stats.subtree_end
        has_anchors = @has_anchors
        len = nodes.size
        i = 1
        while i < len
          if removed_arr && removed_arr[i]
            i = subtree_end[i] + 1
            next
          end
          cl = classes_arr[i]
          if cl
            if (list = candidates[cl])
              list << i
            elsif need_id && (id_list = need_id[cl])
              node = nodes[i]
              id_list << i if node.key?("id") && (!has_anchors || !node.key?(Dom::ANCHOR))
            end
          end
          i += 1
        end
        cards = Set.new
        candidates.each do |classes, idxs|
          next if idxs.size < MIN_CARD_RUN || idxs.sum { |idx| @stats.chars_at(idx) } < min_chars

          matched = idxs.select { |idx| card_candidate?(idx, nodes[idx]) }
          matched.reject! { |idx| ancestor_with_class?(idx, classes) }
          if matched.size >= MIN_CARD_RUN && matched.sum { |idx| @stats.chars_at(idx) } >= min_chars
            cards << classes
          end
        end
        evaluate_need_id_cards(need_id, min_chars, cards) if need_id
        cards
      end

      def pending_need_id_matches?(raw_classes)
        cache = (@pending_need_id_match_cache ||= {}.compare_by_identity)
        cached = cache[raw_classes]
        return cached unless cached.nil?

        bases = (@pending_need_id_bases ||= @pending_need_id.keys.map { |cl| base_classes(cl) })
        cb = nil
        matched = false
        j = 0
        blen = bases.size
        while j < blen
          base = bases[j]
          if base.empty?
            matched = true
            break
          end
          if raw_classes.include?(base[0])
            cb ||= base_classes(raw_classes)
            if (base - cb).empty?
              matched = true
              break
            end
          end
          j += 1
        end
        cache[raw_classes] = matched
      end

      def resolve_pending_need_id
        @card_bases_resolved = true
        need_id = @pending_need_id
        need_id.delete_if do |classes, _|
          sig = Dom.class_signature(classes)
          !sig.empty? && (sig.match?(Patterns::PLACE) ||
            (sig.match?(Patterns::OVERLAY) && sig.gsub(DRAWER, " ").match?(Patterns::NOISE)))
        end
        return if need_id.empty?

        nodes = @stats.nodes
        classes_arr = @stats.classes_arr
        removed_arr = @stats.removed_arr
        subtree_end = @stats.subtree_end
        has_anchors = @has_anchors
        len = nodes.size
        i = 1
        while i < len
          if removed_arr && removed_arr[i]
            i = subtree_end[i] + 1
            next
          end
          cl = classes_arr[i]
          if cl && (id_list = need_id[cl])
            node = nodes[i]
            id_list << i if node.key?("id") && (!has_anchors || !node.key?(Dom::ANCHOR))
          end
          i += 1
        end
        cards = Set.new
        evaluate_need_id_cards(need_id, @card_min_chars, cards)
        return if cards.empty?

        @card_classes.merge(cards)
        @card_bases = @card_classes.map { |cl| base_classes(cl) }
      end

      def evaluate_need_id_cards(need_id, min_chars, cards)
        nodes = @stats.nodes
        need_id.each do |classes, idxs|
          next if idxs.size < MIN_CARD_RUN || idxs.sum { |idx| @stats.chars_at(idx) } < min_chars

          matched = idxs.select do |idx|
            node = nodes[idx]
            id = node["id"]
            next false unless id
            next false unless Patterns.might_be_noise_raw?(id)

            id_sig = Dom.signature_of(id)
            !id_sig.empty? && @class_kind[id_sig] && card_candidate?(idx, node)
          end
          next if matched.size < MIN_CARD_RUN

          matched.reject! { |idx| ancestor_with_class?(idx, classes) }
          if matched.size >= MIN_CARD_RUN && matched.sum { |idx| @stats.chars_at(idx) } >= min_chars
            cards << classes
          end
        end
      end

      def ancestor_with_class?(idx, classes)
        classes_arr = @stats.classes_arr
        parent_idx = @stats.parent_idx
        p = parent_idx[idx]
        while p > 0
          return true if classes_arr[p] == classes

          p = parent_idx[p]
        end
        ancestor = @body
        while ancestor
          return true if ancestor.element? && ancestor["class"] == classes

          ancestor = ancestor.parent
        end
        false
      end

      # Menus repeat their items too, so a run named after a place is never
      # content, and neither is a run of cookie categories or dialogs.
      def card_candidate?(idx, node)
        return false if (@shielded_int && @shielded_int[idx]) || !furniture_class?(idx, node)
        return false if Dom.signature(node).match?(Patterns::PLACE) || Dom.signature(node).match?(Patterns::OVERLAY)

        !chrome_element?(idx, node) && !chrome_role?(idx, node)
      end
    end
    include CardGroups
  end
end
