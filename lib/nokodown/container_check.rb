# frozen_string_literal: true

module Nokodown
  # Readability's conditional cleaning for one container: what it holds (link
  # density, images per paragraph, inputs, embeds) decides whether it is prose
  # or page furniture.
  class ContainerCheck
    HEADINGS = "h1, h2, h3, h4, h5, h6"
    TEXTISH = "span, li, td, blockquote, dl, div, img, ol, p, pre, table, ul"
    TEXTISH_NAMES = Set.new(TEXTISH.split(", ")).freeze
    AD_WORDS = /\A(?:ad(?:vertising|vertisement)?|pub(?:licité)?|werb(?:ung)?|广告|Реклама|Anuncio)\z/i.freeze
    LOADING_WORDS = /\A(?:(?:loading|正在加载|Загрузка|chargement|cargando)(?:…|\.\.\.)?)\z/i.freeze
    POST_BODY_SHARE = 0.8
    PLAYER_CLASS = /media/.freeze
    PLAYERS = "video, audio"
    EMBEDS = "object, embed, iframe"
    AD_LEN_MASK = 0b10111110111100
    NON_ASCII_WS = /[^\t\n\v\f\r \0]/.freeze

    module SharedChecks
      private

      def raw_content
        @raw_content ||= @node.content
      end

      def text
        @text ||= Dom.squish(raw_content)
      end

      def blank_content?(str)
        return true if str.empty?
        return !str.match?(NON_ASCII_WS) if str.ascii_only?

        Dom.squish(str).empty?
      end

      def single_element_items?
        ch = @node.first_element_child
        while ch
          fc = ch.first_element_child
          return false if fc && fc.next_element

          ch = ch.next_element
        end
        true
      end

      def has_video_embed?(embeds)
        embeds.any? do |embed|
          embed.attribute_nodes.any? { |attr| Preprocessor.video_embed?(attr.value) }
        end
      end

      def density(selector, extra = 0)
        return 0.0 if text_empty?

        sum = extra
        @node.css_impl(selector).each do |child|
          c = child.content
          sum += Dom.squish!(c).length unless c.empty?
        end
        sum.fdiv(text.length)
      end
    end
    include SharedChecks


    def initialize(node, content_length, paragraph_keys, memo = {})
      @node = node
      @raw_content = nil
      @text = nil
      @content_length = content_length
      @paragraph_keys = paragraph_keys
      @memo = memo
    end

    def self.forget(memo, node)
      memo.delete(:tables) if node.name == "table" || node.at_css("table") || Dom.ancestors_named(node, "table").any?
      memo.delete(:posts) if Dom.thread?(node)
    end

    def remove?
      return false if majority? || forum_post?

      ancestors = Dom.ancestors_named(@node, "table", "code", "pre")
      tables, code = ancestors.partition { |ancestor| ancestor.name == "table" }
      return false if code.any? || data_table_involved?(tables)
      return true if weight.negative?
      return false if raw_content.count(",") >= 10 || video_embed?
      return true if ad_or_loading_word?

      suspicious? && !image_gallery?
    end

    private

    def node_name
      @name ||= @node.name
    end

    # Page builders (Elementor, Divi) wrap whole articles in "widget" and
    # "module" containers; class weight alone must not delete the article.
    def majority?
      limit = @content_length * 0.5
      return false if raw_content.bytesize <= limit

      text.length > limit
    end

    def text_empty?
      @text ? @text.empty? : blank_content?(raw_content)
    end

    # Longest AD_WORDS / LOADING_WORDS match is 13 characters ("advertisement").
    def ad_or_loading_word?
      return false if Dom.squishes_longer?(raw_content, 16)

      t = text
      !t.empty? && (t.match?(AD_WORDS) || t.match?(LOADING_WORDS))
    end

    # "media" in a class is Readability's sign of social-media widgets, but on
    # a container holding a player it names the player.
    def weight
      @weight ||= Scorer.cleaning_weight(@node, ignore: (PLAYER_CLASS if player?))
    end

    def data_table_involved?(outer_tables)
      key = Dom.key(@node)
      return true if (node_name == "table" && data_table?(@node)) || holders_of_data_tables.include?(key)

      outer_tables ? outer_tables.any? { |table| data_table?(table) } : false
    end

    def holders_of_data_tables
      tables = (@memo[:tables] ||= {})
      tables[:holders] ||= @memo.fetch(:root, @node).css("table").each_with_object(Set.new) do |table, keys|
        next unless data_table?(table)

        keys << Dom.key(table)
        table.ancestors.each { |ancestor| keys << Dom.key(ancestor) if ancestor.element? }
      end
    end

    def data_table?(table)
      verdicts = ((@memo[:tables] ||= {})[:verdicts] ||= {})
      key = Dom.key(table)
      verdicts.key?(key) ? verdicts[key] : (verdicts[key] = Tables.data_table?(table))
    end

    def post_length(post)
      lengths = (@memo[:posts] ||= {})
      lengths[Dom.key(post)] ||= Dom.text(post).length
    end

    def forum_post?
      return false unless Dom.thread?(@node)
      return true if Dom.thread_post?(@node)

      post = @node.ancestors.find { |ancestor| ancestor.element? && Dom.thread_post?(ancestor) }
      !post.nil? && text.length >= post_length(post) * POST_BODY_SHARE
    end

    # Native players the preprocessor kept play a file, so they are content.
    def player?
      return @player if defined?(@player)

      @player = !none_in_root?(PLAYERS) && !@node.at_css(PLAYERS).nil?
    end

    # Most roots hold no player, embed, input, image or list item. Asking the
    # root once spares asking each container in it; removing containers
    # never adds any. A check without a root asks its own node. Each tag is
    # asked on its own: a selector list numbers the page's nodes, and later
    # lists sort their results by those numbers.
    def none_in_root?(selector)
      root = @memo[:root]
      return false unless root

      absent = (@memo[:absent] ||= {})
      absent.fetch(selector) { absent[selector] = selector.split(", ").all? { |name| root.at_css(name).nil? } }
    end

    def video_embed?
      return true if player?

      has_video_embed?(embeds)
    end

    def suspicious?
      too_many_images? || too_many_list_items? || too_many_inputs? || short_with_links? ||
        too_linky? || suspicious_embeds? || no_text_containers?
    end

    def too_many_images?
      !figure_child? && images > 1 && paragraphs.fdiv(images) < 0.5
    end

    def too_many_list_items?
      list_items > 100 && !list? && list_items - 100 > paragraphs
    end

    def too_many_inputs?
      return false if none_in_root?("input")

      inputs = @node.css("input").count { |input| !Dom.task_checkbox?(input) }
      inputs.positive? && inputs > paragraphs / 3
    end

    def short_with_links?
      return false if Dom.squishes_longer?(raw_content, 24)

      text.length < 25 && !list? && !figure_child? && heading_density < 0.9 &&
        (images.zero? || images > 2) && link_density.positive?
    end

    def too_linky?
      (!list? && weight < 25 && link_density > 0.2) || (weight >= 25 && link_density > 0.5)
    end

    def suspicious_embeds?
      count = embeds.size
      count > 1 || (count == 1 && !Dom.squishes_longer?(raw_content, 74) && text.length < 75)
    end

    # PARAGRAPH_BREAKERS is a subset of TEXTISH_NAMES, so any non-blank text
    # is either own text or inside a TEXTISH descendant.
    def no_text_containers?
      images.zero? && text_empty?
    end

    # Galleries survive as long as every list item is a single image.
    def image_gallery?
      list? && images == list_items && single_element_items?
    end

    def paragraphs
      @paragraphs ||=
        @node.css("p").size + @node.css("div").count { |div| @paragraph_keys.include?(Dom.key(div)) }
    end

    def embeds
      @embeds ||=
        none_in_root?(EMBEDS) ? [] : @node.css(EMBEDS)
    end

    def list_items
      @list_items ||=
        none_in_root?("li") ? 0 : @node.css("li").size
    end

    def images
      @images ||=
        none_in_root?("img") ? 0 : @node.css("img").size
    end

    def list?
      return @list if defined?(@list)

      name = node_name
      @list = name == "ul" || name == "ol" || density("ul, ol") > 0.9
    end

    def figure_child?
      return @figure_child if defined?(@figure_child)

      @figure_child = Dom.ancestors_named(@node, "figure").any?
    end

    def link_density
      @link_density ||= begin
        if text_empty?
          0.0
        else
          linked = @node.css_impl("a").to_a.sum do |anchor|
            c = anchor.content
            next 0.0 if c.empty?

            len = Dom.squish!(c).length
            next 0.0 if len == 0

            href = anchor["href"]
            w = href && href.getbyte(0) == 35 ? Stats::FRAGMENT_LINK_WEIGHT : 1.0
            len * w
          end
          linked.to_f / text.length
        end
      end
    end

    def heading_density
      return 0.0 if text_empty?

      density(HEADINGS)
    end
  end
end
