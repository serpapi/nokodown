# frozen_string_literal: true

module Nokodown
  module Markdown
    module CodeBlock
      LANGUAGE_CLASS = /\A(?:language|lang|highlight-source|highlight)-([\w+#.-]+)\z/i.freeze
      NO_LANGUAGE = %w[none plain plaintext text nohighlight].freeze
      PRE_BLOCK_OR_BR = (["br"] + Dom::BLOCK.to_a).join(", ").freeze

      module_function

      def render(node, raw)
        text = raw.include?(Dom::NBSP) ? raw.tr(Dom::NBSP, " ") : raw
        text = text.delete_prefix("\n")
        if text.include?(" \n") || text.include?("\t\n") || text.include?("\r\n") || text.match?(/[ \t\r\f\v\0]\n/)
          text = text.split("\n").map(&:rstrip).join("\n")
        end
        text = text.sub(/\A(?:[ \t]*\n)+/, "").rstrip
        return [] if text.strip.empty?

        fence = Text.code_fence(text)
        [Block.new(:code, "#{fence}#{language(node)}\n#{text}\n#{fence}")]
      end

      # <code> used as a block: <div class="code"><code>multi-line</code></div>.
      def standalone?(node)
        parent = node.parent
        return false if parent.nil? || parent.name == "pre"
        return false unless node.content.strip.include?("\n")

        child = parent.child
        while child
          return false unless child == node || child.type == Stats::COMMENT_NODE ||
                              (child.text? && child.content.strip.empty?)

          child = child.next_sibling
        end
        true
      end

      # Highlighters often put each line in its own block element instead of
      # separating lines with "\n".
      def preformatted(node, out = nil)
        return node.content if out.nil? && !node.at_css_impl(PRE_BLOCK_OR_BR)

        out = +""
        preformatted_into(node, out)
        out
      end

      def preformatted_into(node, out)
        start = out.bytesize
        child = node.child
        while child
          type = child.type
          if type == Stats::TEXT_NODE || type == Stats::CDATA_NODE
            out << child.content
          elsif type == Stats::ELEMENT_NODE
            cname = child.name
            if cname == "br"
              out << "\n"
            elsif Dom::BLOCK.include?(cname)
              out << "\n" unless out.bytesize == start || out.getbyte(-1) == 10
              preformatted_into(child, out)
              out << "\n" unless out.bytesize > start && out.getbyte(-1) == 10
            else
              preformatted_into(child, out)
            end
          end
          child = child.next_sibling
        end
        out
      end

      def preformatted_indexed(idx, node, f_names, f_sub_end, f_rem)
        se = f_sub_end[idx]
        return node.content if se == idx

        j = idx + 1
        blk = Dom::BLOCK
        while j <= se
          if f_rem && f_rem[j]
            j = f_sub_end[j] + 1
            next
          end
          nm = f_names[j]
          return preformatted(node, true) if nm == "br" || blk.include?(nm)

          j += 1
        end
        node.content
      end

      # The language sits on the <pre>, its <code>, or a wrapper up to two
      # levels out (GitHub, Sphinx).
      def language(node)
        [node, node.at_css("code"), node.parent, node.parent&.parent].each do |element|
          next unless element&.element?

          name = explicit_language(element)
          return clean(name) if name
        end
        ""
      end

      def explicit_language(element)
        classes = element["class"].to_s
        element["data-lang"] || element["data-language"] || classes[/brush:\s*([\w+#.-]+)/, 1] ||
          classes.split.map { |name| name[LANGUAGE_CLASS, 1] }.compact.first
      end

      def clean(name)
        name = name.downcase.sub(/\Asource-/, "")
        name.match?(/\A[\w+#.-]{1,24}\z/) && !NO_LANGUAGE.include?(name) ? name : ""
      end
    end
  end
end
