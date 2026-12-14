# frozen_string_literal: true

module Nokodown
  module Markdown
    # Data tables become GFM tables; layout tables are unwrapped into the
    # blocks they hold.
    class Table
      MAX_COLSPAN = 50
      MAX_ROWSPAN = 500

      def initialize(renderer, node, stats = nil, idx = -1)
        @renderer = renderer
        @node = node
        @stats = stats
        @idx = idx
      end

      def blocks
        return layout_blocks unless data_table?

        grid = trimmed_grid
        return layout_blocks if grid.size < 2 || (grid.first.size < 2 && !headed?)

        caption + [Block.new(:table, gfm(grid))]
      end

      private

      def data_table?
        return Tables.data_table?(@node) unless @stats && @idx >= 0

        return false if @node["role"] == "presentation" || @node["datatable"] == "0"

        summary = @node["summary"]
        return true if summary && !summary.strip.empty?

        has_header = false
        has_nested = false
        seen_caption = false
        each_indexed_descendant(@idx) do |j, nm|
          if nm == "caption"
            unless seen_caption
              seen_caption = true
              return true unless @stats.nodes[j].content.strip.empty?
            end
          elsif nm == "col" || nm == "colgroup" || nm == "tfoot" || nm == "thead" || nm == "th"
            has_header = true
          elsif nm == "table"
            has_nested = true
          end
        end
        return true if has_header
        return false if has_nested

        rows, columns = Tables.size(@node)
        return false if rows == 1 || columns == 1 || Tables.sparse?(@node)
        return true if rows >= 10 || columns > 4

        rows * columns > 10
      end

      def each_indexed_descendant(root_idx)
        f_names = @stats.names_arr
        f_sub_end = @stats.subtree_end
        f_rem = @stats.removed_arr
        se = f_sub_end[root_idx]
        j = root_idx + 1
        while j <= se
          if f_rem && f_rem[j]
            j = f_sub_end[j] + 1
            next
          end
          yield j, f_names[j]
          j += 1
        end
      end

      def indexed_rows
        f_names = @stats.names_arr
        f_sub_end = @stats.subtree_end
        f_rem = @stats.removed_arr
        se = f_sub_end[@idx]
        rows = []
        k = @idx + 1
        while k <= se
          if f_rem && f_rem[k]
            k = f_sub_end[k] + 1
            next
          end
          nm = f_names[k]
          if nm == "tr"
            rows << k
          elsif nm == "thead" || nm == "tbody" || nm == "tfoot"
            rse = f_sub_end[k]
            r = k + 1
            while r <= rse
              if f_rem && f_rem[r]
                r = f_sub_end[r] + 1
                next
              end
              rows << r if f_names[r] == "tr"
              r = f_sub_end[r] + 1
            end
          end
          k = f_sub_end[k] + 1
        end
        rows
      end

      def indexed_cells(ridx)
        f_names = @stats.names_arr
        f_sub_end = @stats.subtree_end
        f_rem = @stats.removed_arr
        rse = f_sub_end[ridx]
        out = []
        c = ridx + 1
        while c <= rse
          if f_rem && f_rem[c]
            c = f_sub_end[c] + 1
            next
          end
          nm = f_names[c]
          out << c if nm == "td" || nm == "th"
          c = f_sub_end[c] + 1
        end
        out
      end

      # A column with a header cell or a caption is a list of values that
      # name it, not a layout column.
      def headed?
        return true if @node.at_css("th")

        caption = @node.at_css("caption")
        !caption.nil? && !Dom.text(caption).empty?
      end

      def gfm(grid)
        lines = grid.map { |row| "| #{row.join(' | ')} |" }
        lines.insert(1, "| #{Array.new(grid.first.size, '---').join(' | ')} |")
        lines.join("\n")
      end

      def caption
        if @stats && @idx >= 0
          each_indexed_descendant(@idx) do |j, nm|
            if nm == "caption"
              text = Text.single_line!(@renderer.inline_children(@stats.nodes[j], j))
              return text.empty? ? [] : [Block.new(:paragraph, text)]
            end
          end
          return []
        end

        node = @node.at_css("caption")
        text = node ? Text.single_line!(@renderer.inline_children(node)) : ""
        text.empty? ? [] : [Block.new(:paragraph, text)]
      end

      # Drops empty rows and columns and pads short rows.
      def trimmed_grid
        grid = cell_grid.reject { |row| row.all?(&:empty?) }
        width = grid.map(&:size).max.to_i
        grid.each { |row| row.fill("", row.size...width) }
        columns = (0...width).select { |column| grid.any? { |row| !row[column].empty? } }
        grid.map { |row| row.values_at(*columns) }
      end

      # One value per row and column: a rowspan repeats its value in the rows
      # below, a colspan leaves the extra columns blank.
      def cell_grid
        spans = {}
        nested = @renderer.in_table_cell?
        flat = @stats && @idx >= 0
        rows = flat ? indexed_rows : Tables.rows(@node)
        f_nodes = flat ? @stats.nodes : nil
        rows.map do |row|
          cells = flat ? indexed_cells(row) : Tables.cells(row)
          if spans.empty?
            line = []
            col = 0
            cells.each do |c|
              cell = flat ? f_nodes[c] : c
              text = render_cell_text(cell, flat ? c : nil, nested)
              rspan = cell["rowspan"]
              r = rspan ? rspan.to_i.clamp(1, MAX_ROWSPAN) : 1
              cspan = cell["colspan"]
              cols = cspan ? cspan.to_i.clamp(1, MAX_COLSPAN) : 1
              if cols == 1 && r == 1
                line << text
                col += 1
              else
                cols.times do |offset|
                  value = offset.zero? ? text : ""
                  line << value
                  spans[col + offset] = [value, r - 1] if r > 1
                end
                col += cols
              end
            end
            line
          else
            line = {}
            next_spans = {}
            spans.each do |k, pair|
              line[k] = pair[0]
              rem = pair[1] - 1
              next_spans[k] = [pair[0], rem] if rem.positive?
            end
            spans = next_spans
            place_cells(cells, f_nodes, nested, line, spans)
            max_col = line.keys.max
            max_col ? Array.new(max_col + 1) { |c| line[c] || "" } : []
          end
        end
      end

      # Only the outermost table escapes pipes: a table nested in a cell is
      # text that the outer cell escapes, and escaping it twice would add a
      # backslash to its code.
      def place_cells(cells, f_nodes, nested, line, spans)
        column = 0
        cells.each do |c|
          cell = f_nodes ? f_nodes[c] : c
          column += 1 while line.key?(column)
          text = render_cell_text(cell, f_nodes ? c : nil, nested)
          rows = span(cell, "rowspan", MAX_ROWSPAN)
          span(cell, "colspan", MAX_COLSPAN).times do |offset|
            value = offset.zero? ? text : ""
            line[column + offset] = value
            spans[column + offset] = [value, rows - 1] if rows > 1
          end
          column += 1 while line.key?(column)
        end
      end

      def render_cell_text(cell, cidx, nested)
        if cidx
          if @stats.subtree_end[cidx] == cidx
            return format_inline_cell(@renderer.leaf_inline_text(cell), nested)
          elsif !@renderer.contains_block_or_code_at?(cidx)
            raw = @renderer.inline_children(cell, cidx)
            return "" if raw.empty?

            if raw.include?("\n")
              blks = @renderer.text_paragraphs(raw)
              return format_cell_blocks(blks, nested)
            end
            return format_inline_cell(raw, nested)
          end
        end

        blks = @renderer.table_cell_blocks(cell, cidx)
        format_cell_blocks(blks, nested)
      end

      def format_cell_blocks(blks, nested)
        return "" if blks.empty?

        text = blks.size == 1 ? blks[0].text : blks.map(&:text).join(" ")
        text = Text.single_line!(text.frozen? ? +text : text)
        nested || !text.include?("|") ? text : text.gsub("|", "\\|")
      end

      def format_inline_cell(raw, nested)
        return "" if raw.empty?

        text = raw.frozen? ? +raw : raw
        text.squeeze!(" ") if text.include?("  ")
        b0 = text.getbyte(0)
        if b0
          text.strip! if b0 <= 32 || text.getbyte(-1) <= 32
          b0 = text.getbyte(0)
        end
        return "" if b0.nil?

        if $/ == "\n"
          return "" if (b0 == 45 || b0 == 61 || b0 == 95 || b0 == 42 || b0 == 126) &&
                       text.match?(Renderer::SEPARATOR_LINE)
        else
          text = @renderer.without_separator_lines(text)
          return "" if text.empty?

          b0 = text.getbyte(0)
        end
        text = Text.escape_line_starts(text) if b0 == 35 || b0 == 62 || b0 == 126 || b0 == 96
        nested || !text.include?("|") ? text : text.gsub("|", "\\|")
      end

      def span(cell, attribute, limit)
        cell[attribute].to_i.clamp(1, limit)
      end

      # A row of inline cells reads as one line; rows holding blocks are
      # rendered cell by cell.
      def layout_blocks
        if @stats && @idx >= 0
          f_nodes = @stats.nodes
          return indexed_rows.flat_map do |ridx|
            cidxs = indexed_cells(ridx).reject { |cidx| Tables.blank?(f_nodes[cidx]) }
            if cidxs.none? { |cidx| @renderer.contains_block_at?(cidx) }
              @renderer.text_paragraphs(cidxs.map { |cidx| @renderer.inline_children(f_nodes[cidx], cidx) }.join(" "))
            else
              cidxs.flat_map { |cidx| @renderer.children_blocks(f_nodes[cidx], cidx) }
            end
          end
        end

        Tables.rows(@node).flat_map do |row|
          cells = Tables.cells(row).reject { |cell| Tables.blank?(cell) }
          if cells.none? { |cell| @renderer.contains_block?(cell) }
            @renderer.text_paragraphs(cells.map { |cell| @renderer.inline_children(cell) }.join(" "))
          else
            cells.flat_map { |cell| @renderer.children_blocks(cell) }
          end
        end
      end
    end
  end
end
