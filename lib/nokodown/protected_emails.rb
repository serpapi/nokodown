# frozen_string_literal: true

module Nokodown
  # Addresses Cloudflare replaces with "[email protected]", kept in hex
  # masked with a one-byte key.
  module ProtectedEmails
    CLOUDFLARE_LINK = %r{\A(?:(?:https?:)?//[^/]+)?/cdn-cgi/l/email-protection(?:#(\h+))?\z}i.freeze
    EMAIL = /\A[^\s@]+@[^\s@]+\.[^\s@]+\z/.freeze

    module_function

    def reveal(nodes)
      nodes.each do |root|
        root.css("[data-cfemail]").each { |node| reveal_cloudflare(node) }
        root.css("a[href*='/cdn-cgi/l/email-protection']").each { |link| relink(link) }
      end
    end

    def reveal_cloudflare(node)
      email = decode(node["data-cfemail"])
      return unless email

      node.content = email
      node["href"] = "mailto:#{email}" if node.name == "a"
    end

    def relink(link)
      match = link["href"].to_s.strip.match(CLOUDFLARE_LINK)
      return unless match

      email = match[1] ? decode(match[1]) : Dom.text(link)
      link["href"] = "mailto:#{email}" if email&.match?(EMAIL)
    end

    def decode(hex)
      bytes = [hex.to_s].pack("H*").bytes
      key = bytes.shift
      email = bytes.map { |byte| byte ^ key }.pack("C*").force_encoding(Encoding::UTF_8)
      email if email.valid_encoding? && email.match?(EMAIL)
    end
  end
end
