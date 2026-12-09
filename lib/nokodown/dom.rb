# frozen_string_literal: true

require "set"

module Nokodown
  module Dom
    # Maps Nokolexbor nodes by C-node identity (Node#==), even on Nokolexbor
    # releases where Node#hash and Node#eql? use wrapper identity instead.
    class NodeMap
      NOT_FOUND = Object.new.freeze
      USE_POINTER_ID = Nokolexbor::Node.method_defined?(:pointer_id)
      private_constant :NOT_FOUND, :USE_POINTER_ID

      def initialize
        @by_key = {}
      end

      if USE_POINTER_ID
        def [](node)
          @by_key[node.pointer_id]
        end

        def fetch(node, default = NOT_FOUND)
          @by_key.fetch(node.pointer_id, default)
        end

        def []=(node, value)
          @by_key[node.pointer_id] = value
        end

        def add?(node)
          pid = node.pointer_id
          return false if @by_key.key?(pid)

          @by_key[pid] = true
          true
        end

        def include?(node)
          @by_key.key?(node.pointer_id)
        end
      else
        def [](node)
          val = fetch(node, NOT_FOUND)
          val.equal?(NOT_FOUND) ? nil : val
        end

        def fetch(node, default = NOT_FOUND)
          slot = @by_key[Dom.key(node)]
          return default if slot.nil?

          if slot.is_a?(Array)
            return slot[1] if slot[0] == node

            return default
          end

          sub = slot[node.source_location]
          return default if sub.nil?
          return sub[1] if sub[0] == node
          return default if sub.size == 2

          lookup_chain(sub, node, default)
        end

        def []=(node, value)
          k = Dom.key(node)
          slot = @by_key[k]
          if slot.nil?
            @by_key[k] = [node, value]
            return value
          end

          if slot.is_a?(Array)
            if slot[0] == node
              slot[1] = value
              return value
            end
            sub_hash = {}
            @by_key[k] = sub_hash
            insert_sub(sub_hash, slot[0], slot[1])
            insert_sub(sub_hash, node, value)
          else
            insert_sub(slot, node, value)
          end
          value
        end

        def add?(node)
          return false unless fetch(node, NOT_FOUND).equal?(NOT_FOUND)

          self[node] = true
          true
        end

        def include?(node)
          !fetch(node, NOT_FOUND).equal?(NOT_FOUND)
        end

        private

        def insert_sub(sub_hash, node, value)
          loc = node.source_location
          sub = sub_hash[loc]
          if sub.nil?
            sub_hash[loc] = [node, value]
            return
          end
          if sub.size == 2
            if sub[0] == node
              sub[1] = value
            else
              sub_hash[loc] = [sub[0], sub[1], node, value, 0]
            end
            return
          end
          n = sub.size - 1
          i = 0
          while i < n
            if sub[i] == node
              sub[i + 1] = value
              return
            end
            i += 2
          end
          sub[n] = node
          sub << value
          sub << 0
        end

        def lookup_chain(sub, node, default)
          n = sub.size - 1
          cur = sub[n]
          i = cur
          while i < n
            if sub[i] == node
              nxt = i + 2
              sub[n] = nxt < n ? nxt : 0
              return sub[i + 1]
            end
            i += 2
          end
          i = 0
          while i < cur
            if sub[i] == node
              nxt = i + 2
              sub[n] = nxt < n ? nxt : 0
              return sub[i + 1]
            end
            i += 2
          end
          default
        end
      end
    end

    BLOCK = Set.new(%w[
      address article aside blockquote body caption center dd details dialog dir div dl dt
      fieldset figcaption figure footer form h1 h2 h3 h4 h5 h6 header hgroup hr html iframe
      legend li main menu nav ol p pre section summary table tbody td tfoot th thead tr ul
    ]).freeze

    HEADINGS = Set.new(%w[h1 h2 h3 h4 h5 h6]).freeze

    # Elements that stop Readability from treating a div as a paragraph.
    PARAGRAPH_BREAKERS = Set.new(%w[blockquote dl div img ol p pre table ul]).freeze
    PARAGRAPH_BREAKER_SELECTOR = PARAGRAPH_BREAKERS.to_a.join(", ").freeze

    # The elements the HTML parser reopens after a block cuts them.
    FORMATTING = Set.new(%w[a b big code em font i nobr s small strike strong tt u]).freeze
    FORMATTING_XPATH = FORMATTING.map { |name| ".//#{name}" }.join("|").freeze

    CODE = %w[pre code].freeze

    NBSP = "\u00A0"
    WHITESPACE = " \t\n\r\f\u00A0"
    ASCII_WHITESPACE = " \t\n\r\f"
    HTML_WS = /[ \t\n\f\r]+/.freeze

    # Every character [[:space:]] matches. tr/squeeze is several times faster
    # than a regex gsub on large subtrees.
    UNICODE_SPACES = "\t\n\v\f\r\u0085\u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000"
    ASCII_SPACES = "\t\n\v\f\r"
    # The other characters of UNICODE_SPACES, as UTF-8 bytes.
    NON_ASCII_SPACE_BYTES = Regexp.new(
      "\xC2[\x85\xA0]|\xE1\x9A\x80|\xE2\x80[\x80-\x8A\xA8\xA9\xAF]|\xE2\x81\x9F|\xE3\x80\x80".b, Regexp::NOENCODING
    )
    # The first bytes of those sequences, the share of a text's bytes past
    # which they are replaced faster as characters, and the length below
    # which counting them costs more than it saves.
    SPACE_LEADS = ["\xC2".b, "\xE1".b, "\xE2".b, "\xE3".b].map(&:freeze).freeze
    SPACE_LEADS_BYTES = SPACE_LEADS.join.b.freeze
    DENSE_LEADS = 20
    DENSE_MIN = 16
    B_ZERO = "\x00".b.freeze
    B_VT = "\x0B".b.freeze
    B_85 = "\x85".b.freeze
    B_A0 = "\xA0".b.freeze
    B_E1 = "\xE1".b.freeze
    B_E2 = "\xE2".b.freeze
    B_E3 = "\xE3".b.freeze
    NBSP_BYTES = "\xC2\xA0".b.freeze
    NEL_BYTES = "\xC2\x85".b.freeze
    OGHAM_SPACE_BYTES = "\xE1\x9A\x80".b.freeze
    IDEOGRAPHIC_SPACE_BYTES = "\xE3\x80\x80".b.freeze
    # What squish can drop: spaces, and a NUL that strip takes off the end.
    ASCII_BLANKS = "#{ASCII_SPACES} \0"
    # Bytes that start no more characters than there are blanks among them:
    # the ASCII blanks, and every first byte of a non-ASCII space.
    BLANK_BYTES = [*ASCII_BLANKS.chars, *SPACE_LEADS].map { |byte| byte.b.freeze }.freeze
    BLANK_BYTES_STR = BLANK_BYTES.join.b.freeze
    # What squish changes in ASCII text: a space other than a blank, two
    # blanks in a row, or a blank or NUL at either end.
    UNSQUISHED = /[\t\n\v\f\r]|  |\A[ \0]|[ \0]\z/.freeze
    SHORT_TEXT = 96
    DIRECT_COUNT_LIMIT = 4096
    SAMPLE_LIMITS = 8

    # Nokolexbor returns a new Ruby object every time a node is read, so nodes
    # cannot be hash keys. Elements get a numbered attribute to key on instead.
    KEY = "data-nokodown-key"
    # Internal key used while Stats defers writing KEY; HTML5 replaces U+0000
    # in parsed attribute names with U+FFFD, so page markup cannot collide with it.
    FUSED_KEY = "\x00k"

    UUID = /\h{8}-\h{4}-\h{4}-\h{4}-\h{12}/.freeze
    UUID_PIVOT = /-\h{4}-\h{4}-\h{4}-\h{12}(?<=\h{8}-\h{4}-\h{4}-\h{4}-\h{12})/.freeze
    UUID_PIVOT_LOWER = Regexp.new(
      ("-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}" \
       "(?<=[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})").b,
      Regexp::NOENCODING
    ).freeze
    # A shorter name cannot hold one, so it is not searched.
    UUID_LENGTH = 36
    # One level of brackets may nest ("[&>[data-slot=icon]]"). Possessive, so
    # a run of unclosed "[" is not rescanned from each one.
    ARBITRARY_VALUE = /\[(?:[^\s\[\]]|\[[^\s\[\]]*+\])*+\]/.freeze
    CSS_MODULE_HASH = /__(?=[\w-]{0,4}[A-Z\d])[\w-]{5}(?![\w-])/.freeze
    CAMEL_CASE = /(?<=[a-z\d])(?=[A-Z])/.freeze
    SIG_UPPER_OR_BRACKET = Regexp.new("[A-Z\\[]".b, Regexp::NOENCODING).freeze
    UUID_PIVOT_ASCII = Regexp.new(UUID_PIVOT.source.b, Regexp::NOENCODING).freeze
    SIGNATURES = :nokodown_signatures
    CLASS_SIGNATURES = :nokodown_class_signatures
    SECONDARY = :nokodown_secondary
    WEIGHTS = :nokodown_weights
    CLEANING_WEIGHTS = :nokodown_cleaning_weights

    # On a forum, the replies sit in containers named like a comment section.
    # ContentLocator marks them and everything inside them, so the mark
    # survives the copy that article cleaning works on.
    THREAD = "data-nokodown-thread"

    ELEMENTS_XPATH = "descendant::*"

    # Set by HeadingAnchors on elements whose id is made from their heading.
    ANCHOR = "data-nokodown-anchor"
    KEY_STRINGS = Array.new(16_384) { |i| i.to_s.freeze }.freeze

    module_function

    # Numbers the elements in the order elements(root) lists them.
    def assign_keys(root, elements = elements(root))
      root[KEY] = "0"
      idx = 0
      len = elements.size
      while idx < len
        n = idx + 1
        elements[idx][KEY] = KEY_STRINGS[n] || n.to_s
        idx = n
      end
    end

    def key(node)
      node[KEY]
    end

    # The elements under root in document order, as css("*") lists them.
    # Lexbor's selector engine takes several times longer, and a walk from
    # Ruby twice as long. The axis is spelled out: ".//*" is evaluated as a
    # stream that stops 10,000 levels down.
    def elements(root)
      root.xpath(ELEMENTS_XPATH).to_a
    end

    # A node's children, text included, as an Array. Nokolexbor builds a
    # NodeSet and wraps every node again when it is read by index;
    # following the sibling pointers reads each node once.
    def children(node)
      found = []
      child = node.child
      while child
        found << child
        child = child.next_sibling
      end
      found
    end

    # A node's element children as an Array, read through the element
    # pointers like children above.
    def element_children(node)
      found = []
      child = node.first_element_child
      while child
        found << child
        child = child.next_element
      end
      found
    end

    # Root and the elements under it, children before their parent, in the
    # order Node#traverse yields them. Walking the element pointers skips
    # the text nodes and the NodeSet traverse builds for every element.
    def elements_bottom_up(root)
      found = []
      stack = [[root, root.first_element_child]]
      until stack.empty?
        entry = stack.last
        child = entry[1]
        if child
          entry[1] = child.next_element
          stack << [child, child.first_element_child]
        else
          stack.pop
          found << entry[0]
        end
      end
      found
    end

    def thread?(node)
      !node[THREAD].nil?
    end

    def mark_as_thread(node)
      node[THREAD] = "1"
      elements(node).each { |descendant| descendant[THREAD] = "1" }
    end

    def thread_post?(node)
      thread?(node) && secondary?(node)
    end

    # Keys of the <p>s and of the divs Readability would rewrite into <p>
    # (no block-level descendants). Breakers are rare, so marking their
    # ancestors, up to one already marked, is much faster than visiting every
    # node. But Lexbor copies a formatting element that a block cuts
    # (<a><div>…</a>) into elements sharing one attribute list, and so one
    # key, and then which copy holds the block decides. A root with such
    # copies keeps the bottom-up pass, which content selection and cleaning
    # were tuned with: there the copy visited last decides. The lists are
    # found with CSS rather than a faster XPath union: a CSS selector list
    # numbers the document's nodes to sort its results, copies inherit those
    # numbers, and later selector lists on a copy of the article return their
    # results in the order those numbers give.
    def paragraph_keys(root)
      return paragraph_keys_bottom_up(root) if shared_keys?(root)

      broken = Set.new
      root.css(PARAGRAPH_BREAKER_SELECTOR).to_a.each do |breaker|
        ancestor = breaker.parent
        ancestor = ancestor.parent while ancestor&.element? && broken.add?(key(ancestor))
      end

      candidates = root.css("p, div").to_a
      candidates << root if root.name == "p" || root.name == "div"
      candidates.each_with_object(Set.new) do |node, keys|
        key = key(node)
        keys << key if node.name == "p" || !broken.include?(key)
      end
    end

    def paragraph_keys_bottom_up(root)
      keys = Set.new
      breaks = {}
      elements_bottom_up(root).each do |node|
        key = key(node)
        breaks[key] = element_children(node).any? { |child| PARAGRAPH_BREAKERS.include?(child.name) || breaks[key(child)] }
        keys << key if node.name == "p" || (node.name == "div" && !breaks[key])
      end
      keys
    end

    # XPath, because Lexbor's CSS engine takes several times longer to
    # match a list of tag names.
    def shared_keys?(root)
      keys = root.xpath(FORMATTING_XPATH).to_a.map { |node| key(node) }
      keys << key(root) if FORMATTING.include?(root.name)
      keys.uniq.size != keys.size
    end

    # Nokolexbor answers ancestors(selector) by running CSS matching per
    # ancestor, which dominated extraction time, and builds a NodeSet of
    # every ancestor even without one; walk up and compare tag names instead.
    def ancestors_named(node, *names)
      found = []
      ancestor = node.parent
      while ancestor
        found << ancestor if ancestor.element? && names.include?(ancestor.name)
        ancestor = ancestor.parent
      end
      found
    end

    # Syntax highlighters wrap tokens in spans whose class ("token comment",
    # "tag") or whole text ("print", "email") reads like page furniture.
    def in_code?(node)
      name = node.name
      return true if name == "pre" || name == "code"

      ancestor = node.parent
      while ancestor
        return true if ancestor.element? && ((aname = ancestor.name) == "pre" || aname == "code")

        ancestor = ancestor.parent
      end
      false
    end

    def block?(node)
      node.element? && BLOCK.include?(node.name)
    end

    def heading?(node)
      node.element? && HEADINGS.include?(node.name)
    end

    def char_count(string)
      return string.bytesize - string.count(ASCII_WHITESPACE) if string.ascii_only?

      string.length - string.count(WHITESPACE)
    end

    def text(node)
      squish!(node.content)
    end

    # Whether squish(string) is surely longer than limit. Squishing keeps
    # every character other than a blank, so a start of the string with
    # more than limit of those is enough. Reading no further than
    # SAMPLE_LIMITS times the limit bounds what the check costs on long text
    # that is mostly blanks, which then has to be squished anyway. In other
    # UTF-8 a character counts as a blank when its first byte can start one,
    # which overcounts blanks but counts bytes, not characters. Text squish
    # would raise on is left to it.
    def squishes_longer?(string, limit)
      bytesize = string.bytesize
      return false if bytesize <= limit

      if string.ascii_only?
        if bytesize <= DIRECT_COUNT_LIMIT
          bytesize - string.count(ASCII_BLANKS) > limit
        else
          sample = SAMPLE_LIMITS * limit
          head = bytesize > sample ? string.byteslice(0, sample) : string
          head.bytesize - head.count(ASCII_BLANKS) > limit
        end
      elsif string.encoding == Encoding::UTF_8 && string.valid_encoding?
        if bytesize <= DIRECT_COUNT_LIMIT && !string.frozen?
          len = string.length
          string.force_encoding(Encoding::BINARY)
          blanks = string.count(BLANK_BYTES_STR)
          string.force_encoding(Encoding::UTF_8)
          len - blanks > limit
        else
          sample = SAMPLE_LIMITS * limit
          head = bytesize > sample ? string[0, sample] : string.dup
          len = head.length
          head.force_encoding(Encoding::BINARY)
          len - head.count(BLANK_BYTES_STR) > limit
        end
      else
        false
      end
    end

    # Most texts an extraction reads are a few words with single spaces
    # between them, which squishing gives back unchanged; one search finds
    # those. Past SHORT_TEXT bytes the search takes longer than squishing.
    def squish(string)
      return string if string.bytesize <= SHORT_TEXT && string.ascii_only? && !string.frozen? && !string.match?(UNSQUISHED)

      result = spaces_to_blanks(string)
      result.squeeze!(" ")
      result.strip!
      result
    end

    # Whether bytes contain any non-ASCII Unicode space other than NBSP, or
    # enough \xE2 lead bytes that tr! should handle them directly.
    def has_rare_unicode_space?(bytes)
      return true if bytes.include?(B_85) && bytes.include?(NEL_BYTES)
      return true if bytes.include?(B_E1) && bytes.include?(OGHAM_SPACE_BYTES)
      return true if bytes.include?(B_E3) && bytes.include?(IDEOGRAPHIC_SPACE_BYTES)

      pos = bytes.index(B_E2)
      if pos
        limit = (bytes.bytesize >> 5) + 8
        while pos
          b1 = bytes.getbyte(pos + 1)
          if b1 == 0x80
            b2 = bytes.getbyte(pos + 2)
            return true if b2 && ((b2 >= 0x80 && b2 <= 0x8A) || b2 == 0xA8 || b2 == 0xA9 || b2 == 0xAF)
          elsif b1 == 0x81
            return true if bytes.getbyte(pos + 2) == 0x9F
          end
          return true if (limit -= 1) <= 0

          pos = bytes.index(B_E2, pos + 1)
        end
      end
      false
    end

    # Whether bytes contain whitespace outside SPACE, TAB, LF, FF, CR and NBSP
    # (including NUL and VT).
    def has_rare_ws_bytes?(bytes)
      return true if bytes.include?(B_ZERO) || bytes.include?(B_VT)

      has_rare_unicode_space?(bytes)
    end

    def has_rare_ws_inplace?(str)
      return has_rare_ws_bytes?(str.b) if str.frozen?

      enc = str.encoding
      str.force_encoding(Encoding::BINARY)
      res = has_rare_ws_bytes?(str)
      str.force_encoding(enc)
      res
    end

    def squish!(string)
      if string.ascii_only?
        string.tr!(ASCII_SPACES, " ")
        string.squeeze!(" ")
        string.strip!
        return string
      end
      if string.encoding == Encoding::UTF_8 && string.valid_encoding?
        string.force_encoding(Encoding::BINARY)
        if has_rare_unicode_space?(string)
          leads = string.count(SPACE_LEADS_BYTES)
          if string.bytesize > DENSE_MIN && leads * DENSE_LEADS > string.bytesize
            string.force_encoding(Encoding::UTF_8)
            string.tr!(UNICODE_SPACES, " ")
            string.force_encoding(Encoding::BINARY)
          else
            string.gsub!(NON_ASCII_SPACE_BYTES, " ")
            string.tr!(ASCII_SPACES, " ")
          end
        else
          nbsp_to_double_space!(string) if string.include?(B_A0)
          string.tr!(ASCII_SPACES, " ")
        end
        string.squeeze!(" ")
        string.strip!
        return string.force_encoding(Encoding::UTF_8)
      end
      result = string.tr(UNICODE_SPACES, " ")
      result.squeeze!(" ")
      result.strip!
      result
    end

    def squish_no_rare!(string)
      if string.ascii_only?
        string.tr!(ASCII_SPACES, " ")
        string.squeeze!(" ")
        string.strip!
        return string
      end
      if string.encoding == Encoding::UTF_8 && string.valid_encoding?
        string.force_encoding(Encoding::BINARY)
        nbsp_to_double_space!(string) if string.include?(B_A0)
        string.tr!(ASCII_SPACES, " ")
        string.squeeze!(" ")
        string.strip!
        return string.force_encoding(Encoding::UTF_8)
      end
      squish!(string)
    end

    def nbsp_to_double_space!(bytes)
      pos = bytes.index(NBSP_BYTES)
      while pos
        bytes.setbyte(pos, 32)
        bytes.setbyte(pos + 1, 32)
        pos = bytes.index(NBSP_BYTES, pos + 2)
      end
      bytes
    end

    def blank_utf8_bytes!(string, double_nbsp = false)
      if has_rare_unicode_space?(string)
        leads = string.count(SPACE_LEADS_BYTES)
        if string.bytesize > DENSE_MIN && leads * DENSE_LEADS > string.bytesize
          string.force_encoding(Encoding::UTF_8)
          string.tr!(UNICODE_SPACES, " ")
          string.force_encoding(Encoding::BINARY)
        else
          string.gsub!(NON_ASCII_SPACE_BYTES, " ")
          string.tr!(ASCII_SPACES, " ")
        end
      else
        if string.include?(B_A0)
          double_nbsp ? nbsp_to_double_space!(string) : string.gsub!(NBSP_BYTES, " ")
        end
        string.tr!(ASCII_SPACES, " ")
      end
      string
    end

    def spaces_to_blanks!(string)
      if string.ascii_only?
        string.tr!(ASCII_SPACES, " ")
        return string
      end
      if string.encoding == Encoding::UTF_8 && string.valid_encoding?
        string.force_encoding(Encoding::BINARY)
        blank_utf8_bytes!(string)
        return string.force_encoding(Encoding::UTF_8)
      end
      string.tr(UNICODE_SPACES, " ")
    end

    # Most text is ASCII, where a shorter tr table is twice as fast. Other
    # UTF-8 is changed in its bytes, which takes a third of the time tr
    # takes to read it as characters. No byte of these sequences, nor an
    # ASCII space, occurs inside another character's encoding. The search
    # stops at every byte that starts one, so text full of those bytes
    # (Japanese, or a space in every other word) goes through tr. Counting
    # them costs more than it saves only in the shortest text.
    def spaces_to_blanks(string)
      return string.tr(ASCII_SPACES, " ") if string.ascii_only?
      return string.tr(UNICODE_SPACES, " ") unless string.encoding == Encoding::UTF_8 && string.valid_encoding?

      bytes = string.b
      if bytes.bytesize > DENSE_MIN && bytes.count(SPACE_LEADS_BYTES) * DENSE_LEADS > bytes.bytesize
        return string.tr(UNICODE_SPACES, " ")
      end

      spaces_to_blanks!(string.dup)
    end

    # The cache is kept by class list, then by id, so a repeated element
    # finds its signature without building the string it is made from. No
    # rewrite of signature_of reaches across a space, so the class list is
    # read once, and an id (most are unique) on its own.
    def signature(node)
      classes = node["class"]
      id = name_id(node)
      return "" if classes.nil? && id.nil?

      signature_for(classes, id)
    end

    def signature_for(classes, id)
      signatures = Thread.current[SIGNATURES]
      return signature_of("#{classes} #{id}") unless signatures

      by_id = signatures[classes] ||= {}
      cached = by_id[id]
      return cached if cached

      classes_signature = class_signature(classes.to_s)
      by_id[id] = "#{classes_signature} #{id && signature_of(id)}".freeze
    end

    # Cached signature of a class list alone, without an id.
    def class_signature(classes)
      return "" if classes.nil?

      csigs = Thread.current[CLASS_SIGNATURES]
      return signature_of(classes) unless csigs

      csigs[classes] ||= signature_of(classes).freeze
    end

    # Every stage reads the signatures of the same elements again, and a
    # page repeats its class lists, so an extraction computes each one once.
    # The cache lives only as long as the block, so pages share nothing.
    def caching_signatures
      outer = Thread.current[SIGNATURES]
      outer_csigs = Thread.current[CLASS_SIGNATURES]
      outer_secondary = Thread.current[SECONDARY]
      outer_weights = Thread.current[WEIGHTS]
      outer_cleaning_weights = Thread.current[CLEANING_WEIGHTS]
      Thread.current[SIGNATURES] = outer || {}
      Thread.current[CLASS_SIGNATURES] = outer_csigs || {}
      Thread.current[SECONDARY] = outer_secondary || {}
      Thread.current[WEIGHTS] = outer_weights || {}
      Thread.current[CLEANING_WEIGHTS] = outer_cleaning_weights || {}
      yield
    ensure
      Thread.current[SIGNATURES] = outer
      Thread.current[CLASS_SIGNATURES] = outer_csigs
      Thread.current[SECONDARY] = outer_secondary
      Thread.current[WEIGHTS] = outer_weights
      Thread.current[CLEANING_WEIGHTS] = outer_cleaning_weights
    end

    # Whether the element is named like a secondary region. The stages ask
    # it of the same names again, so the answer is kept with the signatures.
    def secondary?(node)
      secondary_signature?(signature(node))
    end

    def secondary_signature?(sig)
      return false if sig.empty?

      answers = Thread.current[SECONDARY]
      return Patterns.secondary?(sig) unless answers

      cached = answers[sig]
      return cached unless cached.nil?

      answers[sig] = Patterns.secondary?(sig)
    end

    # The id as a name for the element; a heading anchor only repeats the heading.
    def name_id(node)
      id = node["id"]
      id && !node.key?(ANCHOR) ? id : nil
    end

    def signature_of(value)
      if value.ascii_only?
        unless value.match?(SIG_UPPER_OR_BRACKET)
          has_dunder = value.include?("__")
          has_uuid = value.bytesize >= UUID_LENGTH && value.match?(UUID_PIVOT_LOWER)
          return value unless has_dunder || has_uuid

          value = value.gsub(UUID, " ") if has_uuid
          value = value.gsub(CSS_MODULE_HASH, "") if has_dunder
          return value
        end
      end
      # A Tailwind arbitrary value ("lg:h-[calc(100vh-var(--nav-height))]") is CSS, not a name.
      value = value.gsub(ARBITRARY_VALUE, "") if value.include?("[")
      # Generated ids (Webflow "w-node-<uuid>") would otherwise read as words.
      ascii = value.ascii_only?
      if value.bytesize >= UUID_LENGTH && value.match?(ascii ? UUID_PIVOT_ASCII : UUID_PIVOT)
        value = value.gsub(UUID, " ")
        ascii = value.ascii_only? unless ascii
      end
      if value.include?("__")
        value = value.gsub(CSS_MODULE_HASH, "")
        ascii = value.ascii_only? unless ascii
      end
      if ascii
        return value if value.count("A-Z").zero?

        out = value.downcase
        i = value.bytesize - 1
        while i > 0
          b = value.getbyte(i)
          if b >= 65 && b <= 90
            pb = value.getbyte(i - 1)
            out.insert(i, "-") if (pb >= 97 && pb <= 122) || (pb >= 48 && pb <= 57)
          end
          i -= 1
        end
        return out
      end

      value = value.gsub(CAMEL_CASE, "-") if value.match?(CAMEL_CASE)
      value.downcase
    end

    # Readability's text similarity: share of B's distinct tokens that also occur in A.
    def similarity(a, b)
      tokens_a = tokenize(a)
      tokens_b = tokenize(b)
      return 0.0 if tokens_a.empty? || tokens_b.empty?

      unique_b = tokens_b - tokens_a
      1.0 - (unique_b.join(" ").length.to_f / tokens_b.join(" ").length)
    end

    ASCII_TOKEN_FROM = "A-Z\x00-/:-@[-`{-\x7F"

    def tokenize(string)
      s = string.to_s
      if s.ascii_only?
        out = s.tr(ASCII_TOKEN_FROM, "a-z ")
        out.strip!
        return out.empty? ? [] : out.split(" ")
      end

      s.downcase.split(/[^\p{L}\p{N}]+/).reject(&:empty?)
    end
  end
end
