# frozen_string_literal: true

module Nokodown
  module Tables
    module_function

    # Data vs. layout tables, following the checks Firefox uses for
    # accessibility (and Readability copies).
    def data_table?(table)
      return false if table["role"] == "presentation" || table["datatable"] == "0"

      summary = table["summary"]
      return true if summary && !summary.strip.empty?

      caption = table.at_css_impl("caption")
      return true if caption && !caption.content.strip.empty?
      return true if table.at_css_impl("col, colgroup, tfoot, thead, th")
      return false if table.at_css_impl("table")

      rows, columns = size(table)
      return false if rows == 1 || columns == 1 || sparse?(table)
      return true if rows >= 10 || columns > 4

      rows * columns > 10
    end

    # Headerless grids with many blank cells (spacers, indentation) are layout,
    # however many rows they have. Hacker News is the canonical example.
    def sparse?(table)
      cells = table.css_impl("td").to_a
      blank = 0
      limit = cells.size * 0.3
      cells.each do |cell|
        if blank?(cell)
          blank += 1
          return true if blank > limit
        end
      end
      false
    end

    # No text, image or player.
    def blank?(cell)
      raw = cell.content
      (Markdown::Text.ascii_blank?(raw) || raw.strip.empty?) && cell.at_css_impl("img, video, audio").nil?
    end

    def size(table)
      rows = 0
      columns = 0
      table.css_impl("tr").to_a.each do |tr|
        rowspan = tr["rowspan"].to_i
        rows += rowspan.positive? ? rowspan : 1
        cells = tr.css_impl("td").to_a.sum do |td|
          colspan = td["colspan"].to_i
          colspan.positive? ? colspan : 1
        end
        columns = cells if cells > columns
      end
      [rows, columns]
    end

    def rows(table)
      out = []
      child = table.first_element_child
      while child
        nm = child.name
        if nm == "tr"
          out << child
        elsif nm == "thead" || nm == "tbody" || nm == "tfoot"
          row = child.first_element_child
          while row
            out << row if row.name == "tr"
            row = row.next_element
          end
        end
        child = child.next_element
      end
      out
    end

    def cells(row)
      out = []
      cell = row.first_element_child
      while cell
        nm = cell.name
        out << cell if nm == "td" || nm == "th"
        cell = cell.next_element
      end
      out
    end
  end
end
