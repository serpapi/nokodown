# frozen_string_literal: true

module Nokodown
  module Markdown
    class Renderer
      module ListFormatter
        private

        def append_list(node, name, blocks, idx = nil)
          items = []
          append_list_children(node, items, idx)
          return if items.empty?

          start_attr = name == "ol" ? node["start"] : nil
          start = name == "ol" ? (start_attr ? Integer(start_attr, exception: false) || 1 : 1) : nil
          blk = format_list_block(items, start)
          blocks << blk if blk
        end

        def append_list_elements(idx, items)
          se = @f_sub_end[idx]
          return false if @f_has_tmpl || se <= idx

          f_chars = @f_chars
          f_names = @f_names
          f_nodes = @f_nodes
          f_sub_end = @f_sub_end
          f_rem = @f_removed
          node_chars = f_chars[idx] || 0
          child_sum = 0
          k = idx + 1
          while k <= se
            if f_rem && f_rem[k]
              k = f_sub_end[k] + 1
              next
            end
            cnm = f_names[k]
            return false if cnm != "li" && cnm != "ul" && cnm != "ol"

            child_sum += f_chars[k] || 0
            k = f_sub_end[k] + 1
          end
          return false unless child_sum == node_chars

          k = idx + 1
          while k <= se
            if f_rem && f_rem[k]
              k = f_sub_end[k] + 1
              next
            end
            cnm = f_names[k]
            cnode = f_nodes[k]
            if cnm == "li"
              unless f_chars[k] == 0 && zero_char_inert?(k, f_sub_end[k])
                blocks = []
                if f_sub_end[k] == k
                  append_leaf_blocks(cnode, blocks)
                  items << blocks unless blocks.empty?
                elsif !contains_block_or_code_at?(k)
                  piece = @inline.render_children(cnode, false, k)
                  append_text_paragraphs(piece.frozen? ? +piece : piece, blocks) unless piece.empty?
                  items << blocks unless blocks.empty?
                else
                  append_children_blocks(cnode, blocks, k)
                  unless blocks.empty?
                    if blocks.size == 1 && blocks[0].kind == :list && wrapped_sublist_at?(k)
                      owner = list_owner(items, wrapped: true)
                      owner ? owner.concat(blocks) : (items << blocks)
                    else
                      items << blocks
                    end
                  end
                end
              end
            else
              blocks = []
              append_block(cnode, cnm, blocks, k)
              unless blocks.empty?
                if blocks.size == 1 && blocks[0].kind == :list
                  owner = list_owner(items, wrapped: false)
                  owner ? owner.concat(blocks) : (items << blocks)
                else
                  items << blocks
                end
              end
            end
            k = f_sub_end[k] + 1
          end
          true
        end

        def has_li_child_at?(idx)
          se = @f_sub_end[idx]
          return false if se == idx

          f_names = @f_names
          f_rem = @f_removed
          f_sub_end = @f_sub_end
          k = idx + 1
          while k <= se
            if f_rem && f_rem[k]
              k = f_sub_end[k] + 1
              next
            end
            return true if f_names[k] == "li"

            k = f_sub_end[k] + 1
          end
          false
        end

        def wrapped_sublist_at?(idx)
          se = @f_sub_end[idx]
          f_names = @f_names
          f_rem = @f_removed
          f_sub_end = @f_sub_end
          k = idx + 1
          while k <= se
            if f_rem && f_rem[k]
              k = f_sub_end[k] + 1
              next
            end
            cnm = f_names[k]
            return false unless cnm == "ul" || cnm == "ol"

            k = f_sub_end[k] + 1
          end
          true
        end

        # The last item with text of its own; empty items (<br>, whitespace) and
        # items that open with a list cannot hold one. A wrapped list does not
        # join an item that ends with a list already, as cons after pros.
        def list_owner(items, wrapped:)
          owner = items.reverse_each.find(&:any?)
          owner if owner && owner.first.kind != :list && !(wrapped && owner.last.kind == :list)
        end

        # Wrappers between a list and its items (<ul><div><li>) are transparent.
        def append_list_children(node, items, idx = nil)
          return if idx && append_list_elements(idx, items)

          if idx
            se = @f_sub_end[idx]
            f_names = @f_names
            f_sub_end = @f_sub_end
            f_rem = @f_removed
            next_k = idx + 1
          end
          child = node.child
          while child
            type = child.type
            if type == Stats::ELEMENT_NODE
              if idx
                next_k = f_sub_end[next_k] + 1 while next_k <= se && f_rem && f_rem[next_k]
                cur_k = next_k
                next_k = f_sub_end[cur_k] + 1
                cname = f_names[cur_k]
              else
                cur_k = nil
                cname = child.name
              end
              if cname == "li"
                blocks = []
                append_children_blocks(child, blocks, cur_k)
                unless blocks.empty?
                  wrapped = cur_k ? wrapped_sublist_at?(cur_k) : wrapped_sublist?(child)
                  if blocks.size == 1 && blocks[0].kind == :list && wrapped
                    owner = list_owner(items, wrapped: true)
                    owner ? owner.concat(blocks) : (items << blocks)
                  else
                    items << blocks
                  end
                end
              elsif cname == "ul" || cname == "ol"
                blocks = []
                append_block(child, cname, blocks, cur_k)
                unless blocks.empty?
                  if blocks.size == 1 && blocks[0].kind == :list
                    owner = list_owner(items, wrapped: false)
                    owner ? owner.concat(blocks) : (items << blocks)
                  else
                    items << blocks
                  end
                end
              elsif cur_k ? has_li_child_at?(cur_k) : has_li_child?(child)
                append_list_children(child, items, cur_k)
              else
                is_block = cur_k ? element_block_level_at?(cur_k, child, cname) : element_block_level?(child, cname)
                blocks = []
                if is_block
                  append_block(child, cname, blocks, cur_k)
                else
                  piece = @inline.element_piece(child, cname, cur_k)
                  append_text_paragraphs(piece.frozen? ? +piece : piece, blocks) unless piece.empty?
                end
                items << blocks unless blocks.empty?
              end
            elsif type == Stats::TEXT_NODE || type == Stats::CDATA_NODE
              raw = child.content
              unless Text.ascii_blank?(raw)
                piece = Text.render_text!(raw)
                unless piece.empty?
                  blocks = []
                  append_text_paragraphs(piece, blocks)
                  items << blocks unless blocks.empty?
                end
              end
            end
            child = child.next_sibling
          end
        end

        # A nested list belongs to the item before it, also when a site wraps
        # it in an item of its own (<li>Parent</li><li><ul>…</ul></li>).
        def wrapped_sublist?(li)
          child = li.first_element_child
          while child
            cname = child.name
            return false unless cname == "ul" || cname == "ol"

            child = child.next_element
          end
          true
        end

        def has_li_child?(node)
          child = node.first_element_child
          while child
            return true if child.name == "li"

            child = child.next_element
          end
          false
        end

        def format_list(items, start)
          blk = format_list_block(items, start)
          blk ? [blk] : []
        end

        def format_list_block(items, start)
          typed = typed_bullet?(items)
          if typed || start
            items = items.each_with_index.map do |blocks, index|
              without_typed_marker(blocks, typed, start && start + index)
            end
            items.reject!(&:empty?)
            return nil if items.empty?
          end

          has_nested = false
          loose = false
          i = 0
          len = items.size
          while i < len
            blocks = items[i]
            if blocks.size == 1
              b0 = blocks[0]
              has_nested = true if b0.kind == :list && b0.text.start_with?("- ")
            else
              j = 1
              blen = blocks.size
              while j < blen
                if blocks[j].kind != :list
                  loose = true
                  break
                end
                j += 1
              end
            end
            i += 1
          end

          if !has_nested && start.nil?
            sep = loose ? "\n\n" : "\n"
            out = +""
            i = 0
            while i < len
              out << sep if i.positive?
              body = join_item(items[i])
              if body.include?("\n")
                out << indent_item("- ", body)
              else
                out << "- " << body
              end
              i += 1
            end
            return Block.new(:list, out)
          else
            nested_only = has_nested ? items.map { |blocks| blocks.size == 1 && bulleted_list?(blocks[0]) } : nil
            rendered = Array.new(len)
            i = 0
            while i < len
              marker = start ? "#{start + i}. " : "- "
              hoist = nested_only && nested_only[i] && !(i.positive? && nested_only[i - 1]) && !nested_only[i + 1]
              rendered[i] = list_entry(marker, items[i], hoist)
              i += 1
            end
          end
          Block.new(:list, rendered.join(loose ? "\n\n" : "\n"))
        end

        # Markers that differ between items carry meaning, as in legends where
        # ● and ○ mean yes and no, or pros and cons with + and -; one glyph
        # throughout is the site's own bullet.
        def typed_bullet?(items)
          first = nil
          count = 0
          i = 0
          len = items.size
          while i < len
            marker = leading_marker(items[i][0])
            if marker
              if first.nil?
                first = marker
                count = 1
              elsif first != marker
                return false
              else
                count += 1
              end
            end
            i += 1
          end
          count > 1
        end

        def leading_marker(block)
          return unless block.kind == :paragraph

          text = block.text
          b0 = text.getbyte(0)
          return if b0.nil? || (b0 >= 48 && b0 <= 57) || (b0 >= 65 && b0 <= 90) || (b0 >= 97 && b0 <= 122)

          (text[BULLET_GLYPH] || text[LEADING_SYMBOLS])&.strip
        end

        # Sites type their own bullet or number into items, which would repeat
        # the marker ("- • a", "2. 2. b").
        def without_typed_marker(blocks, typed_bullet, number)
          first = blocks.first
          return blocks unless first.kind == :paragraph

          text = typed_bullet ? first.text.sub(BULLET_GLYPH, "") : first.text
          # Each number makes a new pattern, so most items, which do not
          # start with their number, skip building it.
          text = text.sub(/\A#{number}[.)](?!\d)\s*/, "") if number && text.start_with?(number.to_s)
          return blocks if text == first.text

          rest = blocks.drop(1)
          text.empty? ? rest : [Block.new(:paragraph, Text.escape_line_starts(text))] + rest
        end

        # An item holding nothing but a bulleted list would print an empty
        # marker ("- - a"), so the nested items stand in for it. An item with
        # more content stays one item, so product cards keep their boundaries,
        # and numbered lists keep their numbering.
        def list_entry(marker, blocks, hoist = false)
          return blocks.first.text if hoist && marker == "- "

          indent_item(marker, join_item(blocks))
        end

        def bulleted_list?(block)
          block.kind == :list && block.text.start_with?("- ")
        end

        def indent_item(marker, body)
          return "#{marker}#{body}" unless body.include?("\n")

          indent = marker == "- " ? "\n  " : "\n#{' ' * marker.length}"
          return "#{marker}#{body.gsub("\n", indent)}" if !body.include?("\n\n") && body.getbyte(-1) != 10

          if body.ascii_only?
            nl = body.index("\n")
            out = +""
            out << marker
            pos = 0
            len = body.bytesize
            while nl
              out << body.byteslice(pos, nl - pos)
              nxt = nl + 1
              if nxt < len && body.getbyte(nxt) != 10
                out << indent
              else
                out << "\n"
              end
              pos = nxt
              nl = body.index("\n", pos)
            end
            out << body.byteslice(pos, len - pos) if pos < len
            return out
          end
          "#{marker}#{body.gsub(/\n(?!\n|\z)/, indent)}"
        end

        # A nested list hugs the line above it; other blocks are separated.
        def join_item(blocks)
          return blocks[0].text if blocks.size == 1

          out = +blocks[0].text
          i = 1
          len = blocks.size
          while i < len
            b = blocks[i]
            out << (b.kind == :list ? "\n" : "\n\n") << b.text
            i += 1
          end
          out
        end

        def separator(block)
          block.kind == :list ? "\n" : "\n\n"
        end
      end
      include ListFormatter
    end
  end
end
