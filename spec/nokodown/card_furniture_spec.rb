# frozen_string_literal: true

RSpec.describe Nokodown::CardFurniture do
  let(:question) { "My starter smells like nail polish remover after two days in the fridge. Is it ruined, or just hungry?" }
  let(:answer) { "Just hungry. The acetone smell means the yeast ran out of food, so feed it twice at room temperature." }

  def topic(inner, **options)
    Nokodown.to_markdown(
      "<html><head><title>Starter smells like acetone</title></head><body><nav><a href='/'>Forums</a></nav>" \
      "<main><h1>Starter smells like acetone</h1>#{inner}</main></body></html>",
      url: "https://example.com/t/starter/12", **options
    )
  end

  # Discourse's crawler view of a post's likes.
  def counter(text, type: "http://schema.org/LikeAction", tag: "div", count: text[/\A[\d,]+/].to_s.delete(","))
    "<#{tag} itemprop='interactionStatistic' itemscope itemtype='http://schema.org/InteractionCounter'>" \
      "<meta itemprop='interactionType' content='#{type}'><meta itemprop='userInteractionCount' content='#{count}'>" \
      "<span class='post-likes'>#{text}</span></#{tag}>"
  end

  def post(text, body = question)
    "<div class='crawler-post' itemprop='comment'><div class='post' itemprop='text'><p>#{body}</p></div>#{text}</div>"
  end

  it "drops a post's like count from the content" do
    topic(post(counter("3 Likes")) + post(counter("1,204 Likes"), answer)).should == "# Starter smells like acetone\n\n#{question}\n\n#{answer}"
  end

  it "drops a post's like count when userInteractionCount precedes interactionType" do
    reversed = "<div itemprop='interactionStatistic' itemscope itemtype='http://schema.org/InteractionCounter'>" \
               "<meta itemprop='userInteractionCount' content='10'><meta itemprop='interactionType' content='http://schema.org/LikeAction'>" \
               "<span class='post-likes'>10 Likes</span></div>"
    topic(post(reversed)).should == "# Starter smells like acetone\n\n#{question}"
  end

  it "keeps the like count of the whole page" do
    topic(post(counter("3 Likes")), main_content: false).should include("#{question}\n\n3 Likes")
  end

  it "keeps a count inside a sentence, one of something else and words" do
    markdown = topic(
      post("<p>This got #{counter('3 Likes', tag: 'span')} from the regulars.</p>") +
      post(counter("3 Replies", type: "http://schema.org/CommentAction")) + post(counter("Liked by wren and basil"))
    )

    markdown.should include("This got 3 Likes from the regulars.")
    markdown.should include("3 Replies")
    markdown.should include("Liked by wren and basil")
  end

  it "keeps a count that is not the counter's own, or holds a link or a date" do
    markdown = topic(
      post(counter("12 Likes", count: "3")) +
      post(counter("3", count: "3").sub("<span class='post-likes'>3</span>", "<a href='/likes'>3</a>")) +
      post(counter("5 December", count: "12"), answer)
    )

    markdown.should include("12 Likes")
    markdown.should include("[3](https://example.com/likes)")
    markdown.should include("5 December")
  end

  it "keeps the count after a heading or an image, which would end the post without it" do
    markdown = topic(
      post(counter("3 Likes"), "#{question}</p><h2>Additional context</h2><div class='video-placeholder'></div><p>") +
      post(counter("2 Likes"), "#{answer}</p><p><img src='/starter.jpg' alt='Starter after feeding'>")
    )

    markdown.should include("## Additional context\n\n3 Likes")
    markdown.should include("![Starter after feeding](https://example.com/starter.jpg)\n\n2 Likes")
  end

  describe "a link laid over a card" do
    def listing(*cards)
      Nokodown.to_markdown(
        "<html><head><title>DEV Community</title></head><body><main><h1>Latest posts</h1><p>New from the community.</p>" \
        "<div class='articles-list'>#{cards.join}</div></main></body></html>",
        url: "https://dev.to/"
      )
    end

    # dev.to's story card: the overlay link is labelled by the title's link.
    def card(title, heading: "h2", after: "<a href='/t/ruby'>#ruby</a> <small>5 min read</small>", text: title, href: nil)
      url = "https://dev.to/wren/#{title.downcase.tr(' ', '-')}"
      id = "article-link-#{title.length}"
      link = "<a href='#{url}' id='#{id}'>#{title}</a>"
      "<div class='crayons-story'><a href='#{href || url}' aria-labelledby='#{id}' class='crayons-story__hidden-navigation-link'>#{text}</a>" \
        "<div class='crayons-story__body'><a href='/wren'>Wren</a> <time>Dec 3</time>" \
        "#{heading ? "<#{heading}>#{link}</#{heading}>" : link}<div>#{after}</div></div></div>"
    end

    it "drops the overlay that repeats the card's heading" do
      markdown = listing(card("Parsing HTML without a browser"), card("Shipping a gem on three Ruby versions"))

      markdown.should_not include("[Parsing HTML without a browser](https://dev.to/wren/parsing-html-without-a-browser)\n\n[Wren]")
      markdown.should include("## [Parsing HTML without a browser](https://dev.to/wren/parsing-html-without-a-browser)")
      markdown.should include("## [Shipping a gem on three Ruby versions](https://dev.to/wren/shipping-a-gem-on-three-ruby-versions)")
      markdown.scan("Parsing HTML without a browser").size.should == 1
    end

    it "keeps the overlay as the title of a card without a heading, or whose heading would end it" do
      markdown = listing(card("Parsing HTML without a browser", heading: nil), card("Shipping a gem on three Ruby versions", after: ""))

      markdown.should include("[Parsing HTML without a browser](https://dev.to/wren/parsing-html-without-a-browser)\n\n[Wren]")
      markdown.should include("[Shipping a gem on three Ruby versions](https://dev.to/wren/shipping-a-gem-on-three-ruby-versions)\n\n[Wren]")
    end

    it "keeps the overlay after a card's images, which would join the next card's" do
      avatars = "<div><a href='/org'><img src='/org.png' alt='Org logo'></a> <a href='/jess'><img src='/jess.png' alt='jess'></a></div>"
      markdown = listing(
        card("Parsing HTML without a browser"),
        avatars + card("Shipping a gem on three Ruby versions").sub("<div class='crayons-story__body'>", "<div class='crayons-story__body'>#{avatars}")
      )

      markdown.should include("[Shipping a gem on three Ruby versions](https://dev.to/wren/shipping-a-gem-on-three-ruby-versions)\n\n[![Org logo]")
      markdown.scan("![jess]").size.should == 2
    end

    it "keeps an overlay that is the only thing after its heading" do
      markdown = listing(
        "<div class='crayons-story'><h2><a href='/wren/talk' id='talk'>Evening talk</a></h2>" \
        "<a href='/wren/talk' aria-labelledby='talk'>Evening talk</a></div>"
      )

      markdown.should include("## [Evening talk](https://dev.to/wren/talk)")
    end

    it "keeps an overlay that says or opens something else" do
      markdown = listing(
        card("Parsing HTML without a browser", text: "Read the whole story"),
        card("Shipping a gem on three Ruby versions", href: "https://dev.to/wren/rubies")
      )

      markdown.should include("[Read the whole story](https://dev.to/wren/parsing-html-without-a-browser)")
      markdown.should include("[Shipping a gem on three Ruby versions](https://dev.to/wren/rubies)")
    end
  end
end
