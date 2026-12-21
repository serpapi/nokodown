# frozen_string_literal: true

require "nokolexbor"

require_relative "nokodown/version"
require_relative "nokodown/charset"
require_relative "nokodown/dom"
require_relative "nokodown/stats"
require_relative "nokodown/stats/fused_walk"
require_relative "nokodown/stats/fused_cleanup"
require_relative "nokodown/patterns"
require_relative "nokodown/patterns/prefilters"
require_relative "nokodown/heading_anchors"
require_relative "nokodown/tables"
require_relative "nokodown/url_resolver"
require_relative "nokodown/site_name"
require_relative "nokodown/metadata"
require_relative "nokodown/protected_emails"
require_relative "nokodown/leaked_markup"
require_relative "nokodown/card_furniture"
require_relative "nokodown/preprocessor"
require_relative "nokodown/preprocessor/media"
require_relative "nokodown/preprocessor/visibility"
require_relative "nokodown/member_panel"
require_relative "nokodown/post_attribution"
require_relative "nokodown/boilerplate"
require_relative "nokodown/boilerplate/card_groups"
require_relative "nokodown/product_reviews"
require_relative "nokodown/teasers"
require_relative "nokodown/scorer"
require_relative "nokodown/content_locator"
require_relative "nokodown/container_check"
require_relative "nokodown/container_check/tree_index"
require_relative "nokodown/container_check/indexed_checker"
require_relative "nokodown/pruner"
require_relative "nokodown/pruner/link_clusters"
require_relative "nokodown/pruner/article_passes"
require_relative "nokodown/pruner/calls_to_action"
require_relative "nokodown/pruner/related_sections"
require_relative "nokodown/markdown/text"
require_relative "nokodown/markdown/image"
require_relative "nokodown/markdown/code_block"
require_relative "nokodown/markdown/inline"
require_relative "nokodown/markdown/redundant_images"
require_relative "nokodown/markdown/table"
require_relative "nokodown/markdown/renderer"
require_relative "nokodown/markdown/list_formatter"
require_relative "nokodown/markdown/cleanup"
require_relative "nokodown/markdown/image_cleanup"
require_relative "nokodown/result"
require_relative "nokodown/extractor"

module Nokodown
  # Extracts the content of an HTML page as Markdown, plus page metadata.
  #
  #   result = Nokodown.extract(html, url: "https://example.com/post")
  #   result.markdown
  #   result.title
  #
  # Options:
  #   url:          page URL, used to resolve relative links and images
  #   main_content: true (default) keeps only the main content; false converts
  #                 the whole page, or a selection of it, as it is: only invisible
  #                 elements, scripts, form inputs and punctuation-only lines go
  #   title:        prepend the page title as an H1 when the content has none;
  #                 a page with no content gives empty Markdown, not the title
  #   images:       include images
  #   links:        keep links; false renders link text only
  #   max_length:   nil (default) or the most characters of Markdown to return;
  #                 the result is the start of what nil gives, cut there
  def self.extract(html, **options)
    Extractor.new(html, **options).call
  end

  def self.to_markdown(html, **options)
    extract(html, **options).markdown
  end
end
