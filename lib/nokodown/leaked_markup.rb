# frozen_string_literal: true

module Nokodown
  # Alt text a CMS filled with escaped markup ("Pinot Noir <br /> Presqu'ile").
  module LeakedMarkup
    # A closing tag or "<br />"; "30 Years of <br> Tags" names the tag.
    TAG = %r{</?[a-z][a-z\d-]*(?:\s[^<>]*)?/?>}i.freeze
    ESCAPED_MARKUP = %r{</[a-z][a-z\d-]*\s*>|<br\s*/>}i.freeze
    LINE_BREAK = %r{<(?:br|/?div|/?p)(?:\s[^<>]*)?/?>}i.freeze
    TEXT_LESS_THAN = /(?!#{TAG.source})</i.freeze

    module_function

    def clean(root)
      root.css("img[alt*='<']").each { |img| clean_alt(img) }
    end

    # A formula's alt is its TeX source.
    def clean_alt(img)
      alt = img["alt"]
      return if img["class"].to_s.include?("mwe-math-fallback-image") || !alt.match?(ESCAPED_MARKUP)

      html = alt.gsub(TEXT_LESS_THAN, "&lt;").gsub(LINE_BREAK, " ")
      img["alt"] = Dom.text(img.document.fragment(html))
    end
  end
end
