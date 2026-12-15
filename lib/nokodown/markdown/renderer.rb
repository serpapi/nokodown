# frozen_string_literal: true

module Nokodown
  module Markdown
    Block = Struct.new(:kind, :text, :level)

    # Turns DOM nodes into Markdown blocks. Runs of inline content become
    # paragraphs; block elements are rendered by tag.
    class Renderer
      SEPARATOR_LINE = /\A\s*([-=_*~])\1{2,}\s*\z/.freeze
      SEPARATOR_LINE_MULTI = /^[ \t\f\v\r]*([-=_*~])\1{2,}[ \t\f\v\r]*$/.freeze
      HEADING_PREFIX = [nil, "# ", "## ", "### ", "#### ", "##### ", "###### "].map(&:freeze).freeze
      GLYPHS = "•·▪◦‣►▶▸➤→■●○"
      # A run of glyphs (●●●○○) is a rating, not a bullet.
      BULLET_GLYPH = /\A(?:[#{GLYPHS}](?![#{GLYPHS}])|[-–—](?=\s))\s*/.freeze
      # Any symbols before a space can be an item's marker (+ and - in pros
      # and cons, ✓ and ✗), not only the glyphs that are stripped.
      LEADING_SYMBOLS = /\A[^\p{L}\p{N}\s]+(?=\s)/.freeze
      # Native players, each a link of its own.
      MEDIA = Set.new(%w[video audio]).freeze
      # Elements rendered as a whole, whose blocks depend on all of their
      # content (a list's spacing, a table's grid). Any other element only
      # lays its children's blocks end to end.
      WHOLE = Set.new(%w[h1 h2 h3 h4 h5 h6 ul ol menu dir li blockquote pre code table dl hr iframe video audio summary a]).freeze
      VOID_INLINE = Set.new(%w[br img wbr input]).freeze
      BLOCK_OR_MEDIA = (Dom::BLOCK | MEDIA).freeze
      NON_TEXT_PRODUCERS = Set.new(%w[img hr iframe video audio input math q]).freeze

      # budget: stop once about this many characters are rendered, between
      # two blocks that do not belong to one element rendered as a whole, so
      # the blocks are the start of what rendering everything gives.
      def initialize(urls, images: true, links: true, redundant_images: {}, budget: nil,
                     unique_keys: false, stats: nil)
        @inline = Inline.new(urls, images: images, links: links, redundant_images: redundant_images)
        @links = links
        @contains_block = {}
        @unique_keys = unique_keys
        @budget = budget
        @rendered = 0
        @whole = 0
        @spent = false
        @cut = false
        @table_cells = 0
        if stats && stats.indexed?
          @stats = stats
          @f_nodes = stats.nodes
          @f_names = stats.names_arr
          @f_chars = stats.chars_arr
          @f_parent = stats.parent_idx
          @f_sub_end = stats.subtree_end
          @f_removed = stats.removed_arr
          @f_has_tmpl = stats.has_template
          @f_shared_cb = stats.shared_cb_group
          @f_keyless = stats.keyless_idxs
          @lazy_keys = stats.lazy_keys
          if @f_shared_cb && (sg = stats.shared_groups)
            key_attr = @lazy_keys ? Dom::FUSED_KEY : Dom::KEY
            @f_shared_key_gid = {}
            sg.each do |gid, members|
              first_live = members.find { |c| @f_shared_cb[c] }
              next unless first_live

              k = @f_nodes[first_live][key_attr]
              @f_shared_key_gid[k] = gid if k
            end
          else
            @f_shared_key_gid = nil
          end
          @inline.use_stats(stats)
        else
          @stats = nil
          @f_keyless = nil
          @lazy_keys = false
          @f_shared_key_gid = nil
        end
      end

      def render(nodes, root_indices: nil)
        blocks = []
        if @stats
          f_nodes = @f_nodes
          f_names = @f_names
          nodes.each_with_index do |node, r_i|
            break @cut = true if @spent

            idx = -1
            if root_indices && r_i < root_indices.size
              ri = root_indices[r_i]
              idx = ri if ri && ri >= 0 && f_nodes[ri] == node
            end
            if idx < 0
              k = Dom.key(node)
              idx = k ? k.to_i : -1
            end
            if idx >= 0 && f_nodes[idx] == node
              nm = f_names[idx]
              if element_block_level_at?(idx, node, nm)
                append_block(node, nm, blocks, idx)
              else
                append_children_blocks(node, blocks, idx)
              end
            elsif block_level?(node)
              append_block(node, node.name, blocks)
            else
              append_children_blocks(node, blocks)
            end
          end
          return blocks
        end

        nodes.each do |node|
          break @cut = true if @spent

          if block_level?(node)
            append_block(node, node.name, blocks)
          else
            append_children_blocks(node, blocks)
          end
        end
        blocks
      end

      # The blocks of a data table's cell. A table in it is written in the
      # cell's text, which escapes its pipes once for the outer table.
      def table_cell_blocks(cell, idx = nil)
        @table_cells += 1
        children_blocks(cell, idx)
      ensure
        @table_cells -= 1
      end

      def in_table_cell?
        @table_cells.positive?
      end

      # Whether content was left out once the budget ran out.
      def cut?
        @cut
      end

      # The children are read one at a time through the sibling pointers, so
      # a budget that runs out early leaves the rest of them unread.
      def children_blocks(node, idx = nil)
        blocks = []
        if idx
          append_children_blocks(node, blocks, idx)
          return blocks
        end
        if @stats
          idx = node_index(node)
          if idx >= 0
            append_children_blocks(node, blocks, idx)
            return blocks
          end
        end
        append_children_blocks(node, blocks)
        blocks
      end

      def append_children_blocks(node, blocks, idx = nil)
        if idx
          se = @f_sub_end[idx]
          if @budget.nil?
            return blocks if @f_chars[idx] == 0 && zero_char_inert?(idx, se)
            return append_leaf_blocks(node, blocks) if se == idx

            if @f_names[idx] == "p" && !contains_block_or_code_at?(idx)
              piece = @inline.render_children(node, false, idx)
              append_text_paragraphs(piece.frozen? ? +piece : piece, blocks) unless piece.empty?
              return blocks
            end
            return blocks if !@f_shared_cb && !@f_has_tmpl && se > idx && append_children_elements(idx, se, blocks)
          end
        end

        child = node.child
        return blocks if child.nil?

        sib = child.next_sibling
        if sib.nil?
          type = child.type
          if type == Stats::TEXT_NODE || type == Stats::CDATA_NODE
            if @spent && @whole.zero?
              @cut = true
              return blocks
            end
            raw = child.content
            unless Text.ascii_blank?(raw)
              piece = Text.render_text!(raw)
              append_text_paragraphs(piece, blocks) unless piece.empty?
            end
            return blocks
          end
        end

        out = nil
        backslash_fence = false
        item = nil
        item_name = nil
        running = nil
        inline = @inline
        if idx
          f_names = @f_names
          f_sub_end = @f_sub_end
          f_rem = @f_removed
          next_k = idx + 1
        end
        use_first_sib = true
        while child
          break @cut = true if @spent && @whole.zero?

          type = child.type
          if type == Stats::TEXT_NODE || type == Stats::CDATA_NODE
            raw = child.content
            item = nil
            if out.nil?
              unless Text.ascii_blank?(raw)
                piece = Text.render_text!(raw)
                unless piece.empty?
                  out = piece
                  backslash_fence = false
                end
              end
            else
              piece = Text.render_text!(raw)
              unless piece.empty?
                inline.append(out, piece, backslash_fence)
                backslash_fence = false
              end
            end
          elsif type == Stats::ELEMENT_NODE
            if idx
              next_k = f_sub_end[next_k] + 1 while next_k <= se && f_rem && f_rem[next_k]
              cur_k = next_k
              next_k = f_sub_end[cur_k] + 1
              cname = f_names[cur_k]
              is_block = element_block_level_at?(cur_k, child, cname)
            else
              cur_k = nil
              cname = child.name
              is_block = element_block_level?(child, cname)
            end
            if is_block
              if out
                append_text_paragraphs(out, blocks)
                out = nil
                backslash_fence = false
              end
              item = nil
              append_block(child, cname, blocks, cur_k)
            else
              piece = inline.element_piece(child, cname, cur_k)
              unless piece.empty?
                if out.nil?
                  out = piece.frozen? ? +piece : piece
                else
                  if item && inline.separate_items?(item, item_name, child, cname)
                    running = inline.running_text?(child.parent) if running.nil?
                    out << " " unless running
                  end
                  inline.append(out, piece, backslash_fence)
                end
                backslash_fence = inline.backslash_fence
                item = child
                item_name = cname
              end
              item = nil if item && cname == "wbr"
            end
          end
          if use_first_sib
            child = sib
            use_first_sib = false
          else
            child = child.next_sibling
          end
        end
        append_text_paragraphs(out, blocks) if out
        blocks
      end

      def paragraphs(nodes)
        return [] if nodes.empty?

        counted(text_paragraphs(@inline.render(nodes)))
      end

      # Two or more <br> in a row separate paragraphs, as Readability treats them.
      def text_paragraphs(text)
        blocks = []
        append_text_paragraphs_uncounted(text.frozen? ? +text : text, blocks)
        blocks
      end

      def append_text_paragraphs(text, blocks)
        return if text.empty?

        start_len = blocks.size
        append_text_paragraphs_uncounted(text, blocks)
        return unless @budget && @whole.zero? && blocks.size > start_len

        i = start_len
        len = blocks.size
        while i < len
          @rendered += blocks[i].text.length + 2
          i += 1
        end
        @spent = @rendered >= @budget
      end

      # Most chunks are one line, which needs no splitting into lines.
      # String#lines splits at $/, so another separator takes the long way.
      def without_separator_lines(chunk)
        if $/ == "\n" && !chunk.include?("\n")
          b0 = chunk.getbyte(0)
          return "" if (b0 == 45 || b0 == 61 || b0 == 95 || b0 == 42 || b0 == 126) && chunk.match?(SEPARATOR_LINE)

          return chunk
        end
        return chunk if $/ == "\n" && !chunk.match?(SEPARATOR_LINE_MULTI)

        chunk.lines.reject { |line| line.match?(SEPARATOR_LINE) }.join.strip
      end

      def inline(nodes)
        @inline.render(nodes)
      end

      def inline_children(node, idx = nil)
        return @inline.render_children(node, false, idx) if idx

        if @stats
          idx = node_index(node)
          return @inline.render_children(node, false, idx) if idx >= 0
        end
        @inline.render_children(node)
      end

      def leaf_inline_text(node)
        @inline.leaf_render_text(node)
      end

      def rendered_images
        @inline.rendered_images
      end

      def block_level?(node)
        return false unless node.type == Stats::ELEMENT_NODE

        element_block_level?(node, node.name)
      end

      def contains_block?(node)
        if @stats
          idx = node_index(node)
          return contains_block_at?(idx) if idx >= 0
        end
        contains_block_named?(node, node.name)
      end

      def contains_block_at?(idx)
        shared_cb = @f_shared_cb
        gid = shared_cb && shared_cb[idx]
        memo_key = if gid
                     gid
                   elsif shared_cb && !(@f_keyless && @f_keyless[idx])
                     -idx - 1
                   end
        if memo_key
          found = @contains_block[memo_key]
          return found unless found.nil?
        end
        se = @f_sub_end[idx]
        if se == idx
          @contains_block[memo_key] = false if memo_key
          return false
        end

        f_names = @f_names
        f_rem = @f_removed
        f_sub_end = @f_sub_end
        bm = BLOCK_OR_MEDIA
        found = false
        if shared_cb
          j = idx + 1
          while j <= se
            if f_rem && f_rem[j]
              j = f_sub_end[j] + 1
              next
            end
            nm = f_names[j]
            if bm.include?(nm) || (!VOID_INLINE.include?(nm) && contains_block_at?(j))
              found = true
              break
            end
            j = f_sub_end[j] + 1
          end
        else
          j = idx + 1
          while j <= se
            if f_rem && f_rem[j]
              j = f_sub_end[j] + 1
              next
            end
            if bm.include?(f_names[j])
              found = true
              break
            end

            j += 1
          end
        end
        @contains_block[memo_key] = found if memo_key
        found
      end

      def contains_block_or_code_at?(idx)
        se = @f_sub_end[idx]
        return false if se == idx

        f_names = @f_names
        f_rem = @f_removed
        f_sub_end = @f_sub_end
        f_shared = @f_shared_cb
        bm = BLOCK_OR_MEDIA
        j = idx + 1
        while j <= se
          if f_rem && f_rem[j]
            j = f_sub_end[j] + 1
            next
          end
          nm = f_names[j]
          return true if nm == "code" || bm.include?(nm) || (f_shared && f_shared[j])

          j += 1
        end
        false
      end

      private

      def node_index(node)
        k = Dom.key(node)
        return -1 unless k

        idx = k.to_i
        @f_nodes[idx] == node ? idx : -1
      end

      def element_block_level_at?(idx, node, name)
        return true if BLOCK_OR_MEDIA.include?(name)
        return false if VOID_INLINE.include?(name)
        return code_standalone_at?(idx, node) if name == "code"
        return false if @f_sub_end[idx] == idx && !(@f_shared_cb && @f_shared_cb[idx])

        contains_block_at?(idx)
      end

      def code_standalone_at?(idx, node)
        pidx = @f_parent[idx]
        return false if pidx < 0 || @f_names[pidx] == "pre"

        CodeBlock.standalone?(node)
      end

      def zero_char_inert?(idx, se)
        return false if @f_has_tmpl || @f_shared_cb

        f_names = @f_names
        ntp = NON_TEXT_PRODUCERS
        return !ntp.include?(f_names[idx]) if se == idx
        return false if ntp.include?(f_names[idx])

        f_rem = @f_removed
        f_sub_end = @f_sub_end
        j = idx + 1
        while j <= se
          if f_rem && f_rem[j]
            j = f_sub_end[j] + 1
            next
          end
          return false if ntp.include?(f_names[j])

          j += 1
        end
        true
      end

      # Rendering recurses once per level of nesting, which Preprocessor
      # bounds by flattening deeper elements into text.
      def append_block(node, name, blocks, idx = nil)
        return if idx && @budget.nil? && @f_chars[idx] == 0 && zero_char_inert?(idx, @f_sub_end[idx])

        unless WHOLE.include?(name)
          append_children_blocks(node, blocks, idx)
          return
        end

        start_len = blocks.size
        @whole += 1
        append_whole_block(node, name, blocks, idx)
        @whole -= 1
        return unless @budget && @whole.zero? && blocks.size > start_len

        i = start_len
        len = blocks.size
        while i < len
          @rendered += blocks[i].text.length + 2
          i += 1
        end
        @spent = @rendered >= @budget
      end

      def append_whole_block(node, name, blocks, idx = nil)
        case name
        when "h1", "h2", "h3", "h4", "h5", "h6" then append_heading(node, name, blocks, idx)
        when "ul", "ol", "menu", "dir" then append_list(node, name, blocks, idx)
        when "li"
          cb = []
          append_children_blocks(node, cb, idx)
          blocks.concat(format_list([cb], nil)) unless cb.empty?
        when "blockquote"
          cb = []
          append_children_blocks(node, cb, idx)
          inner = cb.map(&:text).join("\n\n")
          return if inner.strip.empty?

          blocks << Block.new(:quote, inner.split("\n", -1).map { |line| line.empty? ? ">" : "> #{line}" }.join("\n"))
        when "pre"
          text = idx ? CodeBlock.preformatted_indexed(idx, node, @f_names, @f_sub_end, @f_removed) : CodeBlock.preformatted(node)
          blocks.concat(CodeBlock.render(node, text))
        when "code" then blocks.concat(CodeBlock.render(node, node.content))
        when "table" then blocks.concat(Table.new(self, node, idx ? @stats : nil, idx || -1).blocks)
        when "dl" then blocks.concat(definition_list(node))
        when "hr" then blocks << Block.new(:rule, "---")
        when "iframe" then blocks.concat(embed(node))
        when "video", "audio" then blocks.concat(paragraphs([node]))
        when "summary" then blocks.concat(summary(node, idx))
        when "a" then blocks.concat(linked_blocks(node, idx))
        else
          append_children_blocks(node, blocks, idx)
        end
      end

      # Text that long is a paragraph some site wrapped in a heading tag. A
      # heading made only of images, such as a linked title graphic, keeps
      # them as a paragraph.
      def append_heading(node, name, blocks, idx = nil)
        text = Text.single_line!(@inline.render_children(node, true, idx))
        if text.empty?
          append_text_paragraphs(@inline.render_children(node, false, idx), blocks)
          return
        end
        if text.length > 300
          blocks << Block.new(:paragraph, text)
          return
        end

        level = name.getbyte(1) - 48
        blocks << Block.new(:heading, "#{HEADING_PREFIX[level]}#{text}", level)
      end

      def append_children_elements(idx, se, blocks)
        f_chars = @f_chars
        f_names = @f_names
        f_nodes = @f_nodes
        f_sub_end = @f_sub_end
        f_rem = @f_removed
        bm = BLOCK_OR_MEDIA
        node_chars = f_chars[idx] || 0
        child_sum = 0
        all_block = true
        prev_inline = false
        live_count = 0
        k = idx + 1
        while k <= se
          if f_rem && f_rem[k]
            k = f_sub_end[k] + 1
            next
          end
          live_count += 1
          if bm.include?(f_names[k])
            prev_inline = false
          else
            all_block = false
            return false if prev_inline

            prev_inline = true
          end
          child_sum += f_chars[k] || 0
          k = f_sub_end[k] + 1
        end
        return false unless live_count > 0 && child_sum == node_chars

        k = idx + 1
        while k <= se
          if f_rem && f_rem[k]
            k = f_sub_end[k] + 1
            next
          end
          cnode = f_nodes[k]
          cname = f_names[k]
          if all_block || element_block_level_at?(k, cnode, cname)
            append_block(cnode, cname, blocks, k)
          else
            piece = @inline.element_piece(cnode, cname, k)
            append_text_paragraphs(piece.frozen? ? +piece : piece, blocks) unless piece.empty?
          end
          k = f_sub_end[k] + 1
        end
        true
      end

      def append_leaf_blocks(node, blocks)
        raw = node.content
        return blocks if raw.empty?

        if raw.ascii_only?
          unless raw.match?(Inline::ASCII_LEAF_SPECIAL)
            append_text_paragraphs(raw, blocks) unless Text.ascii_blank?(raw)
            return blocks
          end
          unless raw.match?(Inline::LEAF_UNSAFE)
            unless Text.ascii_blank?(raw)
              raw.tr!(Dom::ASCII_SPACES, " ")
              raw.squeeze!(" ")
              append_text_paragraphs(raw, blocks) unless raw.empty?
            end
            return blocks
          end
        elsif !raw.match?(Inline::LEAF_UNSAFE)
          piece = Text.collapse!(raw)
          append_text_paragraphs(piece, blocks) unless piece.empty?
          return blocks
        end
        child = node.child
        if child && child.next_sibling.nil?
          type = child.type
          if type == Stats::TEXT_NODE || type == Stats::CDATA_NODE
            raw2 = child.content
            unless Text.ascii_blank?(raw2)
              piece = Text.render_text!(raw2)
              append_text_paragraphs(piece, blocks) unless piece.empty?
            end
            return blocks
          end
        end
        append_children_blocks(node, blocks)
      end

      def element_block_level?(node, name)
        return true if Dom::BLOCK.include?(name) || MEDIA.include?(name)
        return false if VOID_INLINE.include?(name)
        return CodeBlock.standalone?(node) if name == "code"

        contains_block_named?(node, name)
      end

      def contains_block_named?(node, name)
        child = node.first_element_child
        return false if child.nil? && (@unique_keys || !Dom::FORMATTING.include?(name) || (@lazy_keys && @f_shared_key_gid.nil?))

        key = if @lazy_keys
                if @f_shared_key_gid && Dom::FORMATTING.include?(name)
                  fk = node[Dom::FUSED_KEY]
                  fk && @f_shared_key_gid[fk]
                end
              else
                k = node[Dom::KEY]
                k && (@f_shared_key_gid ? (@f_shared_key_gid[k] || k) : k)
              end
        if key
          found = @contains_block[key]
          return found unless found.nil?
        end

        found = false
        while child
          cname = child.name
          break found = true if Dom::BLOCK.include?(cname) || MEDIA.include?(cname) || contains_block_named?(child, cname)

          child = child.next_element
        end
        @contains_block[key] = found if key && (!@unique_keys || found || @f_shared_key_gid)
        found
      end

      def append_text_paragraphs_uncounted(text, blocks)
        if text.include?("\n")
          text.split(/[ \t]*\n[ \t]*\n\s*/).each do |chunk|
            chunk = without_separator_lines(Text.tidy!(chunk))
            blocks << Block.new(:paragraph, Text.escape_line_starts(chunk)) unless chunk.empty?
          end
        else
          text.squeeze!(" ") if text.include?("  ")
          b0 = text.getbyte(0)
          if b0
            text.strip! if b0 <= 32 || text.getbyte(-1) <= 32
            b0 = text.getbyte(0)
          end
          return if b0.nil?

          if $/ == "\n"
            if (b0 == 45 || b0 == 61 || b0 == 95 || b0 == 42 || b0 == 126) && text.match?(SEPARATOR_LINE)
              return
            end
          else
            text = without_separator_lines(text)
            return if text.empty?

            b0 = text.getbyte(0)
          end
          text = Text.escape_line_starts(text) if b0 == 35 || b0 == 62 || b0 == 126 || b0 == 96
          blocks << Block.new(:paragraph, text)
        end
      end

      # Blocks rendered outside any element rendered as a whole count
      # toward the budget.
      def counted(blocks)
        return blocks unless @budget && @whole.zero?

        @rendered += blocks.sum { |block| block.text.length + 2 }
        @spent = @rendered >= @budget
        blocks
      end

      # Definitions of one paragraph each go on their term's line, so spec
      # sheets stay one line per row; longer ones keep their paragraphs, lists
      # and code under the term.
      def definition_list(node)
        entries = definition_groups(node).map do |term, definitions|
          compact?(definitions) ? definition_line(term, definitions) : list_entry("- ", definition_item(term, definitions))
        end
        return [] if entries.empty?

        runs = entries.slice_when { |a, b| a.include?("\n") || b.include?("\n") }
        [Block.new(:list, runs.map { |run| run.join("\n") }.join("\n\n"))]
      end

      # [term, [blocks of each <dd>]] pairs; a term may be nil or have no <dd>.
      def definition_groups(node)
        groups = []
        definition_items(node).each do |item|
          if item.name == "dt"
            term = Text.escape(Dom.text(item))
            groups << [term, []] unless term.empty?
          else
            blocks = children_blocks(item)
            next if blocks.empty?

            groups << [nil, []] if groups.empty?
            groups.last[1] << blocks
          end
        end
        groups
      end

      def compact?(definitions)
        definitions.all? { |blocks| blocks.size == 1 && blocks.first.kind == :paragraph }
      end

      def definition_line(term, definitions)
        text = definitions.map { |blocks| Text.single_line(blocks.first.text) }.join("; ")
        return "- #{text}" if term.nil?
        return "- **#{term}**" if text.empty?

        term.match?(/[:：]\z/) ? "- **#{term}** #{text}" : "- **#{term}**: #{text}"
      end

      def definition_item(term, definitions)
        blocks = definitions.flatten(1)
        term ? [Block.new(:paragraph, "**#{term}**")] + blocks : blocks
      end

      def definition_items(node)
        node.element_children.flat_map do |child|
          case child.name
          when "dt", "dd" then [child]
          when "div" then definition_items(child)
          else []
          end
        end
      end

      # A player from a video host links to its page, labelled with its
      # title, or "Video" like a native player; the URL is always written as
      # a destination, never as text that could hold Markdown.
      def embed(node)
        return [] unless @links && Preprocessor.video_embed?(node["src"])

        url = @inline.link_url(Image.video_page(UrlResolver.normalize(node["src"])), player: true)
        return [] unless url&.match?(%r{\A(?:https?:)?//}i)

        title = Dom.squish(node["title"].to_s)
        [Block.new(:paragraph, "[#{title.empty? ? 'Video' : Text.link_text(Text.escape(title))}](#{Text.destination(url)})")]
      end

      def summary(node, idx = nil)
        text = Text.single_line!(@inline.render_children(node, false, idx))
        text.empty? ? [] : [Block.new(:paragraph, "**#{text}**")]
      end

      # Cards that wrap a whole block in one link keep the URL on the headline.
      def linked_blocks(node, idx = nil)
        blocks = []
        append_children_blocks(node, blocks, idx)
        url = @inline.link_url(node["href"].to_s)
        target = url && @links && link_target(blocks)
        return blocks unless target

        if target.kind == :heading
          hashes, text = target.text.split(" ", 2)
          target.text = "#{hashes} [#{Text.link_text(text)}](#{Text.destination(url)})"
        else
          target.text = "[#{Text.link_text(target.text.tr("\n", ' '))}](#{Text.destination(url)})"
        end
        blocks
      end

      def link_target(blocks)
        target = blocks.find { |b| b.kind == :heading } || blocks.find { |b| b.kind == :paragraph && !b.text.start_with?("![", "[![") }
        target if target && target.text.length <= 300 && !target.text.include?("](")
      end
    end
  end
end
