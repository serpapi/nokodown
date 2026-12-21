# frozen_string_literal: true

module Nokodown
  class Preprocessor
    module Visibility
      def invalidate_body_h1_logo!
        @body_h1_logo = nil
      end

      # Same check as page_like?(node) using @body's heading list: every h1 under
      # node is under @body, so counts match iff no non-logo h1 sits outside node.
      def page_like_in_body?(node, removed_controls = nil, removed_control_parents = nil,
                             removed_h1_a_controls: nil, removed_h1_a_control_parents: nil)
        h1s = @body_h1s
        if h1s.nil?
          h1s = @body.css_impl("h1").to_a
          @body_h1s = h1s
          @h1s_pre_walk = false
          @body_h1_logo = nil
          @body_h1_checked = nil
        end
        if removed_controls && !removed_controls.empty?
          return false if @removed_control_title_h1

          return false unless @h1s_pre_walk || check_removed_control_h1s(removed_controls, removed_control_parents)
        end
        return true if h1s.empty?

        h1_logo = (@body_h1_logo ||= [])
        h1_checked = (@body_h1_checked ||= [])
        tag_dispatch = FUSED_TAG_DISPATCH
        i = 0
        while i < h1s.size
          h1 = h1s[i]
          in_node = false
          in_body = false
          dead = false
          in_pre = false
          checked_pre = h1_checked[i]
          if !checked_pre.nil?
            in_pre = checked_pre
            p = h1.parent
            while p
              if p == node
                in_node = true
                in_body = true
                break
              elsif p == @body
                in_body = true
                break
              end
              p = p.parent
            end
          else
            p = h1.parent
            while p
              if p == node
                in_node = true
                in_body = true
                break
              elsif p == @body
                in_body = true
                break
              elsif !p.element?
                dead = true
                break
              end
              tc = tag_dispatch[p.name]
              if tc
                if tc == TAG_JUNK || tc == TAG_META || tc == TAG_MEDIA ||
                   (tc == TAG_IFRAME && !Preprocessor.video_embed?(p["src"]))
                  dead = true
                  break
                elsif tc == TAG_PRE
                  in_pre = true
                  if line_number_between?(h1, p, td_only: false)
                    dead = true
                    break
                  end
                elsif tc == TAG_TABLE && p.key?("class")
                  if line_number_between?(h1.parent, p, td_only: true)
                    dead = true
                    break
                  end
                end
              end
              p = p.parent
            end
            h1_checked[i] = in_pre if in_body && !in_node
          end
          unless in_body
            h1s.delete_at(i)
            h1_logo.delete_at(i)
            h1_checked.delete_at(i)
            if !dead && @h1s_pre_walk
              @h1s_pre_walk = false
              if removed_controls && !removed_controls.empty? &&
                 !check_removed_control_h1s(removed_controls, removed_control_parents)
                return false
              end
            end
            next
          end
          unless in_node
            is_logo = h1_logo[i]
            if is_logo.nil?
              is_logo = h1_logo[i] = logo_for_page_like?(
                h1, in_pre: in_pre,
                    removed_controls: removed_h1_a_controls,
                    removed_control_parents: removed_h1_a_control_parents
              )
            end
            return false unless is_logo
          end

          i += 1
        end
        true
      end

      def alive_before_hidden?(el, stop_at = @body)
        tag_dispatch = FUSED_TAG_DISPATCH
        p = el
        while p && p != stop_at
          return false unless p.element?

          tc = tag_dispatch[p.name]
          if tc
            if tc == TAG_JUNK || tc == TAG_META ||
               (tc == TAG_IFRAME && !Preprocessor.video_embed?(p["src"]))
              return false
            elsif tc == TAG_MEDIA
              return false unless media_keeps?(p, el)
            elsif tc == TAG_PRE
              return false if p != el && line_number_between?(el, p, td_only: false)
            elsif tc == TAG_TABLE && p.key?("class")
              return false if p != el && line_number_between?(el, p, td_only: true)
            end
          end
          p = p.parent
        end
        true
      end

      def collect_detached_panel_ids(nodes, ids)
        nodes.each do |node|
          ac = node["aria-controls"]
          ac.split.each { |id| ids << id } if ac
          next unless node.first_element_child

          node.css_impl("[aria-controls]").to_a.each do |control|
            next unless alive_before_hidden?(control, node)

            control["aria-controls"].split.each { |id| ids << id }
          end
        end
      end

      def check_removed_control_h1s(removed_controls, removed_control_parents = nil)
        idx = @checked_controls_idx || 0
        len = removed_controls.size
        while idx < len
          rc = removed_controls[idx]
          rc_parent = removed_control_parents && removed_control_parents[idx]
          idx += 1
          next unless rc.first_element_child

          h1s = rc.css_impl("h1")
          next if h1s.empty?

          strip_junk_for_char_count(rc)
          if rc_parent && inside_ancestor_named?(rc_parent, "pre")
            remove_line_numbers_in(rc, "pre")
          end
          h1s = rc.css_impl("h1")
          next if h1s.empty?
          next if rc_parent && inside_ancestor_named?(rc_parent, "nav")
          next if rc_parent && ancestor_home_link?(rc_parent)

          if h1s.to_a.any? { |h1| !logo_for_page_like?(h1) }
            @removed_control_title_h1 = true
            @checked_controls_idx = idx
            return false
          end
        end
        @checked_controls_idx = idx
        true
      end

      def remove_form_controls
        return remove_inputs if @full

        @body.css("form").to_a.each { |form| form.remove if utility_form?(form) }
        @body.css("input").to_a.each { |input| input.remove unless task_checkbox?(input) }
        after_button = nil
        @body.css("button").to_a.each do |button|
          if disclosure_button?(button) || (button != after_button && Preprocessor.sentence_button!(button))
            button.replace(button.children)
          else
            after_button = Preprocessor.next_in_row(button)
            button.remove
          end
        end
        @body.css("label").to_a.each { |label| label.remove if label["for"] || Dom.ancestors_named(label, "form").any? }
        @body.css("form").to_a.each { |form| form.remove if leftover_form?(form) }
      end

      private

      def remove_hidden(initial_total = nil, removed_controls = nil, kept_hidden = nil,
                        removed_control_parents: nil, removed_h1_a_controls: nil,
                        removed_h1_a_control_parents: nil,
                        removed_panel_hidden: nil, pre_panel_ids: nil)
        candidates = @body.css_impl(HIDDEN_CANDIDATES)
        return if candidates.empty?

        @doc_numbered = true

        if pre_panel_ids
          @panel_ids = pre_panel_ids
        else
          ids = @body.css_impl("[aria-controls]").to_a.flat_map { |control| control["aria-controls"].split }.to_set
          collect_detached_panel_ids(removed_controls, ids) if removed_controls && !removed_controls.empty?
          collect_detached_panel_ids(removed_panel_hidden, ids) if removed_panel_hidden && !removed_panel_hidden.empty?
          @panel_ids = ids
        end

        total = initial_total || Dom.char_count(@body.content)
        candidates.to_a.each do |node|
          next if kept_hidden && kept_hidden.include?(node)
          next unless hidden?(node)

          nc = node.content
          if total > 500 && nc.bytesize > 150 && Dom.char_count(nc) > total * 0.3 &&
             (if removed_controls
                page_like_in_body?(node, removed_controls, removed_control_parents,
                                   removed_h1_a_controls: removed_h1_a_controls,
                                   removed_h1_a_control_parents: removed_h1_a_control_parents)
              else
                page_like?(node)
              end)
            next
          end

          node.remove
        end
      end

      def page_like?(node)
        titles(node).size == titles(@body).size
      end

      # A site logo marked up as an <h1> is on every page, outside any wrapper.
      def titles(root)
        root.css("h1").reject { |h1| logo?(h1) }
      end

      def logo?(h1)
        return true if Dom.ancestors_named(h1, "nav").any?
        return !h1.at_css("img").nil? if Dom.text(h1).empty?

        home = [*Dom.ancestors_named(h1, "a"), *h1.css("a")].find { |link| home_link?(link["href"].to_s.strip) }
        !home.nil? && Dom.text(h1).length <= Dom.text(home).length
      end

      def logo_for_page_like?(h1, in_pre: false, removed_controls: nil, removed_control_parents: nil)
        return true if Dom.ancestors_named(h1, "nav").any?

        if h1.first_element_child
          strip_junk_for_char_count(h1)
          remove_line_numbers_in(h1, "pre") if in_pre
        end
        extra_h1 = nil
        if removed_controls && removed_control_parents && !removed_controls.empty?
          extra_h1 = removed_controls_under(h1, removed_controls, removed_control_parents)
        end
        h1_text_len = Dom.text(h1).length
        if extra_h1
          extra_h1.each do |rc|
            strip_junk_for_char_count(rc)
            remove_line_numbers_in(rc, "pre") if in_pre
            h1_text_len += Dom.text(rc).length
          end
        end
        if h1_text_len.zero?
          return true unless h1.at_css("img").nil?
          return extra_h1 ? extra_h1.any? { |rc| !rc.at_css("img").nil? } : false
        end

        links = Dom.ancestors_named(h1, "a")
        links.concat(h1.css("a").to_a) if h1.first_element_child
        extra_h1&.each { |rc| links.concat(rc.css("a")) }
        links.each do |link|
          href = link["href"]
          if href.nil? || href.empty? || (href.getbyte(0) <= 32 && UrlResolver.normalize(href).empty?)
            restore_link_target(link)
          end
        end
        home = links.find { |link| home_link?(link["href"].to_s.strip) }
        return false if home.nil?

        home_len = Dom.text(home).length
        if removed_controls && removed_control_parents && !removed_controls.empty?
          extra_home = removed_controls_under(home, removed_controls, removed_control_parents)
          extra_home&.each do |rc|
            strip_junk_for_char_count(rc)
            home_len += Dom.text(rc).length
          end
        end
        h1_text_len <= home_len
      end

      def removed_controls_under(target, removed_controls, removed_control_parents)
        found = nil
        i = 0
        len = removed_controls.size
        while i < len
          p = removed_control_parents[i]
          while p
            if p == target
              (found ||= []) << removed_controls[i]
              break
            end
            break if p == @body

            p = p.parent
          end
          i += 1
        end
        found
      end

      def inside_ancestor_named?(node, name)
        cur = node
        while cur && cur != @body
          return true if cur.name == name

          cur = cur.parent
        end
        false
      end

      def ancestor_home_link?(node)
        cur = node
        while cur && cur != @body
          if cur.name == "a"
            href = cur["href"]
            if href.nil? || href.empty? || (href.getbyte(0) <= 32 && UrlResolver.normalize(href).empty?)
              restore_link_target(cur)
              href = cur["href"]
            end
            return true if home_link?(href.to_s.strip)
          end
          cur = cur.parent
        end
        false
      end

      def line_number_between?(start_node, ancestor, td_only:)
        cur = start_node
        while cur && cur != ancestor
          return true if (!td_only || cur.name == "td") && (cl = cur["class"]) && cl.downcase.match?(LINE_NUMBERS)

          cur = cur.parent
        end
        false
      end

      def media_keeps?(media, el)
        return false if media.key?("muted") || playable_source(media).nil?
        return media == el if standalone_player?(media)
        return false if media == el || hidden_player?(media)

        cur = el
        cur = cur.parent while cur && cur.parent != media
        !cur.nil? && (cur.name == "img" || cur.name == "picture")
      end

      def home_link?(href)
        !href.empty? && href.match?(HOME_LINK)
      end

      def hidden?(node)
        return !disclosure?(node) if node.key?("hidden") && node["hidden"] != "until-found"
        if node["aria-hidden"] == "true"
          cl = node["class"]
          return (!cl || !cl.include?("fallback-image")) && !closed_panel?(node)
        end
        style = node["style"]
        return !disclosure?(node) if style && style.match?(HIDDEN_STYLE)

        hidden_by_class?(node, style) && !disclosure?(node)
      end

      # As hidden? judges it, without the panels and page wrappers a player
      # never is.
      def hidden_player?(media)
        return true if media.key?("hidden") && media["hidden"] != "until-found"
        return !media["class"].to_s.include?("fallback-image") if media["aria-hidden"] == "true"

        media["style"].to_s.match?(HIDDEN_STYLE) || hidden_by_class?(media)
      end

      def hidden_by_class?(node, style = node["style"])
        cl = node["class"]
        return false unless cl

        classes = cl.split
        return false if classes.any? { |c| c.match?(RESPONSIVE_SHOW) }

        classes.any? { |c| HIDDEN_CLASSES.include?(c) } ||
          (classes.any? { |c| FORM_MESSAGES.include?(c) } && !(style && style.match?(SHOWN_STYLE)))
      end

      def panel_ids
        @panel_ids ||= @body.css_impl("[aria-controls]").to_a.flat_map { |control| control["aria-controls"].split }.to_set
      end

      def disclosure?(node)
        node["role"] == "tabpanel" || Dom.signature(node).match?(Patterns::DISCLOSURE) || accordion_panel?(node)
      end

      def accordion_panel?(node)
        (node.key?("aria-labelledby") || node["role"] == "region") && (id = node["id"]) && panel_ids.include?(id)
      end

      # Accordions and tabs mark closed panels aria-hidden, but icons and the
      # full text behind "read more" are aria-hidden too, so a panel only counts
      # when a control on the page opens it or a tab labels it.
      def closed_panel?(node)
        (node.key?("aria-labelledby") || ((id = node["id"]) && panel_ids.include?(id))) && disclosure?(node)
      end

      # Converting the whole page keeps the text of forms, buttons and labels.
      def remove_inputs
        @body.css_impl("input").to_a.each { |input| input.remove unless task_checkbox?(input) }
        @body.css_impl("button").to_a.each { |button| button.replace(button.children) }
      end

      # Only a prompt such as "Search:" is left once the controls are gone.
      def leftover_form?(form)
        text = Dom.text(form)
        text.length < 30 && !text.match?(DIGIT) && form.at_css_impl("img").nil?
      end

      def task_checkbox?(input)
        input["type"].to_s.casecmp?("checkbox") && input.parent&.name == "li"
      end

      # Search boxes, sign-ups and logins. Forms that wrap real content (ASP.NET
      # pages, product option pickers) are left alone.
      def utility_form?(form, has_inputs = true)
        return false if Dom.char_count(form.content) >= 300
        return true if form["role"] == "search"

        if has_inputs
          form.css_impl("input[type]").each do |input|
            type = input["type"]
            return true if type && UTILITY_INPUT_TYPES.include?(type.downcase)
          end
        end
        action = form["action"]
        return true if action && action.match?(UTILITY_ACTION)

        Dom.signature(form).match?(Patterns::NOISE)
      end

      # Accordion triggers usually carry the question text of an FAQ.
      def disclosure_button?(button)
        parent = button.parent
        return false unless button.key?("aria-expanded") || button.key?("aria-controls") || (parent && Dom.heading?(parent))

        Dom.text(button).count(" ") >= 2
      end
    end
    include Visibility
  end
end
