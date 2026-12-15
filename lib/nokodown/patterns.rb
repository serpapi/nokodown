# frozen_string_literal: true

module Nokodown
  # Class/id/role vocabularies. Matched against Dom.signature, which lowercases
  # and splits camelCase so "adContainer" reads as "ad-container".
  module Patterns
    # Word boundaries where "_" and digits separate words too, unlike \b.
    WORD_START = "(?<![a-z])"
    WORD_END = "(?![a-z])"

    # Site furniture that surrounds the content on any kind of page.
    CHROME = /
      #{WORD_START}(?:nav|navbar|nav-?bar|navigation|nav-?menu|nav-?links|main-?nav|site-?nav|global-?nav|
      menubar|mega-?menu|top-?bar|toolbar|masthead|crumbs|sidenav|side-?nav|pager|
      skip|skip-?link|skip-?links|skip-?to-?content|noprint|no-?print|d-print-none|toc|
      table-?of-?contents|colophon|copyright|left-?rail|right-?rail)#{WORD_END}|
      sidebar|breadcrumb|pagination|
      (?<![\w-])(?:(?:site|global|main|page|app|l|c|o|g)-?)?footer(?:-(?:wrapper|container|inner|main|top|bottom|links|nav|menu))?(?![\w-])
    /x.freeze

    # Fine print. WordPress puts category-* and tag-* terms on the post, and a
    # modifier ("hasDisclaimer") names the block that has one, not the note.
    DISCLAIMER = /#{WORD_START}(?<!category-|tag-|has-)(?:disclaimers?|disclosures)#{WORD_END}/.freeze

    # A member's signature under each forum post: XenForo message-signature,
    # phpBB and SMF signature. A modifier ("has-signature") names the post
    # that has one. API docs name a function's signature the same way, so
    # Boilerplate removes one only when it is named after a post or sits in one.
    SIGNATURE = /#{WORD_START}(?<!has-|with-)signature(?![\w-])/.freeze
    POST = /post|message|comment|repl(?:y|ies)|thread|topic|forum|discussion|answer|question|bbp|msg/.freeze

    # The panel of member details beside each forum post: XenForo
    # message-user, phpBB postprofile, Invision cAuthorPane, vBulletin
    # userinfo. The token must end there, so XenForo's post body,
    # message-userContent, is not one. MemberPanel reduces it to the name.
    MEMBER_PANEL = /#{WORD_START}(?:postprofile|poster-?info|author-?pane|message-user|user-?(?:info|details|extras|stats))(?![\w-])/.freeze

    # Overlays, ads, prompts and widgets that are never part of the content.
    # "ad" may carry a size ("ad300x250") but must not touch other digits:
    # generated hashes such as "elementor-element-38ad5ea" contain it.
    NOISE = /
      cookie|consent|gdpr|#{WORD_START}ccpa#{WORD_END}|onetrust|didomi|cookiebot|usercentrics|
      newsletter|subscribe|#{WORD_START}sign-?up#{WORD_END}|#{WORD_START}opt-?in#{WORD_END}|#{WORD_START}log-?in#{WORD_END}|#{WORD_START}sign-?in#{WORD_END}|
      advert|adsbygoogle|adsense|#{WORD_START}ad-?(?:slot|unit|container|wrapper|wrap|box|banner|block|label|zone|space)s?#{WORD_END}|
      (?<![a-z\d])(?:ad|ads|dfp|gpt-ad)(?:\d+(?:x\d+)?)?(?![a-z\d])|doubleclick|taboola|outbrain|revcontent|zergnet|
      sponsor|#{WORD_START}promoted#{WORD_END}|
      #{WORD_START}(?:share|shares|sharing|share-?bar|share-?buttons?|share-?tools|sharedaddy|addthis|sharethis)#{WORD_END}|
      social|#{WORD_START}follow-?us#{WORD_END}|
      popup|pop-up|#{WORD_START}modal#{WORD_END}|interstitial|offcanvas|off-canvas|flyout|snackbar|tooltip|popover|
      #{WORD_START}toast#{WORD_END}|#{WORD_START}drawer#{WORD_END}|
      editsection|#{WORD_START}feedback#{WORD_END}|was-?this-?helpful|intercom|livechat|chat-?widget|
      #{SIGNATURE.source}|#{DISCLAIMER.source}|
      #{MEMBER_PANEL.source}|
      related|recommend|recirc|read-?next|more-?stories|you-?may-?like|also-?like|
      #{WORD_START}(?:search-?form|search-?box|search-?bar)#{WORD_END}
    /x.freeze

    # Secondary content: noise next to an article, content on a hub page.
    # WordPress puts "tag-<slug>" and "comments-open" on the post itself, so
    # those forms must not match.
    SECONDARY = /
      comment(?!s?[-_]?(?:open|closed|enabled|disabled))|disqus|#{WORD_START}(?:respond|replies|reply)#{WORD_END}|
      popular|trending|most-?read|most-?viewed|author-?bio|about-?the-?author|#{WORD_START}rss#{WORD_END}|
      (?<![\w-])(?:post-|entry-|article-)?tags?(?:-?(?:cloud|list|links))?(?![\w-])
    /x.freeze

    # Customer reviews, ratings and Q&A on a product page, by name or by the
    # class prefixes of review widget vendors. Modifiers ("has-reviews",
    # "reviews-enabled") and WordPress terms ("category-reviews") sit on the
    # wrapper that has reviews, often around the description, so they must
    # not match.
    REVIEWS = /
      #{WORD_START}(?<!has-|no-|with-|category-|tag-)(?:reviews|(?:customer|product|user|individual|pdp|seo|all)-?reviews?|
      review-?(?:lists?|section|container|wrapper|widget|summary|snapshot|stars|histogram|filters?|cards?|items?|content-list)|
      ratings?-?(?:histogram|summary|snapshot|breakdown)|questions?-?(?:and|&|n)?-?answers?|qna|q-?and-?a|
      customer-?questions|ask-?(?:a-)?question)(?!-(?:enabled|disabled))#{WORD_END}|
      yotpo|bazaarvoice|#{WORD_START}bv-|jdgm|judgeme|okendo|#{WORD_START}stamped-|loox|trustpilot|powerreviews|
      #{WORD_START}pr-(?:review|rd|snippet)|reviews-?io|#{WORD_START}junip-|spr-review|rvw-|#{WORD_START}ruk_
    /x.freeze

    PAGE_FURNITURE = Regexp.union(CHROME, NOISE).freeze


    # Onigmo tries the branches of an alternation one at a time, so a word
    # list matches faster once branches share their prefixes: "pag|print"
    # becomes "p(?:ag|rint)". A word holding another adds nothing.
    def self.word_hint(words)
      words = words.reject { |word| words.any? { |other| other != word && word.include?(other) } }
      Regexp.new(prefix_tree(words)).freeze
    end

    def self.prefix_tree(words)
      branches = words.group_by { |word| word[0] }.map do |first, group|
        rest = group.map { |word| word[1..] }
        rest.include?("") ? first : first + prefix_tree(rest)
      end
      branches.size == 1 ? branches.first : "(?:#{branches.join("|")})"
    end
    private_class_method :word_hint, :prefix_tree

    # Every name the furniture patterns match holds one of these words, and
    # most class names hold none, so checking them first skips the slow
    # patterns for most names. A new furniture name needs its word here.
    FURNITURE_HINT_WORDS = word_hint(%w[
      nav menubar mega-menu megamenu toolbar top-bar topbar snackbar sidebar masthead crumb pager pagination
      skip noprint no-print print-none toc table-of tableof colophon copyright rail footer
      cookie consent gdpr ccpa onetrust didomi usercentrics newsletter subscribe sign-up signup
      sign-in signin opt-in optin log-in login advert adsbygoogle adsense dfp gpt-ad doubleclick
      taboola outbrain revcontent zergnet sponsor promoted share sharing addthis social follow-us
      followus popup pop-up modal interstitial offcanvas off-canvas flyout tooltip popover toast
      drawer editsection feedback helpful intercom livechat chat-widget chatwidget signature disclaimer
      disclosure postprofile poster-info posterinfo author-pane authorpane message-user
      user-info userinfo user-details userdetails user-extras userextras user-stats userstats
      related recommend recirc read-next readnext more-stories morestories may-like maylike
      also-like alsolike search-form searchform search-box searchbox search-bar searchbar
    ])
    # "ad" hits many unrelated words ("head", "pad", "read"), so check its boundary first.
    AD_WORD_HINT = /#{WORD_START}ad/.freeze
    FURNITURE_HINT = Regexp.union(FURNITURE_HINT_WORDS, AD_WORD_HINT).freeze

    # The same for SECONDARY.
    SECONDARY_HINT = word_hint(%w[comment disqus respond repl popular trending most author rss tag])

    # HEADER and MENU only match a name holding one of these words, which
    # most names do not, so checking for the word first skips the pattern.
    def self.site_header?(value)
      (value.include?("header") && value.match?(HEADER)) || value.include?("masthead")
    end

    def self.menu?(value)
      value.include?("menu") && value.match?(MENU)
    end

    def self.furniture?(value)
      value.ascii_only? ? value.match?(FURNITURE_MATCH_ASCII) : value.match?(FURNITURE_MATCH)
    end

    def self.secondary?(value)
      if value.ascii_only?
        might_be_secondary_raw?(value) && value.match?(SECONDARY_MATCH_ASCII)
      else
        value.match?(SECONDARY_MATCH)
      end
    end

    # Furniture named after where it sits. A section may be named after the
    # table-of-contents entry or skip link that points to it ("toc-para",
    # "skip-item"), but never after a place on the page.
    PLACE = /sidebar|rail|footer|nav|menu|masthead|breadcrumb|crumbs|pager|pagination|copyright|colophon|toolbar|top-?bar/.freeze

    OVERLAY = /cookie|consent|gdpr|onetrust|didomi|cookiebot|usercentrics|modal|popup|pop-up|popover|dialog|flyout|off-?canvas|interstitial|snackbar|toast|tooltip/.freeze

    MENU = /#{WORD_START}(?:menu|menus|menu-?items?)#{WORD_END}/.freeze

    # Site headers only; "card-header" or "plan-header" hold content.
    HEADER = /(?<![\w-])(?:(?:site|global|main|top|page|app|l|c|o|g)-?)?header(?:-(?:wrapper|container|inner|main|top|bar|nav))?(?![\w-])|masthead/.freeze

    # Collapsed regions that still hold content: accordions, tab panels, FAQs.
    DISCLOSURE = /
      (?>
        q(?<=faq)|
        w(?<=answ)er|
        x(?<=ex)pand|
        p(?:(?<=collap)s|(?:(?<=tab-p)|(?<=tabp))ane)|
        c(?:(?<=ac)cordion|(?:(?<=tab-c)|(?<=tabc))ontent|(?<=disc)losure)
      )
    /x.freeze

    # Readability's class weighting regexes.
    POSITIVE = /
      (?>
        x(?<=tex)t|
        y(?:(?<=entry)|(?<=story))|
        b(?:ody|log)|
        m(?:ain)|
        p(?:ag(?:e|ination)|ost)|
        c(?:le(?<=article)|ontent)
      )
    /x.freeze

    NEGATIVE = /
      (?>
        f(?:ooter)|
        b(?:anner|x(?<=combx)|rain(?<=outbrain)|ox(?<=shoutbox)|ar(?<=sidebar))|
        g(?:dpr|s(?<=tags)|et(?<=widget))|
        p(?:romo|er(?<=skyscraper)|onsor(?<=sponsor)|ping(?<=shopping))|
        h(?:id(?:den|(?<!\Shid)(?!\S))|ead(?<=masthead)|are(?<=share))|
        m(?:ment(?<=comment)|-(?<=com-)|edia|eta)|
        d(?:-(?<=-ad-)|(?<=related))|
        c(?:ontact|roll(?<=scroll))
      )
    /x.freeze

    # Class tokens where "hidden" or "scroll" names a CSS value or a widget
    # state, not page furniture: overflow-hidden, scroll-mt-20, quick-add-hidden,
    # field--label-hidden. Elements that are really hidden are gone by the time
    # this is used. Bare "hidden", as in "hidden md:block", is not one: it marks
    # a responsive duplicate.
    UTILITY_CLASS = /
      (?>
        v(?:(?<=\Aov)|(?<=\A-ov))er(?:flow|scroll)(?:-[\w.\[\]]+)*\z|
        h(?<=.-h)idden\z|
        s(?:(?:(?<=\As)|(?<=\A-s))(?:croll|nap)(?:-[\w.\[\]]+)*\z|
          croll-(?:m[trblxy]?|p[trblxy]?|margin|padding)(?![a-z]))
      )
    /x.freeze

    CHROME_ROLES = Set.new(%w[
      banner navigation contentinfo complementary search menu menubar toolbar tablist
      dialog alertdialog tooltip alert status marquee timer
    ]).freeze

    CHROME_ITEMTYPES = %r{schema\.org/(?:WPHeader|WPFooter|WPSideBar|WPAdBlock|SiteNavigationElement)}.freeze

    ARIA_LABEL = /
      (?>
        w(?<=new)sletter|
        v(?:(?<=adv)ert|(?<=nav)igation)|
        f(?:ooter)|
        g(?<=pag)ination|
        u(?<=\bmenu)\b|
        h(?<=sh)are|
        c(?:(?<=breadc)rumb|ookie|(?<=soc)ial)|
        d(?<=related)
      )
    /xi.freeze

    # Labels that mark a block as an ad wherever they stand. Not "Ad", "Ads"
    # or "Advert", which can also be a name: Ad is a Dutch first name.
    AD_LABEL = /
      advertisement|advertising|sponsored(?:\scontent)?|paid\scontent|anzeige|werbung|
      publicit[eé]|publicidad|pubblicit[aà]|реклама|广告
    /xi.freeze

    # Whole-text matches for short blocks and links that carry no content.
    BOILERPLATE_TEXT = /
      (?>\A(?:
        a(?:d(?:vert(?:is(?:ement|ing))?|s?)|nzeige|dd\sto\s(?:cart|bag|basket|wish\s?list|favou?rites|compare))|
        b(?:ack\sto\stop)|
        c(?:lick\sto\sexpand|o(?:ntinue\sreading|py\slink|pied|mpare\sproducts?(?:\s\(\d+\))?)|hoose\soptions|omments?)|
        d(?:irect\slink\sto\sthis\s(?:heading|section))|
        e(?:mail(?:\sthis)?|nlarge\sthis\simage)|
        filter\s(?:&|and)\ssort|
        h(?:ide\scaption)|
        i(?:mage\s\d+\s(?:of|\/)\s\d+)|
        j(?:ump\sto\s(?:main\s)?content)|
        l(?:oad(?:ing(?:\s[\p{L}]+){1,2}(?=\s*(?:…|\.{3}))|ing|\s(?:more|less))|
          ink\s(?:copied|to\sthis\s(?:heading|section)))|
        m(?:ore\soptions)|
        p(?:aid\scontent|ermalink|hoto\s\d+\s(?:of|\/)\s\d+|icture\s\d+\s(?:of|\/)\s\d+|in\sit|
          lease\senable\sjavascript.*|rint(?:\sthis)?(?:\s(?:article|page))?|ub(?:licit[eé]|licidad|blicit[aà]))|
        q(?:uick\s(?:shop|view|add))|
        r(?:ead\s(?:more|less))|
        s(?:croll\sto\stop|e(?:e\s(?:more|less)|lect\soptions)|
          h(?:are(?:\son\s\w+|(?:\sthis)?(?:\s(?:article|story|post|page))?)|ow\s(?:more|less|caption))|
          kip\sto\s(?:main\s)?(?:content|navigation)|lide\s\d+\s(?:of|\/)\s\d+|ort\sby|ponsored(?:\scontent)?)|
        t(?:his\s\w+\srequires\sjavascript.*|oggle\scaption|weet(?:\sthis)?)|
        v(?:iew\s(?:more|less|options))|
        w(?:erbung)|
        y(?:ou\sneed\sto\senable\sjavascript.*)|
        \d+\s?comments?|\scomments?|
        реклама|广告
      )[\s.:!…»›→>]*\z)
    /xi.freeze

    # Labels that introduce a box of links to other stories.
    RELATED_LABEL = /
      \A(?:read\smore|more|related(?:\s(?:stories|articles|posts|content|coverage|reading))?|see\salso|
      also\sread|don'?t\smiss|recommended|must\sread|more\son\sthis|watch|trending|popular)\b[\s:|]*
    /xi.freeze

    # Short lines that are page furniture inside an article body.
    STRAY_LINE = /
      \A(?:published|updated|posted|last\supdated|first\spublished)\b.{0,80}\d|
      \bfollow\s(?:us|him|her|them|me)\b.{0,60}\b(?:twitter|facebook|instagram|linkedin|threads|bluesky|x)\b
    /xi.freeze

    LINK_NOISE_TEXT = /
      \A(?:(?:read|view|see|show|load)\s(?:the\s)?(?:full\s)?(?:more|less|article|story|post)|continue\sreading|
      permalink|link\sto\sthis\s(?:heading|section)|copy\slink|edit(?:\sthis\s(?:page|section))?|
      ¶|§|\#|🔗)[\s.:!…»›→>]*\z
    /xi.freeze

    CONTROL_LABEL = /
      \A(?:
        accept(?:\sall)?|add(?:\sto\s\p{L}+)?|agree|apply|back|bookmark|buy(?:\snow)?|cancel|clone|close|collapse|compare|continue|
        copy|decline|delete|details|dismiss|download|edit|enlarge|expand|flag|follow(?:ing)?|fork|got\sit|help|hide|info|join|less|
        like|listen|load\smore|log\s?(?:in|out)|menu|more|mute|next|no|ok(?:ay)?|open|pause|pin|play|prev(?:ious)?|print|
        quick\sview|quote|refresh|register|reject(?:\sall)?|remove|reply|report|reset|retry|save|search|see\s(?:all|more)|send|
        settings|share|shop(?:\snow)?|show(?:\s(?:all|more|less))?|sign\s?(?:in|up|out)|skip|sort|star|submit|subscribe|translate|
        try\sagain|unfollow|upvote|downvote|view\s(?:all|more)|vote|watch|wishlist|yes|zoom\s(?:in|out)
      )[\s.:!…»›→>]*\z
    /xi.freeze

    # "(c)" also numbers a clause ("(c) The Secretary may waive …"), so on
    # its own it opens a notice only before a year.
    COPYRIGHT_TEXT = /
      \A(?:copyright\s*(?:©|\(c\)|&copy;)|©|&copy;|\(c\)(?=\s*(?:copyright\s*)?(?:19|20)\d\d))|all\srights\sreserved
    /xi.freeze

    # COPYRIGHT_TEXT in two parts. In one pattern Onigmo retries the anchored
    # part at every position of a text that does not match; apart, it is
    # tried once.
    COPYRIGHT_START = /\A(?:copyright\s*(?:©|\(c\)|&copy;)|©|&copy;|\(c\)(?=\s*(?:copyright\s*)?(?:19|20)\d\d))/i.freeze
    RIGHTS_RESERVED = /all\srights\sreserved/i.freeze

    def self.copyright?(text)
      text.match?(COPYRIGHT_START) || text.match?(RIGHTS_RESERVED)
    end

    NOISE_HEADING = /
      (?>\A(?:
        a(?:dvertisement|bout\sthe\sauthor)|
        c(?:omments?|ategories)|
        f(?:ollow\sus)|
        l(?:eave\sa\s(?:comment|reply))|
        m(?:ore\sfrom\s.+|ost\s(?:read|popular|viewed))|
        n(?:ewsletter)|
        p(?:opular(?:\s\w+)?)|
        r(?:e(?:lated(?:\s\w+)?|commended(?:\s\w+)?)|ead\s(?:next|more))|
        s(?:hare(?:\sthis)?(?:\s\w+)?|ubscribe(?:\s\w+)?|ign\sup.*)|
        t(?:rending(?:\s\w+)?|ags)|
        y(?:ou\sm(?:ay|ight)\salso\slike)
      )[\s:]*\z)
    /xi.freeze

    CROSS_SELL_HEADING = /
      \A(?:
        you\s(?:may|might)\salso\s(?:like|love|enjoy)(?:\s\p{L}+){0,3}|
        you\s(?:may|might)\s(?:like|love|enjoy)|
        you\s(?:may|might)\s(?:also\s)?be\sinterested\sin(?:\s\p{L}+){0,6}|
        (?:(?:other|more|similar)\s)?(?:articles?|posts?|stories|recipes|products?|items?|books|videos|topics|reads?|guides?)\s
          you\s(?:may|might)\s(?:also\s)?(?:like|love|enjoy)|
        (?:people|customers|others|shoppers|users|buyers|members|guests|travell?ers)(?:\slike\syou)?\s
          (?:who\s(?:viewed|bought|purchased|read|liked)\s(?:this|these)(?:\s\p{L}+)?\s)?also\s
          (?:viewed|bought|purchased|read|liked?|shopped|searched|considered|looked\sat)
          (?:\sor\s\p{L}+)?(?:\s(?:these|this|the\sfollowing))?(?:\s(?:items?|products?|articles?|posts?))?|
        (?:this\sis\s)?what\s(?:other\s)?customers\s(?:who\s(?:viewed|bought|purchased)\sthis\s(?:item|product)\s)?
          (?:also\s)?(?:bought|viewed|purchased)|
        (?:frequently|often|commonly)\sbought\stogether|
        (?:explore\s)?(?:similar|related|sponsored)\s(?:items|products|listings)(?:\s(?:from|by|in|for)(?:\s\p{L}+){1,4})?|
        (?:recently|previously|last)\sviewed(?:\s(?:items|products))?|
        more\s(?:items\s)?(?:from|by)\sthis\s(?:seller|shop|store|brand)|
        seller['’]?s\sother\sitems|
        (?:complete|shop)\sthe\s(?:look|set)
      )[\s:.…!]*\z
    /x.freeze

    RECIRCULATION_HEADING = /
      \A(?:
        (?:(?:more|other|related|similar|recommended|popular|trending|latest|recent|featured|top)\s)+
          (?:articles?|posts?|stories|reads?|news|blogs?|content|coverage|videos?|topics?|threads?|discussions?)
          (?:\sfor\syou|\sfrom\s[^.!?]{1,40})?|
        related|recommended(?:\sfor\syou)?|
        more\sfrom\s[^.!?]{1,40}|more\slike\sthis|more\son\sthis\s(?:story|topic|subject)|
        more\sto\s(?:explore|read|love|discover)|
        (?:read|up|watch|coming\sup)\snext|what\sto\s(?:read|watch)\snext|read\s(?:more|also|this\snext)|keep\sreading|
        also\s(?:read|on(?:\s\p{L}+){1,3})|
        trending(?:\s(?:now|today|this\sweek))?|(?:most\s)?popular(?:\s(?:now|today|this\sweek))?|
        most\s(?:read|viewed|shared|commented|discussed)|
        don['’]?t\smiss|in\scase\syou\smissed\sit|
        from\s(?:around\s)?the\sweb|from\sour\s(?:partners|sponsors)
      )[\s:.…!]*\z
    /x.freeze
  end
end
