# frozen_string_literal: true

module Nokodown
  # Addresses Cloudflare replaces with "[email protected]", kept in hex
  # masked with a one-byte key.
  module ProtectedEmails
    CLOUDFLARE_LINK = %r{\A(?:(?:https?:)?//[^/]+)?/cdn-cgi/l/email-protection(?:#(\h+))?\z}i.freeze
    EMAIL = /\A[^\s@]+@[^\s@]+\.[^\s@]+\z/.freeze
    COMBINED_SELECTOR = ":is([data-cfemail], a[href*='/cdn-cgi/l/email-protection'])"
    COMBINED_WITH_CARD_SELECTOR = ":is([data-cfemail], [data-nokodown-likes], " \
                                  "a:is([href*='/cdn-cgi/l/email-protection'], [aria-labelledby]))"
    COMBINED_WITH_OVERLAYS_SELECTOR = ":is([data-cfemail], " \
                                      "a:is([href*='/cdn-cgi/l/email-protection'], [aria-labelledby]))"

    module_function

    def reveal(nodes)
      mutated = false
      nodes.each do |root|
        hits = root.css_impl(COMBINED_SELECTOR)
        next if hits.empty?

        links = nil
        hits.each do |node|
          if node.key?("data-cfemail")
            mutated = true if reveal_cloudflare(node)
            if node.name == "a" && (href = node["href"]) && href.include?("/cdn-cgi/l/email-protection")
              (links ||= []) << node
            end
          else
            (links ||= []) << node
          end
        end
        links&.each { |link| mutated = true if relink(link) }
      end
      mutated
    end

    # Reveals Cloudflare-masked emails and drops card furniture in one scan.
    def reveal_and_remove_furniture(nodes, has_likes: true)
      selector = has_likes ? COMBINED_WITH_CARD_SELECTOR : COMBINED_WITH_OVERLAYS_SELECTOR
      likes_attr = CardFurniture::LIKES
      mutated = false
      overlays = nil
      nodes.each do |root|
        hits = root.css_impl(selector)
        next if hits.empty?

        links = nil
        likes = nil
        hits.each do |node|
          if node.key?("data-cfemail")
            mutated = true if reveal_cloudflare(node)
          end
          if has_likes && node.key?(likes_attr)
            (likes ||= []) << node
          end
          if node.name == "a"
            if (href = node["href"]) && href.include?("/cdn-cgi/l/email-protection")
              (links ||= []) << node
            end
            if node.key?("aria-labelledby")
              (overlays ||= []) << [node, root]
            end
          end
        end
        links&.each { |link| mutated = true if relink(link) }
        likes&.each do |counter|
          if CardFurniture.after_text?(counter, root)
            counter.remove
            mutated = true
          end
        end
      end
      if overlays
        mutated = true if CardFurniture.remove_overlays(overlays, nodes)
      end
      mutated
    end

    def reveal_cloudflare(node)
      email = decode(node["data-cfemail"])
      return false unless email

      node.content = email
      node["href"] = "mailto:#{email}" if node.name == "a"
      true
    end

    def relink(link)
      match = link["href"].to_s.strip.match(CLOUDFLARE_LINK)
      return false unless match

      email = match[1] ? decode(match[1]) : Dom.text(link)
      return false unless email&.match?(EMAIL)

      link["href"] = "mailto:#{email}"
      true
    end

    def decode(hex)
      bytes = [hex.to_s].pack("H*").bytes
      key = bytes.shift
      email = bytes.map { |byte| byte ^ key }.pack("C*").force_encoding(Encoding::UTF_8)
      email if email.valid_encoding? && email.match?(EMAIL)
    end
  end
end
