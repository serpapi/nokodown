# frozen_string_literal: true

RSpec.describe Nokodown::PostAttribution do
  def thread(posts, head: '<meta name="generator" content="XenForo">', url: "https://example.com/threads/starter")
    Nokodown.to_markdown(
      "<html><head>#{head}<title>Sourdough starter smells like acetone</title></head><body>" \
      "<nav><a href='/'>Forums</a> <a href='/baking'>Baking</a></nav><main><h1>Sourdough starter smells like acetone</h1>" \
      "<div class='posts'>#{posts.join}</div></main></body></html>",
      url: url
    )
  end

  # A panel with the author's name, rank and post count beside the post,
  # whose date sits above its body.
  def post(name, time, body)
    "<article class='message'>" \
      "<section class='message-panel'><a class='avatar' href='/members/#{name}'><img src='/avatars/#{name}.jpg' alt='#{name}'></a>" \
      "<a class='username' href='/members/#{name}'>#{name}</a> " \
      "<span class='rank'>Well-known member</span> <span class='count'>Messages: 1,204</span></section>" \
      "<div class='message-main'><header class='message-attribution'><a href='/posts/1'>#{time}</a> <a href='/posts/1'>#1</a></header>" \
      "<div class='message-content'><div class='bbWrapper'>#{body}</div></div>" \
      "<footer class='message-footer'><a href='/like'>Like</a> <a href='/reply'>Reply</a> <a href='/report'>Report this post</a></footer>" \
      "</div></article>"
  end

  let(:question) { "My starter smells like nail polish remover after two days in the fridge. Is it ruined, or just hungry?" }
  let(:answer) { "Just hungry. The acetone smell means the yeast ran out of food, so feed it twice at room temperature." }

  it "writes each post's author and date as one line before its body" do
    markdown = thread([
      post("wren", "<time datetime='2024-05-03T08:45:00Z'>May 3, 2024</time>", question),
      post("basil", "<time datetime='2024-05-03T09:10:00Z'>May 3, 2024</time>", answer)
    ])

    markdown.should include("**wren** · May 3, 2024\n\n#{question}")
    markdown.should include("**basil** · May 3, 2024\n\n#{answer}")
  end

  it "drops the header and the author panel the line replaces" do
    markdown = thread([
      post("wren", "<time datetime='2024-05-03T08:45:00Z'>May 3, 2024</time>", question),
      post("basil", "<time datetime='2024-05-03T09:10:00Z'>May 3, 2024</time>", answer)
    ])

    ["#1", "/members/", "Well-known member", "Messages", "avatars"].each { |noise| markdown.should_not include(noise) }
  end

  it "writes one line where the member panel beside the post names the poster too" do
    posts = [["wren", question], ["basil", answer]].map do |name, body|
      "<article class='message'><div class='message-user'><a class='avatar' href='/members/#{name}'><img src='/avatars/#{name}.jpg' alt='#{name}'></a>" \
        "<h4 class='message-name'><a class='username' href='/members/#{name}'>#{name}</a></h4><h5 class='message-userTitle'>Well-known member</h5></div>" \
        "<div class='message-main'><header class='message-attribution'><a class='username' href='/members/#{name}'>#{name}</a> " \
        "<a href='/posts/1'><time datetime='2024-05-03T08:45:00Z'>May 3, 2024</time></a></header>" \
        "<div class='message-content'><div class='bbWrapper'>#{body}</div></div></div></article>"
    end
    markdown = thread(posts)

    markdown.should include("**wren** · May 3, 2024\n\n#{question}")
    markdown.should include("**basil** · May 3, 2024\n\n#{answer}")
    markdown.scan(/\*\*(?:wren|basil)\*\*/).size.should == 2
  end

  # XenForo prints the name twice: in the member panel beside the post and in
  # the header with the date.
  it "writes one line for a post whose member panel sits apart from its header" do
    posts = [["wren", question], ["basil", answer]].map do |name, body|
      user = "<h4 class='message-name'><a class='username' href='/members/#{name}'>#{name}</a></h4>"
      "<article class='message'>" \
        "<section class='message-user'><a class='avatar' href='/members/#{name}'><img src='/avatars/#{name}.jpg' alt='#{name}'></a>" \
        "#{user}<dl class='pairs'><dt>Joined</dt><dd>Jan 2020</dd></dl></section>" \
        "<div class='message-main'><header class='message-attribution'>#{user}" \
        "<a href='/posts/1'><time datetime='2024-05-03T08:45:00Z'>May 3, 2024</time></a></header>" \
        "<div class='message-content'><div class='bbWrapper'>#{body}</div></div></div></article>"
    end
    markdown = thread(posts)

    markdown.should include("**wren** · May 3, 2024\n\n#{question}")
    markdown.should include("**basil** · May 3, 2024\n\n#{answer}")
    markdown.scan("**wren**").size.should == 1
    markdown.scan("**basil**").size.should == 1
    markdown.should_not include("Joined")
  end

  # Some XenForo themes repeat the post's date under the name in the member
  # panel, so the panel's cell reads as a post inside the post.
  it "writes the lines when the member panel repeats the post's date" do
    time = "<time datetime='2024-05-03T08:45:00Z'>May 3, 2024</time>"
    posts = [["wren", question], ["basil", answer]].map do |name, body|
      "<article class='message'><div class='message-cell message-cell--user'><section class='message-user'>" \
        "<div class='message-userDetails'><h4 class='message-name'><a class='username' href='/members/#{name}'>#{name}</a></h4>" \
        "<div class='message-date'>#{time}</div></div>" \
        "<div class='message-userExtras'>Messages 1,204 Reaction score 3,310</div></section></div>" \
        "<div class='message-cell message-cell--main'><header class='message-attribution'><a href='/posts/1'>#{time}</a></header>" \
        "<div class='message-content'><div class='bbWrapper'>#{body}</div></div></div></article>"
    end
    markdown = thread(posts)

    markdown.should include("**wren** · May 3, 2024\n\n#{question}")
    markdown.should include("**basil** · May 3, 2024\n\n#{answer}")
    markdown.scan(/\*\*(?:wren|basil)\*\*/).size.should == 2
    markdown.should_not include("Reaction score")
  end

  it "keeps what a post's body holds under a member panel's class" do
    quote = "<blockquote><div class='message-user'><a class='username' href='/members/celia'>celia</a></div>" \
            "<p>Rye flour wakes a sluggish starter faster than anything else I have tried.</p></blockquote>"
    bodies = [
      ["wren", "<p>I keep it beside a bowl of <span class='user-info'>green apples</span> all night.</p>#{quote}<p>#{question}</p>"],
      ["basil", "<p>#{answer}</p><pre><code>feed(<span class='userinfo'>starter</span>)</code></pre>"]
    ]
    [->(body) { "<div class='message-content'><div class='bbWrapper'>#{body}</div></div>" }, ->(body) { body }].each do |wrap|
      posts = bodies.map do |name, body|
        user = "<h4 class='message-name'><a class='username' href='/members/#{name}'>#{name}</a></h4>"
        "<article class='message'><section class='message-user'>#{user}<dl class='pairs'><dt>Joined</dt><dd>Jan 2020</dd></dl></section>" \
          "<div class='message-main'><header class='message-attribution'>#{user}" \
          "<a href='/posts/1'><time datetime='2024-05-03T08:45:00Z'>May 3, 2024</time></a></header>#{wrap.call(body)}</div></article>"
      end
      markdown = thread(posts)

      markdown.should include("a bowl of green apples all night")
      markdown.should include("feed(starter)")
      markdown.should include("celia")
      markdown.scan(/\*\*(?:wren|basil)\*\*/).size.should == 2
    end
  end

  it "keeps the member panel of a reply nested in a post" do
    comment = lambda do |name, day, body, replies: "", head: true, panel: ""|
      "<div class='comment'><div class='user-info'><a class='username' href='/u/#{name}'>#{name}</a> Posts: 12#{panel}</div>" \
        "#{"<div class='comment-head'><time datetime='2024-05-0#{day}T08:45:00Z'>May #{day}, 2024</time></div>" if head}" \
        "<div class='comment-body'><p>#{body}</p></div>#{replies}</div>"
    end
    [
      comment.call("basil", 4, answer),
      comment.call("basil", 3, answer),
      comment.call("basil", 4, answer, head: false),
      comment.call("basil", 4, answer, head: false, panel: " <time datetime='2024-05-04T08:45:00Z'>May 4, 2024</time>")
    ].each do |reply|
      markdown = thread([comment.call("wren", 3, question, replies: "<div class='replies'>#{reply}</div>"), comment.call("fern", 5, question.upcase)])

      markdown.should include("**wren** · May 3, 2024\n\n#{question}")
      markdown.should include("**fern** · May 5, 2024")
      markdown.should match(/\*\*basil\*\*.*\n\n(?:May [34], 2024\n\n)?#{Regexp.escape(answer)}/)
      markdown.scan(/\*\*(?:wren|fern)\*\*/).size.should == 2
    end
  end

  it "writes the post's line when the member panel holds a date of its own" do
    user = ->(name) { "<h4 class='message-name'><a class='username' href='/members/#{name}'>#{name}</a></h4>" }
    main = lambda do |name, body, cell = "message-main"|
      "<div class='#{cell}'><header class='message-attribution'>#{user.call(name)}" \
        "<a href='/posts/1'><time datetime='2024-05-03T08:45:00Z'>May 3, 2024</time></a></header>" \
        "<div class='message-content'><div class='bbWrapper'>#{body}</div></div></div>"
    end
    panel = ->(name) { "<section class='message-user'>#{user.call(name)}<div>Last post <time datetime='2024-06-01T10:00:00Z'>Jun 1, 2024</time></div></section>" }
    layouts = [
      ->(name, body) { "<article class='message'>#{main.call(name, body)}<div class='message-cell--user'>#{panel.call(name)}</div></article>" },
      lambda do |name, body|
        "<article class='message'><div class='message-inner'><div class='message-cell message-cell--user'>#{panel.call(name)}</div>" \
          "#{main.call(name, body, 'message-cell message-cell--main')}</div></article>"
      end
    ]
    layouts.each do |layout|
      markdown = thread([layout.call("wren", question), layout.call("basil", answer)])

      markdown.should include("**wren** · May 3, 2024\n\n#{question}")
      markdown.should include("**basil** · May 3, 2024\n\n#{answer}")
      markdown.scan(/\*\*(?:wren|basil)\*\*(?! · Last post)/).size.should == 2
      markdown.scan("Last post Jun 1, 2024").size.should be <= 2
    end
  end

  it "writes one line when the member panel stands in a cell of its own" do
    user = ->(name) { "<a class='username' href='/members/#{name}'>#{name}</a>" }
    rest = lambda do |name, day|
      "<div class='message-main'><header class='message-attribution'>#{user.call(name)} " \
        "<time datetime='2024-05-0#{day}T08:45:00Z'>May #{day}, 2024</time></header>" \
        "<div class='message-content'><p>#{name == 'wren' ? question : answer}</p></div></div>"
    end
    layouts = [
      ->(name, day) { "<div id='post-#{day}'><div><section class='message-user'>#{user.call(name)}</section></div>#{rest.call(name, day)}</div>" },
      lambda do |name, day|
        "<article class='message'><div class='message message-cell--user'><section class='message-user'>#{user.call(name)}</section></div>" \
          "#{rest.call(name, day)}</article>"
      end
    ]
    layouts.each do |layout|
      markdown = thread([layout.call("wren", 3), layout.call("basil", 5)])

      markdown.should include("**wren** · May 3, 2024\n\n#{question}")
      markdown.should include("**basil** · May 5, 2024\n\n#{answer}")
      markdown.scan(/\*\*(?:wren|basil)\*\*/).size.should == 2
    end
  end

  it "writes one line when the member panel's cell and the post's cell both name the poster" do
    user = ->(name) { "<a class='username' href='/members/#{name}'>#{name}</a>" }
    post = lambda do |name, day|
      "<article class='message'><div class='message-inner'><div class='message-cell message-cell--user'>" \
        "<section class='message-user'><h4 class='message-name'>#{user.call(name)}</h4>" \
        "<div class='message-date'><time datetime='2024-05-0#{day}'>May #{day}, 2024</time></div></section></div>" \
        "<div class='message-cell message-cell--main'><header class='message-attribution'>#{user.call(name)} " \
        "<a href='/posts/#{day}'><time datetime='2024-05-0#{day}'>May #{day}, 2024</time></a></header>" \
        "<div class='message-content'><p>#{name == 'wren' ? question : answer}</p></div></div></div></article>"
    end
    markdown = thread([post.call("wren", 3), post.call("basil", 5)])

    markdown.should include("**wren** · May 3, 2024\n\n#{question}")
    markdown.should include("**basil** · May 5, 2024\n\n#{answer}")
    markdown.scan(/\*\*(?:wren|basil)\*\*/).size.should == 2
  end

  it "writes one line where the post's subject stands between the member panel and the post's line" do
    title = "Sourdough starter smells like acetone"
    %w[by door].each do |by|
      posts = [["wren", 3, title, question], ["basil", 5, "Re: Starter", answer], ["lark", 7, "Re: Starter", answer]]
      posts = posts.map do |name, day, subject, body|
        "<div id='p#{day}' class='post has-profile'><div class='inner'>" \
          "<dl class='postprofile'><dt><a class='username' href='/members/#{name}'>#{name}</a></dt>" \
          "<dd class='profile-posts'><strong>Posts:</strong> <a href='/search?author=#{name}'>41</a></dd>" \
          "<dd class='profile-joined'><strong>Joined:</strong> Fri Oct 14, 2016 12:00 pm</dd></dl>" \
          "<div class='postbody'><h3><a href='#p#{day}'>#{subject}</a></h3>" \
          "<p class='author'>#{by} <strong><a class='username' href='/members/#{name}'>#{name}</a></strong> " \
          "<time datetime='2024-05-0#{day}T08:45:00Z'>May #{day}, 2024</time></p><div class='content'>#{body}</div></div></div></div>"
      end
      [posts.first(2), posts].each do |thread_posts|
        markdown = thread(thread_posts, head: '<meta name="generator" content="phpBB">')

        markdown.should include("**wren** · May 3, 2024\n\n#{question}")
        markdown.should include("### Re: Starter\n\n**basil** · May 5, 2024\n\n#{answer}")
        markdown.scan(/\*\*(?:wren|basil|lark)\*\*/).size.should == thread_posts.size
      end
    end
  end

  it "writes one line where a member panel's field outweighs the posts" do
    about = "I maintain the regional test kitchen and the technical archive for fermentation measurements. " * 8
    body = "The starter doubled in volume overnight after its second feeding. I used the original flour and a clean jar."
    posts = [["wren", 3, about], ["basil", 4, nil], ["iris", 5, nil]].map do |name, day, field|
      extra = field ? "<dd class='profile-custom-field profile-about_me'><strong>About me:</strong> #{field}</dd>" : ""
      "<div id='p#{day}' class='post has-profile bg1'><div class='inner'><dl class='postprofile' id='profile#{day}'>" \
        "<dt class='no-profile-rank no-avatar'><strong><span class='username'>#{name}</span></strong></dt>" \
        "<dd class='profile-posts'><strong>Posts:</strong> 6#{day}</dd>" \
        "<dd class='profile-joined'><strong>Joined:</strong> Mon Mar 05, 2018 12:08 am</dd>#{extra}</dl>" \
        "<div class='postbody'><div id='post_content#{day}'><h3><a href='#p#{day}'>Re: Starter</a></h3>" \
        "<p class='author'><span class='responsive-hide'>by <strong><span class='username'>#{name}</span></strong> &raquo; </span>" \
        "<time datetime='2024-05-0#{day}T08:45:00Z'>May #{day}, 2024</time></p><div class='content'>#{name} watched. #{body}</div></div></div></div></div>"
    end
    markdown = thread(posts, head: '<meta name="generator" content="phpBB">')

    markdown.should include("**wren** · May 3, 2024\n\nwren watched. #{body}")
    markdown.should_not include("About me")
    markdown.scan(/\*\*(?:wren|basil|iris)\*\*/).size.should == 3

    review = "Fern serves as the laboratory safety reviewer for this thread. She checked the calibration log, inspected the seals, " \
             "and compared the signed readings with the stored measurements before approving the report. For any questions about " \
             "the review, contact the laboratory coordinator and include the test number."
    html = '<!doctype html><meta name="generator" content="XenForo"><main><ol><li class="reply-row"><article class="message"><header>' \
           '<a class="username" href="/members/0">Wren</a> <time datetime="2024-05-03">May 3, 2024</time></header><p>The starter doubled.</p>' \
           '</article></li><li class="reply-row"><article class="message"><header><a class="username" href="/members/5">Fern</a> ' \
           '<time datetime="2024-05-04">May 4, 2024</time></header><p>A second reading confirmed the result.</p></article>' \
           "<div class=\"message-user editor\"><a class=\"username\" href=\"/members/5\">Fern</a><p>#{review} " \
           '<a href="/files/5.pdf">Signed calibration report</a>.</p></div></li></ol></main>'
    markdown = Nokodown.extract(html, url: "https://example.com/threads/starter").markdown
    markdown.should include(review)
    markdown.should include("[Signed calibration report](https://example.com/files/5.pdf)")
  end

  it "writes one line where a style's rule stands between the member panel and the post's line" do
    body = "The starter doubled in volume overnight after its second feeding. I used the original flour and a clean jar."
    ["", "<div class='profile-custom-field profile-time_zone d-none d-md-block'><strong>Time zone:</strong> UTC+03:00</div>",
     "<div class='btn-group dropdown float-end float-md-none mt-2'><button type='button' class='btn btn-secondary dropdown-toggle' data-bs-toggle='dropdown' aria-expanded='false'>Contact</button>" \
       "<ul class='dropdown-menu dropdown-menu-start dropdown-contents p-1'><li><a class='dropdown-item' href='https://lab.example/hours'>" \
       "<span class='office_time-icon'><i class='fa fa-comments fa-fw'></i> Office hours (UTC+3)</span></a></li></ul></div>",
     "<div class='btn-group dropdown float-end float-md-none mt-2'><button type='button' class='btn btn-secondary dropdown-toggle show' data-bs-toggle='dropdown' aria-expanded='true'>Contact</button>" \
       "<ul class='dropdown-menu dropdown-menu-start dropdown-contents p-1 show' style='position: absolute; inset: 0px auto auto 0px; margin: 0px; transform: translate(0px, 2px);' " \
       "data-popper-placement='bottom-start'><li><a class='dropdown-item' href='https://lab.example/hours'>" \
       "<span class='office_time-icon'><i class='fa fa-comments fa-fw'></i> Office hours (UTC+3)</span></a></li></ul></div>"].each do |field|
      posts = [["Wren", 3], ["Basil", 4]].map do |name, day|
        "<div id='p#{day}' class='card mb-2'><div class='card-body p-0'><div class='row m-0'>" \
          "<div id='profile#{day}' class='postprofile col-lg-3 bg2'><div class='text-center mb-2'><div class='mt-1'>" \
          "<a href='./memberlist.php?mode=viewprofile&amp;u=7#{day}' class='username'>#{name}</a><br></div></div>#{field}</div>" \
          "<div class='postbody col-lg-9 p-0'><div class='opacity-50 d-md-none'><hr class='m-0'></div><div id='post_content#{day}'>" \
          "<div class='postbody-before d-flex'><div><a class='post-title' href='#p#{day}'>Re: Starter</a><br>" \
          "<time datetime='2024-05-0#{day}T08:45:00Z'>May #{day}, 2024</time></div></div>" \
          "<div class='px-3 py-2'><div class='content pb-2'>#{name} watched. #{body}</div></div></div></div></div></div></div>"
      end
      markdown = thread(posts, head: '<meta name="generator" content="phpBB">', url: "https://example.com/forum/viewtopic.php?t=25")

      markdown.should include("**Wren** · May 3, 2024\n\nWren watched. #{body}")
      markdown.should_not include("Time zone")
      markdown.scan(/\*\*(?:Wren|Basil)\*\*/).size.should eq(2), field
    end
  end

  it "writes one line where bootlike's contact menu holds two profile fields" do
    entry = lambda do |host, label|
      "<li><a class='dropdown-item' href='https://#{host}.example/people/wren'><span class='#{host}-icon'><i class='fa fa-comments fa-fw'></i> #{label}</span></a></li>"
    end
    posts = [["Wren", 3], ["Basil", 4]].map do |name, day|
      menu = name == "Wren" ? "<div class='btn-group dropdown float-end mt-2'><button type='button' class='btn btn-secondary dropdown-toggle' data-bs-toggle='dropdown' aria-expanded='false'>Contact</button>" \
                              "<ul class='dropdown-menu dropdown-menu-start dropdown-contents p-1'>#{entry.call('research', 'Research profile')}#{entry.call('lab', 'Lab profile')}</ul></div>" : ""
      "<div id='p#{day}' class='card mb-2'><div class='card-body p-0'><div class='row m-0'>" \
        "<div id='profile#{day}' class='postprofile col-lg-3 bg2'><div class='text-center mb-2'><div class='mt-1'>" \
        "<strong><span class='username'>#{name}</span></strong><br></div></div>#{menu}</div>" \
        "<div class='postbody col-lg-9 p-0'><div class='opacity-50 d-md-none'><hr class='m-0'></div><div id='post_content#{day}'>" \
        "<div class='postbody-before d-flex'><div><a class='post-title' href='#p#{day}'>Re: Starter</a><br>" \
        "<time datetime='2024-05-0#{day}T08:45:00Z'>May #{day}, 2024</time></div></div>" \
        "<div class='px-3 py-2'><div class='content pb-2'>#{name} watched. The starter doubled in volume overnight after its second feeding. " \
        "I used the original flour and a clean jar, then left it on the kitchen counter until the morning.</div></div></div></div></div></div></div>"
    end
    markdown = thread(posts, head: '<meta name="generator" content="phpBB">', url: "https://example.com/forum/viewtopic.php?t=25")

    markdown.should include("**Wren** · May 3, 2024\n\nWren watched.")
    markdown.scan(/\*\*(?:Wren|Basil)\*\*/).size.should eq(2)
  end

  it "writes one line where bootlike's field row holds board-local links" do
    posts = [["Wren", 3], ["Basil", 4]].map do |name, day|
      field = name == "Wren" ? "<div class='d-none d-md-block'><strong>Projects:</strong> " \
                               "<!-- l --><a class='postlink-local' href='https://example.com/forum/profile'>profile</a><!-- l --> " \
                               "<!-- l --><a class='postlink-local' href='https://example.com/forum/account'>account</a><!-- l --></div>" : ""
      "<div id='p#{day}' class='card'><div class='card-body'><div class='row'>" \
        "<div id='profile#{day}' class='postprofile col-md-4'><div><strong><span class='username'>#{name}</span></strong></div>" \
        "<div class='d-none d-md-block'><strong>Posts:</strong> <a href='./search.php?author_id=7#{day}'>41</a></div>#{field}</div>" \
        "<div class='postbody'><div class='d-md-none'><hr></div><div id='post_content#{day}'><div class='postbody-before'>" \
        "<time datetime='2024-05-0#{day}T08:45:00Z'>May #{day}, 2024</time></div>" \
        "<div class='content'>#{name} watched. The starter doubled after its second feeding. I used the original flour and a clean jar, " \
        "then checked it the next morning.</div></div></div></div></div></div>"
    end
    markdown = thread(posts, head: '<meta name="generator" content="phpBB">', url: "https://example.com/forum/viewtopic.php?t=25")

    markdown.should include("**Wren** · May 3, 2024\n\nWren watched.")
    markdown.scan(/\*\*(?:Wren|Basil)\*\*/).size.should eq(2)
  end

  it "keeps a co-author's card of bootlike's classes outside bootlike's card body" do
    card = "<div class='postprofile' id='profile3' aria-label='Co-author' itemprop='author'><div>Co-author <span class='username'>Wren Baker</span></div>" \
           "<div><div class='dropdown'><button type='button' class='dropdown-toggle'>Contributor actions</button><ul class='dropdown-menu dropdown-contents'>" \
           "<li><a class='dropdown-item' href='/members/92' itemprop='url'><span class='person-icon'>View forum profile</span></a></li></ul></div></div></div>"
    html = "<!doctype html><meta name='generator' content='phpBB'><title>Trial results</title><main><div class='row'>#{card}" \
           "<div class='col postbody'><header><a class='username' href='/members/72'>Wren Baker</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
           "<p>We recorded the pressure at dawn and checked the same jar again just before noon.</p></div>" \
           "<div class='col revision'><time datetime='2024-05-06'>Last edited May 6, 2024</time></div></div><section class='replies'>" +
           %w[Fern Kay].map do |name|
             "<article class='message'><header><a class='username' href='/members/#{name}'>#{name}</a> <time datetime='2024-05-05'>May 5, 2024</time></header>" \
               "<p>Leave some room in the jar for the next feeding. Mine nearly overflowed by noon.</p></article>"
           end.join + "</section></main>"
    markdown = Nokodown.to_markdown(html, url: "https://example.com/threads/starter")

    markdown.should include("**Wren Baker** · May 3, 2024")
    markdown.scan("**Wren Baker**").size.should eq(2)
  end

  it "keeps the member panel's line a plain rule parts from the post's line" do
    ["<hr>", "<div class='d-md-none'><hr></div>", "<div class='postbody'><div class='d-md-none'><hr></div>"].each do |rule|
      close = rule.start_with?("<div class='postbody'>") ? "</div>" : ""
      markdown = thread([
        "<article class='message'><div id='user-info' role='group' aria-label='Original author' itemprop='contributor'>" \
          "<a class='username' href='/members/73'>Wren Baker</a></div>#{rule}<header><span class='username' data-user-id='72'>Wren Baker</span> " \
          "<time datetime='2024-05-03'>May 3, 2024</time></header><div class='message-body'><p>#{question}</p></div>#{close}</article>",
        post("fern", "<time datetime='2024-05-05T09:10:00Z'>May 5, 2024</time>", answer)
      ])

      markdown.scan("**Wren Baker**").size.should eq(2), rule
      markdown.should include("**Wren Baker** · May 3, 2024\n\n#{question}")
    end
  end

  it "writes one line where the member panel names the poster in no link beside a linked post count" do
    contact = lambda do |day|
      "<dd class='profile-contact'><strong>Contact:</strong><a href='#' class='dropdown-trigger' title='Contact'><span class='sr-only'>Contact</span></a>" \
        "<a href='./ucp.php?i=pm&amp;mode=compose&amp;p=#{day}'><span class='contact-icon pm-icon'>Send private message</span></a></dd>"
    end
    field_set = lambda do |pairs|
      lambda do |_day|
        pairs.map do |label, url, text, kind|
          "<dd class='profile-custom-field'><strong>#{label}:</strong> <a class='#{kind || 'postlink'}' href='#{url}'>#{text || url}</a></dd>"
        end.join
      end
    end
    made = ->(field) { ->(day) { field.call(day).gsub("<a ", "<!-- m --><a ").gsub("</a>", "</a><!-- m -->") } }
    fields = field_set.call([["Code forge", "https://forge.example.net/profile/wren"], ["Community", "https://community.example.net/account/wren"]])
    local = field_set.call([["My gallery", "https://example.com/gallery/profile/wren", "gallery/profile/wren"],
                            ["Member journal", "https://example.com/journal/account/wren", "journal/account/wren"]])
    scripts = field_set.call([["My gallery", "https://example.com/ucp.php?i=profile&amp;mode=signature", "ucp.php?i=profile&amp;mode=signature", "postlink-local"],
                              ["Member journal", "https://example.com/ucp.php?i=profile&amp;mode=avatar", "ucp.php?i=profile&amp;mode=avatar", "postlink-local"]])
    long = "https://workshop.example/members/long-community-name/member-resources"
    shortened = field_set.call([["My gallery", "#{long}/profile/ab", "https://workshop.example/members/long-c ... profile/ab"],
                                ["Member journal", "#{long}/account/ab", "https://workshop.example/members/long-c ... account/ab"]])
    www = "www.workshop.example/members/long-community-name/member-resources"
    shortened_www = field_set.call([["My gallery", "http://#{www}/profile/ab", "www.workshop.example/members/long-commu ... profile/ab"],
                                    ["Member journal", "http://#{www}/account/ab", "www.workshop.example/members/long-commu ... account/ab"]])
    mail = field_set.call([["Workshop", "mailto:account@workshop.example", "account@workshop.example"],
                           ["Society", "mailto:profile@society.example", "profile@society.example"]])
    long_mail = "workshop-starter-baking-lab-calibrations-reports-2024"
    mail_shortened = field_set.call([["Workshop", "mailto:#{long_mail}@profile.io", "workshop-starter-baking-lab-calibration ... profile.io", ""],
                                     ["Society", "mailto:#{long_mail}@account.io", "workshop-starter-baking-lab-calibration ... account.io", ""]])
    own_mail = field_set.call([["Work email", "mailto:wren@example.com", "wren@example.com", ""]])
    censored = made.call(field_set.call([["My gallery", "http://www.workshop.example/contributors/member/directory/profile/ab", "www.workshop.example/contributors/hellr ... profile/ab"],
                                         ["Member journal", "http://www.workshop.example/contributors/member/directory/account/ab", "www.workshop.example/contributors/hellr ... account/ab"]]))
    index = field_set.call([["Home page", "https://example.com/index.php", "index.php", "postlink-local"]])
    portfolio = field_set.call([["Portfolio", "https://example.com/wren", "wren", "postlink-local"]])
    local_words = made.call(field_set.call([["Portfolio", "https://example.com/profile", "profile", "postlink-local"],
                                            ["Journal", "https://example.com/account", "account", "postlink-local"]]))
    censored_tail = made.call(field_set.call([["Lab", "mailto:#{long_mail}@xrude.co.uk", "workshop-starter-baking-lab-calibration ... profile.co.uk", ""],
                                              ["Lab", "mailto:#{long_mail}@xmean.co.uk", "workshop-starter-baking-lab-calibration ... account.co.uk", ""]]))
    censored_words = made.call(field_set.call([["Lab", "mailto:#{long_mail}@xrude.co.uk", "workshop-starter-baking-lab-calibration ... profile withheld.co.uk", ""],
                                               ["Website", "https://field.example/online/tools/spamfilter/directory/my-profile", "https://field.example/online/tools/link removed ... my-profile"],
                                               ["Portfolio", "https://example.com/account page", "account page", "postlink-local"]]))
    censored_href = made.call(field_set.call([["Lab", "https://field.example/aaaaaaaaaaaaaaaa/x/my-profile", "https://field.example/aaaaaaaaaaaaaaaa/ ... my-profile"],
                                              ["Lab", "https://field.example/aaaaaaaaaaaaaaaa/public-directory/mirror-spamsource", "https://field.example/aaaaaaaaaaaaaaaa/ ... profile withheld"]]))
    censored_cut = made.call(field_set.call([["Lab", "https://field.example/fermentation/x/ab/my-profile", "https://field.example/fermentation/emba ... my-profile"],
                                             ["Lab", "https://field.example/fermentation/x/ab/my-account", "https://field.example/fermentation/emba ... my-account"]]))
    censored_tilde = made.call(field_set.call([["Website", "http://archived profile/~wren-fermentation-notebooks-#{"a" * 24}-research-1", "archived profile/~wren-fermentation- ... research-1"],
                                               ["Website", "http://archived profile/~wren-fermentation-notebooks-#{"b" * 24}-research-2", "archived profile/~wren-fermentation- ... research-2"]]))
    censored_word = made.call(field_set.call([["Lab", "https://field.example/labs/experiments/calibrations/xcontraband", "https://field.example/labs/experiments/ ... profile"],
                                             ["Lab", "https://field.example/labs/photographs/catalogue/xrestricted", "https://field.example/labs/photographs/ ... account"]]))
    field1 = made.call(lambda do |_day|
      links = "<a class='postlink-local' href='https://example.com/profile'>profile</a> <a class='postlink-local' href='https://example.com/account'>account</a>"
      "<dd><strong>Portfolio:</strong> #{links}</dd><dd class='profile-custom-field profile-field1'><strong>Portfolio:</strong> #{links}</dd>"
    end)
    dated_fields = lambda do |_day|
      "<dd class='profile-custom-field profile-time_zone'><strong>Time zone:</strong> UTC+03:00</dd>" \
        "<dd class='profile-custom-field profile-birthdate'><strong>Birthday:</strong> 12-05-1987</dd>"
    end
    contacts = lambda do |_day|
      "<dd class='profile-contact'><strong>Contact:</strong><div class='dropdown'><div class='dropdown-contents contact-icons'>" \
        "<a href='https://github.com/wrenbakes' title='GitHub profile'><span class='contact-icon'>GitHub profile</span></a>" \
        "<a href='https://social.example/@wrenbakes' title='Mastodon account'><span class='contact-icon'>Mastodon account</span></a>" \
        "<a href='http://facebook.com/facebook/' title='Facebook'><span class='contact-icon'>Facebook</span></a></div></div></dd>"
    end
    board_contacts = lambda do |_day|
      "<dd class='profile-contact'><strong>Contact:</strong><div class='dropdown'><div class='dropdown-contents contact-icons'><div>" \
        "<a href='/chat/users/wren' title='Chat profile'><span class='contact-icon chat-icon'>Chat profile</span></a>" \
        "<a href='/directory/members/wren' title='Directory profile'><span class='contact-icon directory-icon'>Directory profile</span></a></div></div></div></dd>"
    end
    censored_whole = made.call(field_set.call([["Lab", "https://lab.example/x/batch/calibration/archive/my-profile", "https://lab.example/x/batch/cali ... my-profile"],
                                               ["Lab", "https://lab.example/calibration/fermentation/records/removed", "https://lab.example/calibration/ferment ... no-account"]]))
    blanked = made.call(field_set.call([["Lab", "https://lab.example/records/profile", ""], ["Lab", "https://lab.example/records/account", ""]]))
    trigger = lambda do |_day|
      "<dd class='profile-contact'><strong>Contact:</strong><a href='#' class='dropdown-trigger' title='Contact profile'><span class='sr-only'>Contact profile</span></a></dd>"
    end
    stripped_words = lambda do |day|
      local_words.call(day).gsub(/<!-- m -->/, "").gsub("class='profile-custom-field'", "class='profile-custom-field profile-portfolio'")
    end
    board = "https://example.com/community/fermentation/viewtopic.php?t=25"
    stripped_deep = ->(day) { stripped_words.call(day).gsub("https://example.com/", "https://example.com/community/fermentation/") }
    office = lambda do |_day|
      "<dd class='profile-contact'><strong>Contact:</strong><div class='dropdown'><div class='dropdown-contents contact-icons'>" \
        "<a href='https://booking.example/wren' title='Office hours (UTC+3)'><span class='contact-icon office_time-icon'>Office hours (UTC+3)</span></a></div></div></dd>"
    end
    office_open = lambda do |day|
      office.call(day).sub("<div class='dropdown'>", "<div class='dropdown-container dropdown-left dropdown-down visible dropdown-visible'><div class='dropdown' style='display: block;'>")
                      .sub("</div></div></dd>", "</div></div></div></dd>")
    end
    office_placed = ->(day) { office_open.call(day).sub("style='display: block;'", "style='display: block; margin-left: -176px;'") }
    censored_page = lambda do |_day|
      "<dd><strong>Portfolio:</strong> <!-- l --><a class='postlink-local' href='https://example.com/profile page'>profile page</a><!-- l --></dd>" \
        "<dd><strong>Journal:</strong> <!-- l --><a class='postlink-local' href='https://example.com/account page'>account page</a><!-- l --></dd>"
    end
    numbered = ->(_day) { "<dd class='profile-custom-fieldset profile-field-0'><strong>Portfolio 0:</strong> <!-- l --><a class='postlink-local' href='https://example.com/profile'>profile</a><!-- l --></dd>" }
    censored_spaces = lambda do |_day|
      "<dd><strong>Portfolio:</strong> <!-- l --><a class='postlink-local' href='https://example.com/profile  page'>profile  page</a><!-- l --></dd>" \
        "<dd><strong>Journal:</strong> <!-- l --><a class='postlink-local' href='https://example.com/forum/ view account'> view account</a><!-- l --></dd>"
    end
    on_port = ->(day) { stripped_deep.call(day).gsub("https://example.com/", "https://example.com:8443/") }
    default_port = ->(day) { stripped_deep.call(day).gsub("https://example.com/", "https://example.com:443/") }
    deep_fields = lambda do |path, other|
      lambda do |_day|
        "<dd class='profile-custom-field profile-portfolio'><strong>Portfolio:</strong> <!-- l --><a class='postlink-local' href='https://#{path}/#{other[0]}'>#{other[0]}</a><!-- l --></dd>" \
          "<dd class='profile-custom-field profile-journal'><strong>Journal:</strong> <!-- l --><a class='postlink-local' href='https://#{path}/#{other[1]}'>#{other[1]}</a><!-- l --></dd>"
      end
    end
    censored_folder = deep_fields.call("example.com/community/culturing", %w[profile account])
    censored_slash = deep_fields.call("example.com/community/fermentation", ["profile/ guide", "account/ settings"])
    other_host = deep_fields.call("example.com/community/fermentation", %w[profile account])
    censored_edges = made.call(field_set.call([["Lab", "https://ext.example/xxxxxxxxxxxxxxx/laboratory/fermentation/public.01.pdf", "https://ext.example/xxxxxxxxxxxxxxx/catalog profile ... office account.01.pdf"],
                                               ["Lab", "https://ext.example/xxxxxxxxxxxxxxx/laboratory/fermentation/public.02.pdf", "https://ext.example/xxxxxxxxxxxxxxx/catalog profile ... office account.02.pdf"]]))
    censored_host = made.call(field_set.call([["Project", "https://legacy.example.net/ferments/archive/profile", "https://retiredlaboratoryfermentationar ... ed/profile"],
                                              ["Project", "https://legacy.example.net/calibration/archive/account", "https://retiredlaboratoryfermentationar ... ed/account"]]))
    censored_fragment = made.call(field_set.call([["Projects", "https://photo.example.org/galleries/removed/weekly-exhibits/removed#profile", "https://photo.example.org/galleries/cas ... no#profile"],
                                                  ["Projects", "https://photo.example.org/galleries/removed/previous-exhibits/removed#account", "https://photo.example.org/galleries/cas ... no#account"]]))
    censored_query = made.call(field_set.call([["Website", "https://photo.example.org/galleries/archive/fermentation-notebooks/archive?profile", "https://photo.example.org/galleries/ret ... ed?profile"],
                                               ["Project", "https://photo.example.org/galleries/archive/laboratory-logs/archive?account", "https://photo.example.org/galleries/ret ... ed?account"]]))
    censored_tail_whole = made.call(field_set.call([["Project", "https://legacy.example.net/ferments/archived", "https://retiredlaboratoryfermentationar ... my-profile"],
                                                    ["Project", "https://legacy.example.net/calibration/archived", "https://retiredlaboratoryfermentationar ... my-account"]]))
    censored_equals = made.call(field_set.call([["Project", "https://legacy.example.net/ferments/index?archive=profile", "https://retiredlaboratoryfermentationar ... ed=profile"],
                                                ["Project", "https://legacy.example.net/calibration/index?archive=account", "https://retiredlaboratoryfermentationar ... ed=account"]]))
    censored_www = lambda do |_day|
      %w[profile account].map do |word|
        "<dd class='profile-custom-field profile-project'><strong>Project:</strong> <!-- w --><a class='postlink' href='http://www.legacy.example.net/#{word}s/archived'>" \
          "www.retiredlaboratoryfermentationarchiv ... my-#{word}</a><!-- w --></dd>"
      end.join
    end
    censored_www_words = ->(day) { censored_www.call(day).gsub("www.retiredlaboratoryfermentationarchiv", "www.[link removed]") }
    censored_www_prefix = ->(day) { censored_www.call(day).gsub("www.", "web.") }
    censored_www_host = ->(day) { censored_www.call(day).gsub("http://www.legacy.example.net/", "http://media.test/") }
    censored_www_ellipsis = ->(day) { censored_www.call(day).gsub(" ... ", " … ") }
    censored_www_https = ->(day) { censored_www.call(day).gsub("http://www.legacy.example.net/", "https://www.archive.test/") }
    censored_www_longer = ->(day) { censored_www_https.call(day).gsub(" ... my-", " ... member-") }
    censored_www_marks = ["……", "⋯", "—", "[cut]"].map { |mark| ->(day) { censored_www.call(day).gsub(" ... ", " #{mark} ") } }
    office_described = ->(day) { office_open.call(day).sub("contact-icons'>", "contact-icons' aria-labelledby='contact-title'>") }
    censored_www_short = lambda do |_day|
      "<dd class='profile-custom-field profile-projects'><strong>Projects:</strong> " +
        %w[spring autumn].map do |word|
          "<!-- w --><a class='postlink' href='https://www.archive.test/records/#{word}/archived'>www.fermentationarchivalcatalogueonline ... profile</a><!-- w -->"
        end.join(" ") + "</dd>"
    end
    censored_www_head = ->(day) { censored_www_short.call(day).gsub("fermentationarchivalcatalogueonline ... profile", "old-project ... member-profile") }
    censored_www_unmarked = ->(day) { censored_www_short.call(day).gsub(" ... profile", "  member-profile") }
    censored_www_spoken = ->(day) { censored_www_short.call(day).gsub("www.fermentationarchivalcatalogueonline ... profile", "member profile") }
    censored_https_dash = lambda do |_day|
      "<dd class='profile-custom-field profile-projects'><strong>Projects:</strong> " +
        %w[spring autumn].map do |word|
          "<!-- m --><a class='postlink' href='https://community-baking.example/public/fermentation/#{word}/my-profile'>https://community-baking.example/public — my-profile</a><!-- m -->"
        end.join(" ") + "</dd>"
    end
    board_href = deep_fields.call("example.com/community/fermentation", %w[portfolio archive]).then do |field|
      ->(day) { field.call(day).sub(">portfolio<", ">profile<").sub(">archive<", ">account<") }
    end
    [["", "wren"], [contact, "wren"], ["", "41"], [fields, "wren"], [local, "wren"], [scripts, "wren"], [shortened, "wren"], [shortened_www, "wren"],
     [mail, "wren"], [mail_shortened, "wren"], [own_mail, "wren@example.com"], [censored, "wren"], [contacts, "wren"], [contacts, "Facebook"],
     ["", "@wren"], ["", "@ wren"], [index, "index.php"], [portfolio, "wren"], [local_words, "wren"], [local_words, "profile"],
     [censored_tail, "wren"], [censored_words, "wren"], [dated_fields, "wren"], [censored_href, "wren"], [field1, "wren"], [field1, "profile"], [censored_cut, "wren"], [censored_word, "wren"], [censored_tilde, "wren"],
     [board_contacts, "wren"], [censored_whole, "wren"], [blanked, "wren"], [trigger, "profile"], [stripped_words, "wren"], [office, "wren"], [office_open, "wren"],
     [censored_page, "wren"], [stripped_deep, "wren", board], [numbered, "profile"], [censored_spaces, "wren"],
     [on_port, "wren", board.sub("example.com", "example.com:8443")], [default_port, "wren", board],
     [stripped_deep, "wren", "https://example.com/community/fermentation/topic/starter.html"], [censored_folder, "wren", board],
     [censored_slash, "wren", board], [other_host, "wren", board.sub("example.com", "forum.example.com")], [censored_edges, "wren"],
     [board_href, "wren", board], [board_href, "profile", board], [censored_host, "wren", board], [censored_fragment, "wren"], [censored_query, "wren"],
     [censored_tail_whole, "wren", board], [censored_tail_whole, "wren"], [censored_equals, "wren", board], [board_href, "profile"],
     [censored_www, "wren", board], [censored_www, "wren"],
     [censored_www_words, "wren", board], [censored_www_prefix, "wren"], [censored_www_host, "wren"],
     [censored_www_ellipsis, "wren"], [censored_www_https, "wren", board], [office_placed, "wren"], [censored_www_longer, "wren"],
     *censored_www_marks.map { |mark| [mark, "wren"] }, [office_described, "wren"],
     [censored_www_short, "wren"], [censored_www_head, "wren"], [censored_www_unmarked, "wren"], [censored_https_dash, "wren"], [censored_www_spoken, "wren"]].each do |extra, first, url|
      more = [fields, local, scripts, shortened, shortened_www, mail, mail_shortened, own_mail, censored, contacts, local_words, censored_tail, censored_words, censored_href, field1, censored_cut, censored_word, censored_tilde,
              board_contacts, censored_whole, blanked, stripped_words, office, office_open, censored_page, stripped_deep, numbered, censored_spaces, on_port,
              default_port, censored_folder, censored_slash, other_host, censored_edges, board_href, censored_host, censored_fragment, censored_query,
              censored_tail_whole, censored_equals, censored_www, censored_www_words, censored_www_prefix, censored_www_host, censored_www_ellipsis,
              censored_www_https, office_placed, censored_www_longer, *censored_www_marks, office_described,
              censored_www_short, censored_www_head, censored_www_unmarked, censored_https_dash, censored_www_spoken].include?(extra) ? " I fed it at the same hour each day, kept it in a clean jar on the kitchen counter, and used the same flour throughout." : ""
      posts = [[first, 3, "Starter", question + more], ["basil", 5, "Re: Starter", answer + more]].map do |name, day, subject, body|
        "<div id='p#{day}' class='post has-profile'><div class='inner'>" \
          "<dl class='postprofile' id='profile#{day}'><dt><strong><span class='username'>#{name}</span></strong></dt>" \
          "<dd class='profile-posts'><strong>Posts:</strong> <a href='./search.php?author_id=#{day}&amp;sr=posts'>41</a></dd>" \
          "#{extra.respond_to?(:call) ? extra.call(day) : extra}</dl>" \
          "<div class='postbody'><h3><a href='#p#{day}'>#{subject}</a></h3>" \
          "<p class='author'>by <strong><span class='username'>#{name}</span></strong> " \
          "<time datetime='2024-05-0#{day}T08:45:00Z'>May #{day}, 2024</time></p><div class='content'>#{body}</div></div></div></div>"
      end
      markdown = thread(posts, head: '<meta name="generator" content="phpBB">', url: url || "https://example.com/threads/starter")

      shown = first.sub(/\A@\s*/, "")
      markdown.should include("**#{shown}** · May 3, 2024\n\n#{question}")
      markdown.should include("**basil** · May 5, 2024\n\n#{answer}")
      markdown.scan(/\*\*(?:@\s*)?(?:#{shown}|basil)\*\*/).size.should eq(2), "#{extra.respond_to?(:call) ? extra.call(3) : extra} #{first}"
    end

    posts = [["wren", 3, office.call(3), question], ["basil", 5, "", answer]].map do |name, day, extra, body|
      "<div id='p#{day}' class='post has-profile'><div class='inner'><dl class='postprofile'><dt><a class='username' href='./memberlist.php?u=#{day}'>#{name}</a></dt>#{extra}</dl>" \
        "<div class='postbody'><h3><a href='#p#{day}'>Starter</a></h3><p class='author'>by <strong><a class='username' href='./memberlist.php?u=#{day}'>#{name}</a></strong> " \
        "0#{day} May 2024, 12:00</p><div class='content'>#{body}</div></div></div></div>"
    end
    thread(posts, head: '<meta name="generator" content="phpBB">').should include("Office hours (UTC+3)")

    posts = [["wren", 3, office.call(3), question], ["basil", 5, "", answer]].map do |name, day, extra, body|
      "<div id='p#{day}' class='post has-profile'><div class='inner'><dl id='postprofile'><dt><strong><span class='username'>#{name}</span></strong></dt>#{extra}</dl>" \
        "<div class='postbody'><h3><a href='#p#{day}'>Starter</a></h3><p class='author'>by <strong><span class='username'>#{name}</span></strong> " \
        "<time datetime='2024-05-0#{day}T08:45:00Z'>May #{day}, 2024</time></p><div class='content'>#{body}</div></div></div></div>"
    end
    thread(posts, head: '<meta name="generator" content="phpBB">').should include("Office hours (UTC+3)")

    markdown = thread([
      "<article class='message'><div class='message-user'><a class='username' href='/members/87'>W. Baker</a>" \
      "<span class='contact-icon office_time-icon'>Office hours 09:00–12:00 UTC</span></div><div class='article-content'>" \
      "<header><a class='username' href='/members/87'>W. Baker</a> <time datetime='2024-05-03'>May 3, 2024</time></header><p>#{question}</p><p>#{answer}</p><p>#{question}</p></div></article>",
      post("basil", "<time datetime='2024-05-05T09:10:00Z'>May 5, 2024</time>", answer)
    ])
    markdown.should include("Office hours 09:00–12:00 UTC")

    markdown = thread([
      "<article class='message'><dl class='message-user postprofile'><dt><a class='username' href='/members/87'>W. Baker</a></dt>" \
      "<dd class='office-hours'><span class='contact-icon office_time-icon'>Office hours 09:00–12:00 UTC</span></dd></dl>" \
      "<header><a class='username' href='/members/87'>W. Baker</a> <time datetime='2024-05-03'>May 3, 2024</time></header><p>#{question}</p><p>#{answer}</p></article>",
      post("basil", "<time datetime='2024-05-05T09:10:00Z'>May 5, 2024</time>", answer)
    ])
    markdown.should include("Office hours 09:00–12:00 UTC")

    markdown = thread([
      "<article class='message'><dl class='message-user postprofile'><dt><a class='username' href='/members/87'>W. Baker</a></dt>" \
      "<dd class='office-hours'><div class='contact-icons'><a href='/schedule'><span class='contact-icon office_time-icon'>Office hours 09:00–12:00 UTC</span></a></div></dd></dl>" \
      "<header><a class='username' href='/members/87'>W. Baker</a> <time datetime='2024-05-03'>May 3, 2024</time></header><p>#{question}</p><p>#{answer}</p></article>",
      post("basil", "<time datetime='2024-05-05T09:10:00Z'>May 5, 2024</time>", answer)
    ])
    markdown.should include("Office hours 09:00–12:00 UTC")

    menu = "<div class='dropdown-contents contact-icons' role='group'><a href='/schedule'><span class='contact-icon office_time-icon'>Office hours 09:00–12:00 UTC</span></a></div>"
    [menu, "<div class='dropdown' style='display:block' aria-hidden='false'>#{menu}</div>", "<div class='dropdown open' aria-expanded='true'>#{menu}</div>",
     "<details class='dropdown' open><summary>Contact staff</summary>#{menu}</details>",
     "<div class='dropdown'><button aria-expanded='false'>Choose department</button><ul role='menu' hidden><li>Fermentation</li></ul>" \
       "<section aria-label='Published schedule'>#{menu}</section></div>",
     "<div class='dropdown'><button aria-controls='dept-menu' aria-expanded='false'>Choose department</button><ul id='dept-menu' hidden><li>Fermentation</li></ul>" \
       "#{menu.sub('<div', '<section').sub(%r{</div>\z}, '</section>')}</div>",
     "<div class='dropdown'><button aria-controls='hours' aria-expanded='true'>Contact the lab</button>#{menu.sub("role='group'", "id='hours'")}</div>",
     "<div class='dropdown-container dropdown-left'><a href='#' class='dropdown-trigger'><span class='sr-only'>Contact</span></a>" \
       "<div class='dropdown' style='display:flex'>#{menu.sub(" role='group'", '')}</div></div>",
     "<div class='dropdown-container dropdown-left dropdown-visible'><a href='#' class='dropdown-trigger'><span class='sr-only'>Contact</span></a>" \
       "<div class='dropdown' style='display:flex'>#{menu.sub(" role='group'", '')}</div></div>",
     "<div class='dropdown-container dropdown-visible'><button aria-expanded='true' aria-controls='hours'>Contact the lab</button>" \
       "<div class='dropdown' id='hours' style='display:flex'>#{menu.sub(" role='group'", '')}</div></div>"].each do |group|
      markdown = thread([
        "<article class='message'><dl class='message-user postprofile'><dt><a class='username' href='/members/87'>W. Baker</a></dt>" \
        "<dd class='office-hours'>#{group}</dd></dl>" \
        "<header><a class='username' href='/members/87'>W. Baker</a> <time datetime='2024-05-03'>May 3, 2024</time></header><p>#{question}</p><p>#{answer}</p></article>",
        post("basil", "<time datetime='2024-05-05T09:10:00Z'>May 5, 2024</time>", answer)
      ])
      markdown.should include("Office hours 09:00–12:00 UTC"), group
    end

    entry = "<a href='/schedule' class='last-cell' title='Office hours 09:00–12:00 UTC'><span class='contact-icon office_time-icon' itemprop='openingHours'>Office hours 09:00–12:00 UTC</span></a>"
    ["<div class='dropdown-container dropdown-left visible dropdown-visible'><a href='#' class='dropdown-trigger' title='Contact W. Baker'><span class='sr-only'>Contact W. Baker</span></a>" \
       "<div class='dropdown' style='display:block'><div class='dropdown-contents contact-icons'><div>#{entry}</div></div></div></div>",
     "<div class='dropdown public-schedule'><button class='dropdown-toggle' type='button' aria-expanded='false'>Contact</button>" \
       "<ul class='dropdown-menu dropdown-contents' aria-labelledby='schedule-name'><li><a href='/schedule' class='dropdown-item'>" \
       "<span class='office_time-icon'>Office hours 09:00–12:00 UTC</span></a></li></ul></div>"].each do |group|
      html = "<html><head><meta name='generator' content='XenForo'></head><body><main><h2 id='schedule-name'>Public schedule</h2><div class='posts'>" \
             "<article class='message'><dl class='postprofile'><dt><a class='username' href='/members/87'>W. Baker</a></dt><dd class='office-hours'>#{group}</dd></dl>" \
             "<header><a class='username' href='/members/87'>W. Baker</a> <time datetime='2024-05-03'>May 3, 2024</time></header><p>#{question}</p><p>#{answer}</p></article>" \
             "<article class='message'><header><a class='username' href='/members/basil'>basil</a> <time datetime='2024-05-05'>May 5, 2024</time></header>" \
             "<p>#{answer}</p></article></div></main></body></html>"
      Nokodown.to_markdown(html, url: "https://example.com/threads/starter").should include("Office hours 09:00–12:00 UTC"), group
    end

    group = "<div class='dropdown-container dropdown-left dropdown-down visible dropdown-visible'><a href='#' class='dropdown-trigger' title='Contact W. Baker'><span class='sr-only'>Contact W. Baker</span></a>" \
            "<div class='dropdown' style='display:block; margin-left:-46px;'><div class='dropdown-contents contact-icons'><div>#{entry}</div></div></div></div>"
    html = "<html><head><meta name='generator' content='XenForo'></head><body><main><div class='posts'>" \
           "<article class='message'><dl class='postprofile'><dt><a class='username' href='/members/87'>W. Baker</a></dt><dd class='office-hours'>#{group}</dd></dl>" \
           "<div class='article-content'><header><a class='username' href='/members/87'>W. Baker</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
           "<p>#{question}</p><p>#{answer}</p></div></article>" \
           "<article class='message'><header><a class='username' href='/members/basil'>basil</a> <time datetime='2024-05-05'>May 5, 2024</time></header>" \
           "<p>#{answer}</p></article></div></main></body></html>"
    Nokodown.to_markdown(html, url: "https://example.com/threads/starter").should include("Office hours 09:00–12:00 UTC")

    panel = "<div id='profile87' class='postprofile'><div><a class='username' href='/members/87'>W. Baker</a></div><div class='office-hours'><div class='dropdown public-schedule'>" \
            "<button class='dropdown-toggle' type='button' aria-expanded='true'>Contact</button><ul class='dropdown-menu dropdown-contents show' aria-hidden='false'><li>" \
            "<a href='/schedule' class='dropdown-item'><span class='office_time-icon'>Office hours 09:00–12:00 UTC</span></a></li></ul></div></div></div>"
    html = "<html><head><meta name='generator' content='XenForo'></head><body><main><div class='posts'>" \
           "<article class='message'>#{panel}<div class='article-content'><header><a class='username' href='/members/87'>W. Baker</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
           "<p>#{question}</p><p>#{answer}</p></div></article>" \
           "<article class='message'><header><a class='username' href='/members/basil'>basil</a> <time datetime='2024-05-05'>May 5, 2024</time></header>" \
           "<p>#{answer}</p></article></div></main></body></html>"
    Nokodown.to_markdown(html, url: "https://example.com/threads/starter").should include("Office hours 09:00–12:00 UTC")
  end

  it "keeps the member panel's line when its column holds more" do
    ["<p class='userTitle'>Moderator</p>", "<p>Posts: 41</p>"].each do |extra|
      posts = [["wren", 3, question], ["basil", 5, answer]].map do |name, day, body|
        user = "<a class='username' href='/members/#{name}'>#{name}</a>"
        "<article class='message'><div class='message-cell--user'><section class='message-user'>#{user}</section>#{extra}</div>" \
          "<div class='message-main'><header class='message-attribution'>#{user} <time datetime='2024-05-0#{day}T08:45:00Z'>May #{day}, 2024</time></header>" \
          "<div class='message-content'><p>#{body}</p></div></div></article>"
      end
      markdown = thread(posts)

      markdown.should include("**wren**\n\n#{extra.gsub(/<[^>]+>/, '')}\n\n**wren** · May 3, 2024\n\n#{question}")
      markdown.should include("**basil** · May 5, 2024\n\n#{answer}")
    end
  end

  it "keeps a short post whole that links out" do
    linked = "<div class='message'><div class='message-user'><a class='username' href='/members/SourdoughBaker'>SourdoughBaker</a></div>" \
             "<header><a class='username' href='/members/SourdoughBaker'>SourdoughBaker</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
             "<p>Keep enough room in the jar for a full rise. <a href='/guide'>Feeding instructions</a></p></div>"
    markdown = thread([linked, post("basil", "<time datetime='2024-05-04T09:10:00Z'>May 4, 2024</time>", "<p>#{answer}</p><p>#{question}</p>")])

    markdown.should include("**SourdoughBaker** · May 3, 2024\n\nKeep enough room in the jar for a full rise. [Feeding instructions]")
    markdown.scan("**SourdoughBaker**").size.should == 1
  end

  it "keeps the member panel's line before a reply or a quote of the poster's" do
    user = "<a class='username' href='/members/wren'>wren</a>"
    head = "<div class='message-main'><header>#{user} <time>May 3, 2024</time></header><p>#{question}</p>"
    [
      "#{head}</div><div class='response'><div class='message-user'>#{user} <time>May 4, 2024 at 08:45 UTC</time></div>" \
        "<div><a href='/mixing-log.pdf'>Log</a></div></div>",
      "#{head}<div class='quote'><div class='message-user'>#{user}</div><span>I agree.</span></div></div>",
      "#{head}<div class='message-user'>#{user}<time>May 2, 2024</time></div><p>That advice worked.</p></div>",
      "#{head}</div><div class='response'><div class='message-user'>#{user}</div><ul><li><input type='checkbox' checked></li></ul></div>"
    ].each do |inner|
      markdown = thread([
        "<article class='message'><div class='message-user'>#{user}</div>#{inner}</article>",
        post("basil", "<time datetime='2024-05-05T09:10:00Z'>May 5, 2024</time>", answer)
      ])

      markdown.should include("**wren** · May 3, 2024\n\n#{question}")
      markdown.should match(/#{Regexp.escape(question)}\n\n\*\*wren\*\*( · May [42], 2024( at 08:45 UTC)?)?\n\n(\[Log\]|I agree\.|That advice worked\.|\*\*basil\*\*)/)
    end
  end

  it "keeps the member panel's line in a quote or a reply of the poster's" do
    user = "<a class='username' href='/members/wren'>wren</a>"
    head = "<header>#{user} <time datetime='2024-05-03'>May 3, 2024</time></header><p>#{question}</p>"
    panel = "<div class='message-user'>#{user}</div>"
    {
      "<div class='quote'><div class='message-user'>#{user}</div><span>I agree.</span></div>#{head}" => "I agree.",
      "<div class='quote'><div class='message-user'>#{user}</div><img src='/starter.png' alt='Starter photo'></div>#{head}" => "![Starter photo]",
      "<article class='message'><div class='message-user'>#{user}</div><p>I agree.</p></article>#{head}" => "I agree.",
      "#{head}<div class='quote'><div class='message-user'>#{user}</div><math alttext='2^{10}=1024'></math></div>" => "$2^{10}=1024$",
      "<figure><figcaption>#{panel}</figcaption><blockquote><p>I agree.</p></blockquote></figure>#{head}" => "> I agree.",
      "<q><span class='message-user'>#{user}</span>Yes.</q>#{head}" => "Yes.",
      "<div><cite>#{panel}</cite><blockquote>I fed mine twice.</blockquote></div>#{head}" => "> I fed mine twice.",
      "<details><summary>Earlier reply</summary>#{panel}<blockquote>I fed mine twice.</blockquote></details>#{head}" => "> I fed mine twice.",
      "<div class='quote-author user-info'>#{user}</div><p>I agree.</p>#{head}" => "I agree.",
      "<div class='blockquote'>#{panel}<p>I agree.</p></div>#{head}" => "I agree.",
      "<div class='bbquote'>#{panel}<p>I agree.</p></div>#{head}" => "I agree.",
      "<div class='quotation'>#{panel}<p>I agree.</p></div>#{head}" => "I agree.",
      "<div role='blockquote'>#{panel}<p>I agree.</p></div>#{head}" => "I agree.",
      "<div>#{panel}<p id='quote-435'>I agree.</p></div>#{head}" => "I agree.",
      "<section>#{panel}<div id='blockquote-2'><p>I agree.</p></div></section>#{head}" => "I agree.",
      "#{panel}<p>I agree.</p>#{head}" => "I agree.",
      "#{panel}<span>I agree.</span>#{head}" => "I agree."
    }.each do |inner, shown|
      markdown = thread([
        "<article class='message'><div class='message-user'>#{user}</div>#{inner}</article>",
        post("basil", "<time datetime='2024-05-05T09:10:00Z'>May 5, 2024</time>", answer)
      ])

      markdown.should include("**wren** · May 3, 2024\n\n#{question}")
      markdown.should include("**wren**\n\n#{shown}")
    end

    markdown = thread([
      "<article class='message'>#{panel}#{head}<figure><blockquote>I fed mine twice.</blockquote>" \
      "<figcaption class='message-user'>#{user}</figcaption></figure></article>",
      post("basil", "<time datetime='2024-05-05T09:10:00Z'>May 5, 2024</time>", answer)
    ])

    markdown.should include("> I fed mine twice.\n\n**wren**\n\n**basil**")
  end

  it "keeps the member panel's line of a reply in a post of its kind" do
    user = "<a class='username' href='/members/wren'>wren</a>"
    head = "<header>#{user} <time datetime='2024-05-03'>May 3, 2024</time></header><p>#{question}</p>"
    kinds = [["message unread", "unread message"], ["message dark", "message light"], ["theme-dark message", "message theme-light"],
             ["unread message", "read message"]]
    kinds.product([["post-435", "post-436"], nil]).each do |(outer, inner), ids|
      outer_id, inner_id = ids&.map { |id| " id='#{id}'" }
      markdown = thread([
        "<article class='#{outer}'#{outer_id}><article class='#{inner}'#{inner_id}><div class='message-user'>#{user}</div>" \
        "<p>I agree.</p></article>#{head}</article>",
        "<article class='#{outer}'><header><a class='username' href='/members/basil'>basil</a> <time datetime='2024-05-05'>May 5, 2024</time></header>" \
        "<p>#{answer}</p></article>"
      ])

      markdown.should include("**wren**\n\nI agree.\n\n**wren** · May 3, 2024\n\n#{question}")
    end
  end

  it "keeps the member panel's line where it says more than the post's" do
    posts = [
      ["<a class='username' href='/members/101'>Wren</a>", "<a class='username' href='/members/202'>wren</a> <time>May 3, 2024</time>"],
      ["<a class='username' href='/members/WREN'>Wren</a>", "<a class='username' href='/members/wren'>wren</a> <time>May 3, 2024</time>"],
      ["<a class='username' href='https://bakers.example.net/members/wren'>Wren</a>",
       "<a class='username' href='https://example.com/members/wren'>wren</a> <time>May 3, 2024</time>"],
      ["<a class='username' href='https://elsewhere.example/members/wren'>Wren</a>", "<a class='username' href='/members/wren'>wren</a> <time>May 3, 2024</time>"],
      ["<a href='/members/72'><span class='username'>Wren</span><span class='badge'>Pro</span></a>",
       "<a class='username' href='/members/84'>wren</a> <time>May 3, 2024</time>"],
      ["<a class='username' href='/members/72'>Wren</a>", "<a href='/members/84'><span class='username'>wren</span></a> <time>May 3, 2024</time>"],
      ["<a class='username' href='/members/72'>Wren</a>",
       "<span itemprop='author'><a href='/members/72'>Team</a><a href='/members/84' itemprop='name'>wren</a></span> <time>May 3, 2024</time>"],
      ["<a class='username' href='/users#/profiles/191'>Wren</a>", "<a class='username' href='/users#/profiles/105'>wren</a> <time>May 3, 2024</time>"],
      ["<a class='username' href='/users#@server/a/'>Wren</a>", "<a class='username' href='/users#@server/a'>wren</a> <time>May 3, 2024</time>"],
      ["<a class='username' href='/members/wren/'>Wren</a>", "<a class='username' href='/members/wren'>wren</a> <time>May 3, 2024</time>"],
      ["<a class='username' href='http://example.com/members/wren'>Wren</a>", "<a class='username' href='/members/wren'>wren</a> <time>May 3, 2024</time>"],
      ["<a class='username' href='/user?icid=72'>Wren</a>", "<a class='username' href='/user?icid=84'>wren</a> <time>May 3, 2024</time>"],
      ["<a href='/members/72'><span class='username'>Wren</span><span class='badge'>Pro</span></a><span>Referred by <a href='/members/84'>Wren</a></span>",
       "<a class='username' href='/members/84'>wren</a> <time>May 3, 2024</time>"],
      ["<a href='/members/72'><span class='username'>Wren</span></a><span>Last visitor:</span><a class='username' href='/members/84'>Wren</a>",
       "<a class='username' href='/members/84'>wren</a> <time>May 3, 2024</time>"],
      ["<a class='username' href='/members/wren'>wren</a><div class='post-time'>May 3, 2024 at 08:45 UTC</div>",
       "<a class='username' href='/members/wren'>wren</a> <time>May 3, 2024</time>"],
      ["<a class='username' href='/members/wren'>wren</a><span class='post-date'>May 3, 2024</span>",
       "<a class='username' href='/members/wren'>wren</a> <time>Yesterday</time>"]
    ]
    posts.each do |panel, header|
      markdown = thread([
        "<article class='message'><div class='message-user'>#{panel}</div><div class='message-main'><header>#{header}</header><p>#{question}</p></div></article>",
        post("basil", "<time datetime='2024-05-05T09:10:00Z'>May 5, 2024</time>", answer)
      ])

      markdown.scan(/\*\*wren\*\*/i).size.should == 2
      markdown.should include("#{question}")
    end
  end

  it "writes one line where the member panel links to the post's profile" do
    ["../members/wren", "https://example.com:443/members/wren", "HTTPS://Example.com/members/wren"].each do |link|
      markdown = thread([
        "<article class='message'><div class='message-user'><a class='username' href='#{link}'>wren</a></div>" \
        "<div class='message-main'><header><a class='username' href='/members/wren'>wren</a> <time>May 3, 2024</time></header>" \
        "<p>#{question}</p></div></article>",
        post("basil", "<time datetime='2024-05-05T09:10:00Z'>May 5, 2024</time>", answer)
      ])

      markdown.should include("**wren** · May 3, 2024\n\n#{question}")
      markdown.scan("**wren**").size.should == 1
    end

    markdown = thread([
      "<article class='message'><div class='message-user'><a class='username' href='./wren'>wren</a></div>" \
      "<div class='message-main'><header><a class='username' href='https://example.com/people/wren'>wren</a> <time>May 3, 2024</time></header>" \
      "<p>#{question}</p></div></article>",
      post("basil", "<time datetime='2024-05-05T09:10:00Z'>May 5, 2024</time>", answer)
    ], head: '<meta name="generator" content="XenForo"><base href="https://example.com/people/">')

    markdown.scan("**wren**").size.should == 1
  end

  it "keeps the member panel's line after text in the post, or after the post's line" do
    user = "<a class='username' href='/members/wren'>wren</a>"
    head = "<header>#{user} <time datetime='2024-05-03'>May 3, 2024</time></header><p>#{question}</p>"
    panel = "<div class='message-user'>#{user}</div>"
    {
      "#{head}<p>Last edited by</p>#{panel}" => "Last edited by\n\n**wren**\n\n**basil**",
      "<div>Reviewed by</div>#{panel}#{head}" => "Reviewed by\n\n**wren**\n\n**wren** · May 3, 2024",
      "<p>Last edited by —</p>#{panel}#{head}" => "Last edited by —\n\n**wren**\n\n**wren** · May 3, 2024",
      "<p>Última edición de</p>#{panel}#{head}" => "Última edición de\n\n**wren**\n\n**wren** · May 3, 2024",
      "<p>Last edited by <span>(moderator)</span></p>#{panel}#{head}" => "(moderator)\n\n**wren**\n\n**wren** · May 3, 2024",
      "#{head}<p>Laatst bewerkt door</p>#{panel}" => "Laatst bewerkt door\n\n**wren**\n\n**basil**",
      "#{head}<p>最終編集者</p>#{panel}" => "最終編集者\n\n**wren**\n\n**basil**",
      "#{head}<p>I independently reproduced this.</p>#{panel}" => "I independently reproduced this.\n\n**wren**\n\n**basil**",
      "#{head}<blockquote>Mix again tomorrow.</blockquote><div class='citation'>#{panel}</div>" => "> Mix again tomorrow.\n\n**wren**\n\n**basil**",
      "<div class='edit'>Last edited by —</div><div class='message-inner'>#{panel}#{head}</div>" =>
        "Last edited by —\n\n**wren**\n\n**wren** · May 3, 2024",
      "#{panel}<h3>Verified by the above contributor</h3>#{head}" =>
        "**wren**\n\n### Verified by the above contributor\n\n**wren** · May 3, 2024",
      "#{panel}<div role='blockquote'><h3>“Keep the lid loose.”</h3></div>#{head}" =>
        "**wren**\n\n### “Keep the lid loose.”\n\n**wren** · May 3, 2024"
    }.each do |inner, shown|
      markdown = thread([
        "<article class='message'>#{inner}</article>",
        post("basil", "<time datetime='2024-05-05T09:10:00Z'>May 5, 2024</time>", answer)
      ])

      markdown.should include(shown)
    end
  end

  it "keeps a link beside the member panel's line" do
    user = "<a class='username' href='/members/wren'>wren</a>"
    head = "<header>#{user} <time datetime='2024-05-03'>May 3, 2024</time></header><p>#{question}</p>"
    {
      "<div class='quote'><div class='message-user'>#{user}</div><a href='/log.pdf'>Log</a></div>#{head}" => "[Log](https://example.com/log.pdf)",
      "#{head}<div class='attachment'><div class='user-info'>#{user}</div><a href='/log.pdf'>Mixing log</a></div>" =>
        "[Mixing log](https://example.com/log.pdf)",
      "#{head}<div class='attachments'><div class='message-user'>#{user}</div><ul><li><a href='/log.pdf'>Mixing log</a></li></ul></div>" =>
        "- [Mixing log](https://example.com/log.pdf)"
    }.each do |inner, shown|
      markdown = thread([
        "<article class='message'>#{inner}</article>",
        post("basil", "<time datetime='2024-05-05T09:10:00Z'>May 5, 2024</time>", answer)
      ])

      markdown.should include(shown)
      markdown.should include("**wren** · May 3, 2024\n\n#{question}")
    end
  end

  it "keeps the member cards a post's body lists" do
    cards = [%w[Aster Lab\ safety\ officer], %w[Moss Instrumentation\ engineer], %w[Lark Sample\ custodian]].each_with_index.map do |(name, role), index|
      "<div class='user-info'><a class='username' href='/members/#{87 + index}'>#{name}</a> " \
        "<span>#{role} · <a href='/reports/#{87 + index}.pdf'>Report #{index}</a></span></div>"
    end
    html = "<html><head><meta name='generator' content='XenForo'></head><body><main>" \
           "<article class='message'><header><a class='username' href='/u/wren'>Wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
           "<div class='message-content'><p>The starter doubled in volume overnight.</p><h3>Contributors</h3>#{cards.join}</div></article>" \
           "<article class='message'><header><a class='username' href='/u/fern'>Fern</a> <time datetime='2024-05-05'>May 5, 2024</time></header>" \
           "<p>Leave some room in the jar for the next feeding.</p></article></main></body></html>"
    markdown = Nokodown.to_markdown(html)

    3.times { |index| markdown.should include("[Report #{index}](/reports/#{87 + index}.pdf)") }
  end

  it "keeps a post's files beside an account box between posts" do
    user = "<div class='user-info'><a class='username' href='/u/wren'>Wren</a></div>"
    report = "<div class='files'><div>Attachment</div><a href='/report.pdf'>Laboratory mixing log</a></div>"
    ["", "<div class='attachment'>#{user}<ul><li><a href='/log.pdf'>Mixing log</a></li></ul></div>"].each do |card|
      html = "<html><head><meta name='generator' content='XenForo'></head><body><main>" \
             "<article class='message'><header><a class='username' href='/u/wren'>Wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
             "<p>The starter doubled.</p>#{card}#{report}</article>" \
             "<div class='member-controls'>#{user}<a href='/sign-up'>Register for member features</a> <a href='/pricing'>View the subscription plans</a></div>" \
             "<article class='message'><header><a class='username' href='/u/fern'>Fern</a> <time datetime='2024-05-05'>May 5, 2024</time></header>" \
             "<p>Leave room in the jar.</p></article></main></body></html>"

      Nokodown.to_markdown(html).should include("[Laboratory mixing log](/report.pdf)")
    end
  end

  it "keeps a post's files beside a member panel that names another member" do
    html = "<html><head><meta name='generator' content='XenForo'></head><body><main>" \
           "<article class='message'><header><a class='username' href='/u/wren'>Wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
           "<div class='sources'><div class='user-info'><a class='username' href='/members/48'>Basil Cunningham</a></div><p>Attached records</p>" \
           "<a href='/schedule.pdf'>Original feeding schedule</a> <a href='/temperature.pdf'>Daily temperature chart</a></div>" \
           "<p>The starter doubled.</p><div class='files'><p>Attachment</p><a href='/report.pdf'>Laboratory mixing log</a></div></article>" \
           "<article class='message'><header><a class='username' href='/u/fern'>Fern</a> <time datetime='2024-05-05'>May 5, 2024</time></header>" \
           "<p>Leave room in the jar before mixing again.</p></article></main></body></html>"

    markdown = Nokodown.to_markdown(html)
    markdown.should include("**Basil Cunningham**")
    markdown.should include("[Laboratory mixing log](/report.pdf)")
    markdown.should include("[Daily temperature chart](/temperature.pdf)")
  end

  it "keeps the files in groups around a group kept for its member panel's line" do
    html = "<html><head><meta name='generator' content='XenForo'></head><body><main>" \
           "<article class='message'><div id='wrap'><div id='outer'><div id='inner'><div class='user-info'>" \
           "<a class='username' href='/u/contributor'>Basil Alexander Cunningham of West Lancashire</a></div><a href='/schedule.pdf'>PDF</a></div> " \
           "<a href='/notes.pdf'>Log</a></div> <a href='/data.pdf'>CSV</a></div>" \
           "<header><a class='username' href='/u/wren'>Wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
           "<p>The starter doubled in volume overnight after its second feeding on the kitchen counter.</p></article>" \
           "<article class='message'><header><a class='username' href='/u/fern'>Fern</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
           "<p>A second feeding in a clean jar helped mine recover overnight too.</p></article></main></body></html>"

    markdown = Nokodown.to_markdown(html)
    markdown.should include("**Basil Alexander Cunningham of West Lancashire**\n\n[PDF](/schedule.pdf)\n\n[Log](/notes.pdf)\n\n[CSV](/data.pdf)")
  end

  it "keeps a member panel's line held inside a group held after it" do
    html = "<html><head><meta name='generator' content='XenForo'></head><body><main>" \
           "<article class='message'><header><a class='username' href='/u/wren'>Wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
           "<p>The starter doubled.</p><div id='group'><div class='supplier' id='credit0'><div class='user-info'><span class='username'>Basil Cunningham</span></div><p></p></div>" \
           "<div class='user-info'><a class='username' href='/members/49'>Aster Marshall</a></div></div>" \
           "<div class='reviewer' id='other'><div class='message-user'><span class='username'>Mira Rivers</span></div><p></p></div></article>" \
           "<article class='message'><header><a class='username' href='/u/fern'>Fern</a> <time datetime='2024-05-05'>May 5, 2024</time></header>" \
           "<p>Leave room in the jar.</p></article></main></body></html>"

    markdown = Nokodown.to_markdown(html, url: "https://example.com/t")
    markdown.should include("**Basil Cunningham**\n\n**Aster Marshall**\n\n**Mira Rivers**")
  end

  it "prunes like a page when cleaning keeps little more than the panels' lines" do
    html = "<html><head><meta name='generator' content='XenForo'></head><body><main>" \
           "<article class='message'><header><a class='username' href='/u/wren'>Wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
           "<p>The starter doubled.</p><div id='group'><div class='contributor' id='credit0'><div class='user-info'><a class='username' href='/members/48'>Basil Cunningham</a></div>" \
           "<div><p>Measurements</p><a href='/raw.pdf'>Mixing log A</a></div></div>" \
           "<div class='user-info'><a class='username' href='/members/49'>Aster Marshall</a></div></div>" \
           "<footer><p>Original laboratory records.</p><a href='/mix.pdf'>Mixing log</a></footer>" \
           "<aside><p>Note A. The mixer was weighed before fermentation and the total was entered in the register. </p></aside>" \
           "<aside><p>Note B. The water was weighed before fermentation and the total was entered in the register. </p></aside></article>" \
           "<article class='message'><header><a class='username' href='/u/fern'>Fern</a> <time datetime='2024-05-05'>May 5, 2024</time></header>" \
           "<p>Leave room in the jar.</p></article></main></body></html>"

    markdown = Nokodown.to_markdown(html, url: "https://example.com/t")
    markdown.should include("(https://example.com/raw.pdf)", "(https://example.com/mix.pdf)", "Note A.", "Note B.", "**Basil Cunningham**")
  end

  it "prunes like a page when what is kept is only a container held for its panels" do
    html = "<html><head><meta name='generator' content='XenForo'></head><body><main>" \
           "<article class='message'><header><a class='username' href='/u/wren'>Wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
           "<p>The starter doubled.</p><div class='contributors'><div class='contributor'><div class='user-info'><a class='username' href='/members/48'>Basil Cunningham</a></div>" \
           "<div><span>Measurements for both test jars</span> <a href='/raw.pdf'>Mixing log A</a></div></div>" \
           "<div class='user-info'><a class='username' href='/members/49'>Aster Marshall</a></div></div>" \
           "<footer><p>Original laboratory records.</p><a href='/mix.pdf'>Mixing log</a></footer>" \
           "<aside><p>Note A. The starter was weighed at noon and entered into the batch record. We kept a copy.</p></aside>" \
           "<aside><p>Note B. The water was weighed at noon and recorded alongside the flour.</p></aside></article>" \
           "<article class='message'><header><a class='username' href='/u/fern'>Fern</a> <time datetime='2024-05-05'>May 5, 2024</time></header>" \
           "<p>Leave room in the jar.</p></article></main></body></html>"

    markdown = Nokodown.to_markdown(html, url: "https://example.com/t")
    markdown.should include("(https://example.com/raw.pdf)", "(https://example.com/mix.pdf)", "Note A.", "Note B.")
    markdown.should_not include("nokodown")
  end

  it "keeps a file beside member panels on the lighter pass" do
    credit = lambda do |id, member, name, file|
      "<div class='contributor' id='credit#{id}'><div class='user-info'><a class='username' href='/members/#{member}'>#{name}</a></div>" \
        "<p>Original records</p><a href='/#{file}.pdf'>Mixing log #{file[-1].upcase}</a></div>"
    end
    html = "<html><head><meta name='generator' content='XenForo'></head><body><main>" \
           "<article class='message'><header><a class='username' href='/u/wren'>Wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
           "<p>The starter doubled.</p><ul id='group'><li>#{credit.call(0, 48, 'Basil Cunningham', 'trial-a')}" \
           "<div class='user-info'><a class='username' href='/members/49'>Aster Marshall</a></div></li></ul>" \
           "#{credit.call(2, 50, 'Lark Bronson', 'trial-b')}#{credit.call(3, 51, 'Cori Meyer', 'trial-c')}</article>" \
           "<article class='message'><header><a class='username' href='/u/fern'>Fern</a> <time datetime='2024-05-05'>May 5, 2024</time></header>" \
           "<p>Leave room in the jar.</p></article></main></body></html>"

    markdown = Nokodown.to_markdown(html, url: "https://example.com/t")
    markdown.should include("(https://example.com/trial-a.pdf)", "(https://example.com/trial-b.pdf)", "(https://example.com/trial-c.pdf)")
  end

  it "keeps a box of files that is most of a post without the lines on the lighter pass" do
    html = "<html><head><meta name='generator' content='XenForo'></head><body><main>" \
           "<article class='message'><header><a class='username' href='/u/wren'>Wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
           "<p>The starter doubled.</p><div><p>Files</p><a href='/evidence-0.pdf'>Laboratory mixing report</a> " \
           "<a href='/evidence-1.pdf'>Fermentation observation</a> <a href='/evidence-2.pdf'>Temperature register</a> " \
           "<a href='/evidence-3.pdf'>Ingredient weight report</a></div>" \
           "<div class='user-info'><span class='username'>Basil Alexander Cunningham</span></div>" \
           "<aside><p>The weighing procedure was recorded in the laboratory register before the batches were prepared.</p></aside></article>" \
           "<article class='message'><header><a class='username' href='/u/fern'>Fern</a> <time datetime='2024-05-05'>May 5, 2024</time></header>" \
           "<p>Leave room in the jar.</p></article></main></body></html>"

    markdown = Nokodown.to_markdown(html, url: "https://example.com/t")
    markdown.should include("(https://example.com/evidence-0.pdf)", "(https://example.com/evidence-3.pdf)")
  end

  it "keeps a file in a paragraph beside two member panels" do
    html = "<html><head><meta name='generator' content='XenForo'></head><body><main>" \
           "<article class='message'><header><a class='username' href='/u/wren'>Wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
           "<p>The starter doubled.</p><section class='attachments'><p><span class='user-info'><a class='username' href='/members/48'>Basil Cunningham</a></span> " \
           "<span class='user-info'><a class='username' href='/members/49'>Aster Marshall</a></span> <a href='/trial-a.pdf'>Mixing log A</a></p></section></article>" \
           "<article class='message'><header><a class='username' href='/u/fern'>Fern</a> <time datetime='2024-05-05'>May 5, 2024</time></header>" \
           "<p>Leave room in the jar.</p></article></main></body></html>"

    Nokodown.to_markdown(html, url: "https://example.com/t").should include("[Mixing log A](https://example.com/trial-a.pdf)")
  end

  it "keeps a file in a paragraph beside two member panels on a pruned page" do
    files = (0..2).map { |index| "<div class='files'><p>Supporting file</p><a href='/log-#{index}.pdf'>#{'Laboratory mixing results ' * 3}</a></div>" }.join
    html = "<html><head><meta name='generator' content='XenForo'></head><body><main>" \
           "<article class='message'><header><a class='username' href='/u/wren'>Wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
           "<p>The starter doubled.</p><section class='attachments'><p><span class='user-info'><a class='username' href='/members/48'>Basil Cunningham</a></span> " \
           "<span class='user-info'><a class='username' href='/members/49'>Aster Marshall</a></span> <a href='/trial-a.pdf'>Mixing log A</a></p></section>#{files}</article>" \
           "<article class='message'><header><a class='username' href='/u/fern'>Fern</a> <time datetime='2024-05-05'>May 5, 2024</time></header>" \
           "<p>Leave room in the jar.</p></article></main></body></html>"

    Nokodown.to_markdown(html).should include("[Mixing log A](/trial-a.pdf)")
  end

  it "keeps a paragraph of files beside an unlinked member panel" do
    html = "<html><head><meta name='generator' content='XenForo'></head><body><main>" \
           "<article class='message'><header><a class='username' href='/u/wren'>Wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
           "<p>The starter doubled.</p><section class='attachments'><p>Files</p><p><span class='user-info'><span class='username'>Basil Cunningham</span></span> " \
           "<a href='/report.pdf'>Report</a> <a href='/methods.pdf'>Methods</a> <a href='/records.pdf'>Records</a></p></section></article>" \
           "<article class='message'><header><a class='username' href='/u/fern'>Fern</a> <time datetime='2024-05-05'>May 5, 2024</time></header>" \
           "<p>Leave room in the jar.</p></article></main></body></html>"

    markdown = Nokodown.to_markdown(html, url: "https://example.com/t")
    markdown.should include("Basil Cunningham")
    markdown.should include("[Records](https://example.com/records.pdf)")
  end

  it "keeps two boxes of files when one credits a member" do
    box = lambda do |kind, label, credit|
      links = ["Batch reference report", "Fermentation observation", "Temperature register"].each_with_index.map do |name, index|
        "<a href='/#{kind}-#{index}.pdf'>#{name}</a>"
      end
      "<div class='#{kind}-files'><p>#{label}</p>#{credit}#{links.join(' ')}</div>"
    end
    credit = "<div class='user-info'><span class='username'>Basil Cunningham</span></div>"
    html = "<html><head><meta name='generator' content='XenForo'></head><body><main>" \
           "<article class='message'><header><a class='username' href='/u/wren'>Wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
           "<p>The starter doubled.</p>#{box.call('first', 'Primary files', credit)}#{box.call('second', 'Follow-up files', '')}</article>" \
           "<article class='message'><header><a class='username' href='/u/fern'>Fern</a> <time datetime='2024-05-05'>May 5, 2024</time></header>" \
           "<p>Leave room in the jar.</p></article></main></body></html>"

    markdown = Nokodown.to_markdown(html, url: "https://example.com/t")
    markdown.should include("[Temperature register](https://example.com/first-2.pdf)")
    markdown.should include("[Temperature register](https://example.com/second-2.pdf)")
  end

  it "keeps a post's footer and notes beside a short aside that credits a member" do
    html = "<html><head><meta name='generator' content='XenForo'></head><body><main>" \
           "<article class='message'><header><a class='username' href='/u/wren'>Wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
           "<p>The starter doubled.</p><aside><p>The total weight of the bowl and the starter was entered in the kitchen register. " \
           "I took another reading the following morning. Recorded by <span class='user-info'><a class='username' href='/members/48'>" \
           "Basil Alexander Cunningham of West Lancashire</a></span> <a href='/weights.pdf'>Weighing sheet</a></p></aside>" \
           "<footer><p>Full records</p><a href='/oven.pdf'>Baking schedule</a></footer><aside><p>The mixture tripled in volume while it rested " \
           "on the kitchen counter. We wrote down the time and returned the bowl to the bench.</p></aside></article>" \
           "<article class='message'><header><a class='username' href='/u/fern'>Fern</a> <time datetime='2024-05-05'>May 5, 2024</time></header>" \
           "<p>Leave room in the jar.</p></article></main></body></html>"

    markdown = Nokodown.to_markdown(html, url: "https://example.com/t")
    markdown.should include("[Baking schedule](https://example.com/oven.pdf)")
    markdown.should include("The mixture tripled in volume")
  end

  it "keeps a box of files and a post's report and notes when falling back" do
    page = "<html><head><meta name='generator' content='XenForo'></head><body><main>" \
           "<article class='message'><header><a class='username' href='/u/wren'>Wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
           "<p>The starter doubled.</p><section class='attachments'><p><span class='user-info'><span class='username'>Basil Cunningham</span></span> " \
           "<a href='/record-0.pdf'>Mixing log</a> <a href='/record-1.pdf'>Proofing notes</a> <a href='/record-2.pdf'>Temperature chart</a></p></section>" \
           "<footer><a href='/lab.pdf'>Original laboratory report</a></footer>" \
           "<aside><p>The second trial was conducted before noon on Friday after the original fermentation had slowed.</p></aside>" \
           "<aside><p>Water and flour weighed separately on the laboratory scale before the mixture was recorded.</p></aside></article>" \
           "<article class='message'><header><a class='username' href='/u/fern'>Fern</a> <time datetime='2024-05-05'>May 5, 2024</time></header>" \
           "<p>Leave room in the jar.</p></article></main></body></html>"
    reduced = "<html><head><meta name='generator' content='XenForo'></head><body><main>" \
              "<article class='message'><header><a class='username' href='/u/wren'>Wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
              "<p>The starter doubled.</p><p><span class='user-info'><span class='username'>Basil</span></span> " \
              "<a href='/sample-a.pdf'>Sample A</a> <a href='/sample-b.pdf'>Sample B</a></p></article>" \
              "<article class='message'><header><a class='username' href='/u/fern'>Fern</a> <time datetime='2024-05-05'>May 5, 2024</time></header>" \
              "<p>Leave room in the jar.</p></article></main></body></html>"

    markdown = Nokodown.to_markdown(page, url: "https://example.com/t")
    markdown.should include("[Temperature chart](https://example.com/record-2.pdf)")
    markdown.should include("[Original laboratory report](https://example.com/lab.pdf)")
    markdown.should include("Water and flour weighed separately")
    Nokodown.to_markdown(reduced, url: "https://example.com/t").should include("**Basil**\n\n[Sample A](https://example.com/sample-a.pdf)")
  end

  it "keeps an aside with a member's credit that one reading kept" do
    aside = lambda do |note, body|
      "<html><head><meta name='generator' content='XenForo'></head><body><main>" \
        "<article class='message'><header><a class='username' href='/u/wren'>Wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
        "<p>#{body}</p><aside><p>We measured the mixture and logged the results. The reference temperature and humidity are in the notebook. #{note} " \
        "Logged by <span class='user-info'><a class='username' href='/members/48'>Basil Alexander Cunningham of West Lancashire</a></span> " \
        "<a href='/weighing.pdf'>Weighing sheet</a></p></aside></article>" \
        "<article class='message'><header><a class='username' href='/u/fern'>Fern</a> <time datetime='2024-05-05'>May 5, 2024</time></header>" \
        "<p>Leave room in the jar so the mixture can expand. Clean the rim and write down the temperature.</p></article></main></body></html>"
    end
    short = aside.call("We will check the jar again tomorrow at noon.", "The starter doubled after its second feeding and held steady.")
    long = aside.call("The next check is tomorrow after the second feeding. I left the jar on the counter.",
                      "The starter doubled in volume after the second feeding and then held steady on the counter. I used the same flour " \
                      "and a clean jar for both feedings. I kept the kitchen window closed all night while the mixture rested.")

    [short, long].each do |html|
      Nokodown.to_markdown(html, url: "https://example.com/t").should include("[Weighing sheet](https://example.com/weighing.pdf)")
    end
  end

  it "keeps the container of an aside with a member's credit" do
    html = "<html><head><meta name='generator' content='XenForo'></head><body><main>" \
           "<article class='message comment'><header><a class='username' href='/u/Wren'>Wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
           "<p>It doubled up.</p><div><aside><p>We checked the temperature and humidity before the second feeding started. " \
           "<span class='user-info'><span class='username'>Basil Cunningham</span> cleaned the instruments and calibrated the temperature probe " \
           "before we started the regular evening measurements.</span></p></aside><p><a href='/reference-control.pdf'>Reference measurements</a></p></div>" \
           "<aside><p>We mixed the second batch overnight and checked both jars in the morning. The plain starter had doubled and the rye starter " \
           "was already close to the lid. <a href='/target0.pdf'>Original laboratory report for batch A</a></p></aside></article>" \
           "<article class='message comment'><header><a class='username' href='/u/Fern'>Fern</a> <time datetime='2024-05-05'>May 5, 2024</time></header>" \
           "<p>We had the same result using a smaller jar this morning. It is easier to see how much the starter rises when the sides are straight, " \
           "and the rubber band stayed in place overnight. I washed the jar and marked the new level before feeding both samples again.</p></article>" \
           "</main></body></html>"

    markdown = Nokodown.to_markdown(html)
    markdown.should include("Basil Cunningham cleaned the instruments")
    markdown.should include("[Reference measurements](/reference-control.pdf)")
  end

  it "keeps a post's note after a credited footer" do
    html = lambda do |title|
      "<html><head><meta name='generator' content='XenForo'></head><body><main>" \
        "<article class='message'><header><a class='username' href='/u/Wren'>Wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
        "<p>It doubled up.</p><h3>Read more</h3><section><footer><p>" +
        (1..3).map { |index| "<a href='/chart#{index}.pdf'>Humidity and temperature observations before and after feeding #{index}</a>" }.join(" ") +
        " <span class='user-info'><a class='username' href='/staff/basil'>Basil Cunningham</a> #{title}</span></p></footer>" \
        "<p>We observed a level rise after feeding the starter. <a href='/witness.pdf'>Witness statement</a></p></section></article>" \
        "<article class='message'><header><a class='username' href='/u/Fern'>Fern</a> <time datetime='2024-05-05'>May 5, 2024</time></header>" \
        "<p>Leave it room. We observed a level rise after feeding the starter. </p></article></main></body></html>"
    end

    markdown = Nokodown.to_markdown(html.call("The senior laboratory safety officer and verifier for this session"))
    markdown.should include("[Witness statement](/witness.pdf)")
    markdown = Nokodown.to_markdown(html.call("<a href='/qualifications.pdf'>The senior laboratory safety officer and verifier for this session</a>"))
    markdown.should include("[Witness statement](/witness.pdf)")
    markdown.should_not include("chart1.pdf")
  end

  it "keeps a post's note after a footer removed as furniture" do
    html = "<html><head><meta name='generator' content='XenForo'></head><body><main>" \
           "<article class='message'><header><a class='username' href='/u/Wren'>Wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
           "<p>Initial test.</p><p>Reviewed by <span class='user-info'><a class='username' href='/staff/basil'>Basil Cunningham</a> Records officer</span>.</p>" \
           "<h3>Read more</h3><section><footer><p><a href='/chart0.pdf'>Overnight humidity and temperature readings for the rye culture</a> " \
           "<a href='/chart1.pdf'>Reference calibration from the independent sensor</a> <a href='/chart2.pdf'>Initial and final temperatures in the comparison batch</a></p></footer>" \
           "<p>The reading was confirmed at noon. <a href='/witness.pdf'>Witness statement</a></p></section></article>" \
           "<article class='message'><header><a class='username' href='/u/Fern'>Fern</a> <time datetime='2024-05-05'>May 5, 2024</time></header>" \
           "<p>Please allow room for the next feeding. </p></article></main></body></html>"

    markdown = Nokodown.to_markdown(html)
    markdown.should include("The reading was confirmed at noon. [Witness statement](/witness.pdf)")
    markdown.should include("**Basil Cunningham**")
  end

  it "keeps a post's files that outweigh the rest without the lines" do
    links = (0..3).map { |index| "<a href='/schedule#{index}.pdf'>#{['Rye starter protocol', 'Feeding timetable', 'Fermentation diary', 'Rye starter protocol'][index]} #{index}</a>" }
    html = "<html><head><meta name='generator' content='XenForo'></head><body><main>" \
           "<article class='message'><div class='user-info'><a class='username' href='/u/contributor'>Basil Alexander Cunningham of West Lancashire</a></div>" \
           "<header><a class='username' href='/u/Wren'>Wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
           "<p>The starter doubled. </p><div class='files'><div>#{links.join(' ')}</div></div></article>" \
           "<article class='message'><header><a class='username' href='/u/Fern'>Fern</a> <time datetime='2024-05-05'>May 5, 2024</time></header>" \
           "<p>Leave room in the jar.</p></article></main></body></html>"

    markdown = Nokodown.to_markdown(html)
    markdown.should include("[Rye starter protocol 0](/schedule0.pdf) [Feeding timetable 1](/schedule1.pdf)")
  end

  it "keeps a post's files whatever the panels beside them say" do
    message = lambda do |inside|
      "<article class='message'><header><a class='username' href='/u/wren'>Wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header>#{inside}</article>"
    end
    fern = "<article class='message'><header><a class='username' href='/u/fern'>Fern</a> <time datetime='2024-05-05'>May 5, 2024</time></header>" \
           "<p>Leave room in the jar.</p></article>"
    files = "<div class='files'><p>Attachment</p><a href='/report.pdf'>Laboratory mixing log</a></div>"
    sources = lambda do |name, extra = ""|
      "<div class='sources'><div class='user-info'><a class='username' href='/members/48'>#{name}</a>#{extra}</div><p>Attached records</p>" \
        "<a href='/schedule.pdf'>Original feeding schedule</a> <a href='/temperature.pdf'>Daily temperature chart</a></div>"
    end
    three = "<div class='sources'><div class='user-info'><a class='username' href='/members/48'>Basil Cunningham</a></div>" \
            "<a href='/first.pdf'>First trial data</a> <a href='/water.pdf'>Water measurements</a> <a href='/oven.pdf'>Oven temperature</a></div>"
    quoted = "<section role='blockquote'><div class='member-controls'><div class='user-info'><a class='username' href='/m/cedar'>Wren</a></div>" \
             "<a href='/archive/prior-schedule'>See the past feeding schedule</a> <a href='/archive/temperature'>See the overnight temperature</a></div></section>"
    [
      [message.call("#{sources.call('Basil Cunningham', ' <span>Referred by Wren</span>')}<p>The starter doubled.</p>#{files}"),
       ["[Laboratory mixing log](/report.pdf)", "[Daily temperature chart](/temperature.pdf)"]],
      [message.call("<p>The starter doubled.</p>#{files}#{three}"), ["[Oven temperature](/oven.pdf)"]],
      [message.call("<section class='message-content'><p>The starter doubled.</p>#{files}#{quoted}</section>"),
       ["[Laboratory mixing log](/report.pdf)", "[See the overnight temperature](/archive/temperature)"]],
      ["<div class='row'>#{sources.call('Wren')}#{message.call("<p>The starter doubled.</p>#{files}")}</div>",
       ["[Laboratory mixing log](/report.pdf)"]]
    ].each do |post, links|
      html = "<html><head><meta name='generator' content='XenForo'></head><body><main>#{post}#{fern}</main></body></html>"

      markdown = Nokodown.to_markdown(html)
      links.each { |link| markdown.should include(link) }
    end
  end

  it "keeps the links beside the poster's member panel lower in the post" do
    ["", " aria-describedby='owner'"].each do |described|
      html = "<html><head><meta name='generator' content='XenForo'></head><body><main>" \
             "<article class='message'><header><a class='username' href='/u/wren'>Wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
             "<p>The starter doubled.</p><div class='files'><p>Attachment</p><a href='/report.pdf'>Laboratory mixing log</a></div>" \
             "<div class='sources'#{described}><div class='user-info' id='owner'><a class='username' href='/u/wren'>Wren</a></div>" \
             "<a href='/first.pdf'>First trial data</a> <a href='/water.pdf'>Water measurements</a> <a href='/oven.pdf'>Oven temperature</a></div></article>" \
             "<article class='message'><header><a class='username' href='/u/fern'>Fern</a> <time datetime='2024-05-05'>May 5, 2024</time></header>" \
             "<p>Leave room in the jar.</p></article></main></body></html>"

      Nokodown.to_markdown(html).should include("[Oven temperature](/oven.pdf)")
    end
  end

  it "keeps the member cards below a post's first paragraph" do
    %w[Aster Wren].each do |first|
      cards = [[first, "Lab safety officer", "Safety review"], ["Moss", "Instrumentation engineer", "Instrument calibration"],
               ["Lark", "Sample custodian", "Sample manifest"]].each_with_index.map do |(name, role, report), index|
        "<div class='user-info'><a class='username' href='/members/#{87 + index}'>#{name}</a> " \
          "<span>#{role} · <a href='/reports/#{87 + index}.pdf'>#{report}</a></span></div>"
      end
      html = "<html><head><meta name='generator' content='XenForo'></head><body><main>" \
             "<article class='message'><header><a class='username' href='/u/wren'>Wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
             "<p>The starter doubled in volume overnight.</p><h3>Contributors</h3>#{cards.join}</article>" \
             "<article class='message'><header><a class='username' href='/u/fern'>Fern</a> <time datetime='2024-05-05'>May 5, 2024</time></header>" \
             "<p>Leave some room in the jar for the next feeding.</p></article></main></body></html>"

      markdown = Nokodown.to_markdown(html)
      markdown.should include("Lab safety officer · [Safety review](/reports/87.pdf)")
      markdown.should include("Sample custodian · [Sample manifest](/reports/89.pdf)")
    end

    roster = lambda do |people|
      "<ul>#{people.map { |name, id, role, kind| "<li><div class='user-info#{kind}'><a class='username' href='/members/#{id}'>#{name}</a> <span>#{role} · <a href='/reports/#{id}.pdf'>Report #{id}</a></span></div></li>" }.join}</ul>"
    end
    html = "<html><head><meta name='generator' content='XenForo'></head><body><main><div class='reply-row'>" \
           "#{roster.call([['Wren', 87, 'Lab safety officer', ' reviewer']])}" \
           "<article class='message'><header><a class='username' href='/members/87'>Wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
           "<p>The starter doubled. I weighed the jar before and after the second feeding.</p></article>" \
           "<article class='message'><header><span class='username'>Advertisement</span> <time datetime='2024-05-04'>May 4, 2024</time></header><p>Sponsored content.</p></article></div>" \
           "<div class='reply-row'><article class='message'><header><a class='username' href='/u/Fern'>Fern</a> <time datetime='2024-05-05'>May 5, 2024</time></header><p>Leave room in the jar.</p></article>" \
           "#{roster.call([['Daisy', 187, 'Alternate recorder and steward of the signed instrumentation calibration notes for this laboratory'],
                           ['Clover', 188, 'Senior international instrumentation and engineering representative, fermentation division'],
                           ['Iris', 189, 'Custodian of the laboratory sample and certifications for the regional examination board']])}</div></main></body></html>"
    markdown = Nokodown.to_markdown(html)
    markdown.should include("**Wren** · May 3, 2024\n\nThe starter doubled.")
    markdown.should include("Lab safety officer · [Report 87](/reports/87.pdf)")

    card = lambda do |name, id, role, kind = ""|
      "<div class='message-user#{kind}'><a class='username' href='/members/#{id}'>#{name}</a> <span>#{role} · <a href='/files/#{id}.pdf'>Report #{id}</a></span></div>"
    end
    html = "<html><head><meta name='generator' content='XenForo'></head><body><main><div class='reply-row'><article class='message'>" \
           "<ul><li>#{card.call('Wren', 87, 'Safety officer for the fermentation project')}</li></ul>" \
           "<header><a class='username' href='/members/87'>Wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
           "<p>The starter doubled overnight. I marked the height of the mixture before the second feeding and weighed the jar at the same hour the next morning. " \
           "The other jar rose more slowly on the cooler side of the kitchen. I have attached the signed measurements.</p></article></div>" \
           "<div class='reply-row'><div class='contributors'>#{card.call('Fern', 89, 'Lab technician')}</div><article class='message'>" \
           "<header><a class='username' href='/members/89'>Fern</a> <time datetime='2024-05-04'>May 4, 2024</time></header>" \
           "<p>A second reading confirmed the result. The starter in my jar also reached the mark by noon.</p></article></div>" \
           "<footer><div class='contributors'>#{card.call('Morgan', 17, 'Records coordinator')}</div></footer></main></body></html>"
    markdown = Nokodown.to_markdown(html)
    markdown.should include("**Wren** · May 3, 2024\n\nThe starter doubled overnight.")
    markdown.should include("**Fern** · May 4, 2024\n\nA second reading confirmed the result.")

    html = "<html><head><meta name='generator' content='XenForo'></head><body><main><div class='reply-row'>" \
           "<section aria-label='Contributors'><section>#{card.call('Wren', 87, 'Lab safety officer', ' reviewer').sub('message-user', 'user-info')}</section></section>" \
           "<article class='message'><header><a class='username' href='/members/87'>Wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
           "<p>The starter doubled. I weighed the jar before and after the second feeding.</p></article>" \
           "<article class='message'><header><span class='username'>Advertisement</span> <time datetime='2024-05-04'>May 4, 2024</time></header><p>Sponsored content.</p></article></div>" \
           "<div class='reply-row'><article class='message'><header><a class='username' href='/u/Fern'>Fern</a> <time datetime='2024-05-05'>May 5, 2024</time></header><p>Leave room in the jar.</p></article>" \
           "<section aria-label='Contributors'>#{[['Daisy', 187, 'Alternate recorder and steward of the signed instrumentation calibration notes for this laboratory'],
                                                 ['Clover', 188, 'Senior international instrumentation and engineering representative, fermentation division'],
                                                 ['Iris', 189, 'Custodian of the laboratory sample and certifications for the regional examination board']].map { |person| "<section>#{card.call(*person).sub('message-user', 'user-info')}</section>" }.join}</section></div></main></body></html>"
    markdown = Nokodown.to_markdown(html)
    markdown.should include("**Wren** · May 3, 2024\n\nThe starter doubled.")
    markdown.should include("Lab safety officer · [Report 87](/files/87.pdf)")

    signer = ->(name, id) { "<div class='message-user'><strong class='username'>#{name}</strong> <span>Project steward · <a href='/record/#{id}.pdf'>Signed review #{id}</a></span></div>" }
    %w[Iris Fern].each do |member|
      html = "<html><head><meta name='generator' content='XenForo'></head><body><main><div class='reply-row'>#{signer.call('Wren', 1)}" \
             "<article class='message'><header><a class='username' href='/u/Wren'>Wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
             "<p>The electrical current stayed within the specified range throughout this test. We repeated the run the next morning, when an independent " \
             "observer measured the sealed jar and signed the report. The overnight data are in the original log. Gas production had slowed.#{' The seal held overnight.' if member == 'Fern'}</p></article></div>" \
             "<div class='reply-row'><article class='message'><header><a class='username' href='/u/Fern'>Fern</a> <time datetime='2024-05-04'>May 4, 2024</time></header>" \
             "<p>Fern measured the pressure. <a href='/fern-lab.pdf'>Pressure report</a>.</p><aside><div class='user-info'><span class='username'>#{member}</span>" \
             "<dl><dd class='profile-custom-field profile-time_zone'>Time zone: UTC+03:00 (Arabia Standard Time)</dd></dl></div></aside></article>" \
             "#{signer.call('Fern', 2)}</div>#{signer.call('Morgan', 3)}</main></body></html>"
      markdown = Nokodown.to_markdown(html, url: "https://example.com/threads/starter")
      markdown.should include("**Fern** · May 4, 2024\n\nFern measured the pressure. [Pressure report](https://example.com/fern-lab.pdf)."), member
      markdown.should include("[Signed review 3](https://example.com/record/3.pdf)")
    end

    html = "<html><head><meta name='generator' content='XenForo'></head><body><main><div class='reply-row'>" \
           "<article class='message'><header><a class='username' href='/u/Wren'>Wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
           "<p>The starter rose overnight. I fed it with rye flour. At dawn it had doubled in volume. The glass weighed the same. I marked the level in pencil. " \
           "The seal held overnight. The second sample was colder. It took an extra hour. I recorded the temperature. The measurements agreed. The starter was ready.</p></article></div>" \
           "<div class='reply-row'><article class='message'><header><a class='username' href='/u/Fern'>Fern</a> <time datetime='2024-05-04'>May 4, 2024</time></header>" \
           "<p>The instrument ran for twenty minutes. Here is my report. <a href='/fern-lab.pdf'>Pressure report</a>.</p><aside><div class='postprofile'><div class='username'>Fern</div>" \
           "<div class='profile-custom-field profile-time_zone'>Time zone: UTC+03:00 (Arabia Standard Time)</div></div></aside></article>" \
           "<div class='message-user'><strong class='username'>Fern</strong> </div></div><div class='message-user'><strong class='username'>Morgan</strong> </div></main></body></html>"
    Nokodown.to_markdown(html, url: "https://example.com/threads/starter").should include("[Pressure report](https://example.com/fern-lab.pdf)")
    [html.sub("<div class='postprofile'>", "<div id='profile72' class='postprofile'>"),
     html.sub("<div class='postprofile'><div class='username'>Fern</div>", "<dl class='postprofile'><dt class='username'>Fern</dt>")
         .sub("<div class='profile-custom-field profile-time_zone'>Time zone: UTC+03:00 (Arabia Standard Time)</div></div>",
              "<dd class='profile-custom-field profile-time_zone'>Time zone: UTC+03:00 (Arabia Standard Time)</dd></dl>")].each do |variant|
      Nokodown.to_markdown(variant, url: "https://example.com/threads/starter").should include("[Pressure report](https://example.com/fern-lab.pdf)")
    end
  end

  it "keeps a member card above a post that names the poster in its role" do
    [["Aster", "Wren’s lab safety officer", "", "div"], ["Wren", "Lab safety officer", "", "div"], ["Wren", "Lab safety officer", " featured", "div"],
     ["Wren", "Lab safety officer", "", "section"], ["Wren", "Lab safety officer", "", "li"], ["Wren", "Lab safety officer", "", "slot"],
     ["Wren", "Lab safety officer", "", "badge"], ["Wren", "Lab safety officer", "", "deep"],
     ["Wren", "Lab safety officer", "", "lead-badge"], ["Wren", "Lab safety officer", "", "lead-caption"],
     ["Wren", "Lab safety officer", "", "shell"], ["Wren", "Lab safety officer", "", "badged-levels"],
     ["Wren", "Lab safety officer", "", "linked-levels"], ["Wren", "Lab safety officer", "", "span-levels"],
     ["Wren", "Lab safety officer", "", "caption-levels"], ["Wren", "Lab safety officer", "", "badge-levels"],
     ["Wren", "Lab safety officer", "", "two-part-levels"], ["Wren", "Lab safety officer", "", "break-levels"],
     ["Wren", "Lab safety officer", "", "boxed-levels"], ["Wren", "Lab safety officer", "", "picture-levels"],
     ["Wren", "Lab safety officer", "", "mark-levels"], ["Wren", "Lab safety officer", "", "label-levels"]].each do |first, role, extra, tag|
      cards = [[first, role, "Safety review"], ["Moss", "Instrumentation engineer", "Instrument calibration"],
               ["Lark", "Sample custodian", "Sample manifest"], ["Juniper", "Records custodian", "Batch journal"]].each_with_index.map do |(name, title, report), index|
        name_tag = index.zero? && %w[div section].include?(tag) ? tag : "div"
        card = "<#{name_tag} class='user-info#{extra if index.zero?}'><a class='username' href='/members/#{87 + index}'>#{name}</a> <span>#{title} · <a href='/reports/#{87 + index}.pdf'>#{report}</a></span></#{name_tag}>"
        next "<section class='contributor-slot'>#{card}</section>" if tag == "slot" && index.zero?
        next "<li>#{index.zero? ? '' : '<span>Staff member</span>'}#{card}</li>" if tag == "badge"
        next "<section>#{card}<span>Staff member</span></section>" if tag == "lead-badge" && index.zero?
        next "<section><span>Lead contributor and laboratory archivist</span>#{card}</section>" if tag == "lead-caption" && index.zero?
        next "<li><section><div class='card-body'>#{card}</div></section></li>" if tag == "deep"
        next "<li><div class='card-shell'><div class='card-content'><div class='media-body'>#{card}</div></div></div></li>" if tag == "shell" && index.zero?
        next "<li><div class='media-body'>#{card}</div></li>" if tag == "shell"
        next "<li>#{card}</li>" if tag == "badged-levels" && index.zero?
        next "<li>#{'<section><span>Staff member</span>' * 3}#{card}#{'</section>' * 3}</li>" if tag == "badged-levels"
        next "<li>#{"<section><small><a href='/team'>Staff</a></small>" * 4}#{card}#{'</section>' * 4}</li>" if tag == "linked-levels" && index.zero?
        next "<li>#{"<section><small><a href='/team'><span>Staff</span></a></small>" * 4}#{card}#{'</section>' * 4}</li>" if tag == "span-levels" && index.zero?
        badge = "<span class='badge-visual'><span class='badge-inner'><span class='badge-label'>Staff</span></span></span>"
        next "<li>#{"<section><small><a href='/team'>#{badge}</a></small>" * 4}#{card}#{'</section>' * 4}</li>" if tag == "badge-levels" && index.zero?
        next "<li>#{"<section><small><a href='/team'><b>Team</b><span>Staff directory</span></a></small>" * 4}#{card}#{'</section>' * 4}</li>" if tag == "two-part-levels" && index.zero?
        next "<li>#{"<section><small><a href='/team'><b>Team</b><br><span>Staff directory</span></a></small>" * 4}#{card}#{'</section>' * 4}</li>" if tag == "break-levels" && index.zero?
        next "<li>#{"<section><small><a href='/team'><div><b>Team</b><span>Staff directory</span></div></a></small>" * 4}#{card}#{'</section>' * 4}</li>" if tag == "boxed-levels" && index.zero?
        picture = "<picture><source srcset='/icons/team.webp' type='image/webp'><img src='/icons/team.png' alt='Team badge'></picture>"
        next "<li>#{"<section><small><a href='/team'>#{picture}<span>Staff directory</span></a></small>" * 4}#{card}#{'</section>' * 4}</li>" if tag == "picture-levels" && index.zero?
        next "<li>#{"<section><small><a href='/team'><del>Former</del><span>Safety staff</span></a></small>" * 4}#{card}#{'</section>' * 4}</li>" if tag == "mark-levels" && index.zero?
        next "<li>#{"<section><small><a href='/team'><label>Team</label><span>Safety staff</span></a></small>" * 4}#{card}#{'</section>' * 4}</li>" if tag == "label-levels" && index.zero?
        next "<li>#{'<section><span>Fermentation team members listed in the laboratory directory</span>' * 4}#{card}#{'</section>' * 4}</li>" if tag == "caption-levels" && index.zero?

        %w[li picture-levels mark-levels label-levels].include?(tag) ? "<li>#{card}</li>" : card
      end
      rows = [["Wren", question], ["Fern", answer], ["Moss", answer]].map do |name, body|
        "<article class='message'><header><a class='username' href='/u/#{name}'>#{name}</a> <time datetime='2024-05-03'>May 3, 2024</time></header><p>#{body}</p></article>"
      end
      levels = %w[linked-levels span-levels caption-levels badge-levels two-part-levels break-levels boxed-levels picture-levels mark-levels label-levels]
      listed = (%w[li badge deep shell badged-levels] + levels).include?(tag)
      list = listed ? "<ul>#{cards.join}</ul>" : cards.join
      contributors = "<section class='contributors'><h3>Contributors</h3>#{list}</section>"
      markdown = thread(["<div class='reply-row'>#{contributors}#{rows[0]}</div>", *rows.drop(1).map { |row| "<div class='reply-row'>#{row}</div>" }])

      markdown.should include("**Wren** · May 3, 2024\n\n#{question}")
      markdown.should include("#{'- ' if listed && !levels.include?(tag)}[#{first}](https://example.com/members/87) #{role} · [Safety review](https://example.com/reports/87.pdf)"), tag
    end
  end

  it "keeps a post's files beside a quoted member panel" do
    sources = [
      "<div class='user-info'><a class='username' href='/u/wren'>Wren</a></div>",
      "<div class='user-info'><a class='username' href='/members/48'>Basil Cunningham</a></div><p>Reference</p>"
    ]
    sources.each do |source|
      html = "<html><head><meta name='generator' content='XenForo'></head><body><main>" \
             "<article class='message'><header><a class='username' href='/u/wren'>Wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
             "<p>The starter doubled.</p><div class='files'><p>Attachment</p><a href='/report.pdf'>Laboratory mixing log</a></div></article>" \
             "<article class='message'><header><a class='username' href='/u/fern'>Fern</a> <time datetime='2024-05-05'>May 5, 2024</time></header>" \
             "<p>Leave room in the jar.</p><blockquote><div class='sources'>#{source}" \
             "<a href='/schedule.pdf'>Original feeding schedule</a> <a href='/temperature.pdf'>Daily temperature chart</a></div></blockquote>" \
             "</article></main></body></html>"

      Nokodown.to_markdown(html).should include("[Laboratory mixing log](/report.pdf)")
    end
  end

  it "keeps the member panel's line where the profile is in doubt" do
    [
      ["<a class='username' href='/?member=72'>Wren</a>", "<a class='username' href='?member=72'>Wren</a>", nil],
      ["<a class='username' href='/#wren'>Wren</a>", "<a class='username' href='#wren'>Wren</a>", nil],
      ["<span class='username'>Wren</span><span>Referred by <a href='/members/72'>Wren</a></span>",
       "<a class='username' href='/members/72'>Wren</a>", "https://example.com/threads/starter"]
    ].each do |panel, header, url|
      html = "<html><head><meta name='generator' content='XenForo'><title>Starter</title></head><body><main>" \
             "<article class='message'><header>#{header} <time datetime='2024-05-03'>May 3, 2024</time></header><p>#{question}</p>" \
             "<div>Guest contributor</div><div class='user-info'>#{panel}</div></article>" \
             "<article class='message'><header><a class='username' href='/u/fern'>Fern</a> <time datetime='2024-05-05'>May 5, 2024</time></header>" \
             "<p>#{answer}</p></article></main></body></html>"
      markdown = url ? Nokodown.to_markdown(html, url: url) : Nokodown.to_markdown(html)

      markdown.should include("Guest contributor\n\n**Wren**\n\n**Fern** · May 5, 2024")
    end
  end

  it "keeps the member panel's line that names another member of the same name" do
    [
      ["<div class='user-info'><span class='username' data-user-id='41'>Wren</span><a href='/members/41'>41</a></div>",
       "<span class='username' data-user-id='90'>Wren</span>"],
      ["<div class='user-info' id='uploader'><span class='username'>Wren</span></div>" \
       "<div class='postbody'><h3 aria-describedby='uploader'><a href='/report.pdf'>Uploaded by the member at left</a></h3></div>",
       "<a class='username' href='/members/wren'>Wren</a>"],
      ["<div class='user-info'>Contributed by <span class='username'>Wren</span><a rel='author' href='/members/92'>View profile</a></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'><span class='username'>Wren</span><a href='/members/41' aria-label='View account 41'>✦</a></div>",
       "<a class='username' href='/members/90'>Wren</a>"],
      ["<div class='user-info'><span class='username'><a href='/members/41'>404</a></span></div>",
       "<a class='username' href='/members/90'>404</a>"],
      ["<div class='user-info'>Contributed by <span class='username' data-user-id='92'>Wren</span> · " \
       "Referred by <a href='/members/72' data-user-id='72'>@Wren</a></div>",
       "<span class='username' data-user-id='72'>Wren</span>"],
      ["<div class='user-info' data-user-id='92'>Contributed by <span class='username'>Wren</span> · " \
       "Referred by <a href='/members/72' data-user-id='72'>@Wren</a></div>",
       "<span class='username' data-user-id='72'>Wren</span>"],
      ["<div class='user-info'>Contributed by <span class='username'>Wren</span><a rel='AUTHOR' href='/members/92'>Biographie</a></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'><span class='contact-panel'><a class='username' href='/members/41'>Wren</a></span></div>",
       "<a class='username' href='/members/90'>Wren</a>"],
      ["<div class='user-info'><span class='username'>Wren</span><a href='/members/41'>Profile/Account</a></div>",
       "<a class='username' href='/members/90'>Wren</a>"],
      ["<div class='user-info'><span class='username'>Wren</span><a href='/teams/blue/Profile/Account'>Profile/Account</a></div>",
       "<a class='username' href='/members/90'>Wren</a>"],
      ["<div class='user-info'>Contributed by <span class='username'>Wren</span><span class='contact-details'><a rel='author' href='/members/92'>View profile</a></span></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Contributed by <span class='username'>Wren</span><a rel='author' href='mailto:wren@workshop.example'>Write</a></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><a class='postlink' href='/members/92'>View profile</a></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><a class='postlink' href='/members/92/profile'>profile</a></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><a class='postlink' href='mailto:wren.senior@example.org'>View profile</a></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><a itemprop='email' href='mailto:wren.senior@example.com'>Email Wren</a></div>",
       "<a class='username' href='mailto:wren.junior@example.com'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><a itemprop='email' href='mailto:wren.senior@example.com'>Email Wren</a>" \
       "<a href='mailto:wren-lab@example.com'>Email laboratory</a></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><span class='profile-contact'>" \
       "<a itemprop='email' href='mailto:wren.senior@example.com'>Email Wren</a></span></div>",
       "<a class='username' href='mailto:wren.junior@example.com'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><a class='postlink-local' href='https://example.com/members/92/profile'>profile</a></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><a class='postlink' href='https://profiles.example.net/archive/members/92'>https://example.com/ View profile ... members/92</a></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><a class='postlink' href='https://www.example.com.au/archive/members/92'>www.example.com/ View profile ... members/92</a></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><span class='contact-details'><a itemprop='email' href='mailto:wren.senior@example.com'>Email Wren</a>" \
       "<a href='mailto:wren.junior@example.com'>Email laboratory</a></span></div>",
       "<a class='username' href='mailto:wren.junior@example.com'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><small>Referred by <a href='mailto:Wren@example.org?subject=Wren'>Wren</a></small></div>",
       "<span class='username'>Wren</span>"],
      ["<div class='user-info'>Co-author <span class='username'>wren@example.org</span><small>Referred by " \
       "<a href='mailto:senior-wren@example.org?subject=Starter'>wren@example.org</a></small></div>",
       "<span class='username'>wren@example.org</span>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><small class='profile-custom-field'>" \
       "<a class='postlink-local' href='https://example.com/members/92/profile'>View profile</a></small></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><small class='profile-custom-field'>Referred by " \
       "<a class='postlink' href='/members/92'>Wren</a></small></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><a class='postlink' href='https://lab.example/u/members/92/profile'>http://lab.example/u ... profile</a></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>art</span><small>Referred by " \
       "<a href='mailto:office@portrait.art?subject=Introduction'>art</a></small></div>",
       "<span class='username'>art</span>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><a class='postlink' href='https://www.forum.org.au/people/92/profile'>www.forum.org ... profile</a></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><small class='profile-custom-field'>" \
       "<a class='postlink' href='https://example.com/members/92/viewProfile'>Profile</a></small></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><small class='profile-custom-field'>" \
       "<a class='postlink' href='https://lab.example/u/members/92/profile'>http://lab.example/u ... profile</a></small></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><small class='profile-custom-field'>" \
       "<a class='postlink' href='https://www.forum.org.au/people/92/profile'>www.forum.org ... profile</a></small></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>wren@example.org</span><small class='profile-custom-field'>Referred by " \
       "<a href='mailto:senior-wren@example.org?subject=Starter'>wren@example.org</a></small></div>",
       "<span class='username'>wren@example.org</span>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><a class='postlink' href='https://www.international-fermentation-labs.org.au/people/92/profile'>" \
       "www.international-fermentation-labs.org ... profile</a></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><a class='postlink' href='https://www.international-fermentation-labs.org.au/people/92/my-profile'>" \
       "www.international-fermentation-labs.org ... my-profile</a></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><small class='profile-custom-field profile-contact'>Referred by " \
       "<a class='postlink' href='https://example.com/members/SeniorWren'>Wren</a></small></div>",
       "<span class='username'>Wren</span>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><small class='profile-custom-field'>" \
       "<a class='postlink' href='https://directory.example/lookup/member-calibration-registry/p/92?tab=about'>https://directory.example/people ... View profile /p/92?tab=about</a></small></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><small class='profile-custom-field'>" \
       "<a class='postlink' href='https://directory.example/members/92/profile'>profile</a></small></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><small class='profile-custom-field'>" \
       "<a class='postlink' href='https://directory.example.org/research/fermentation/contributors/92/wren.html'>https://directory.example.org/research/ ... View profile.html</a></small></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><small class='profile-custom-field'>" \
       "<a class='postlink' href='https://www.international-directory.org.uk/directory/membership/92/my-profile'>https://www.international-directory.net ... my-profile</a></small></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span>" \
       "<a class='postlink' href='https://directory.example.org/research/fermentation/contributors/92/my-profile'>https://directory.example.org/people ... my-profile</a></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><small class='profile-contact'>" \
       "<a class='postlink' href='/members/92'>View forum profile</a></small></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><small class='profile-contact'>" \
       "<a class='postlink' href='https://example.com/members/92'>View forum profile</a></small></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><small class='profile-custom-field'>" \
       "<a class='postlink' href='https://members.international-research-institute.org/directory/92/verification'>https://members.example.org/people/92 ... View profile</a></small></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><small class='profile-custom-field'>" \
       "<a class='postlink-local' href='https://example.com/members/92/profile'>profile</a></small></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><small class='profile-actions'>" \
       "<!-- m --><a class='postlink' href='https://lab.example/my-profile'>https://lab.example/my-profile</a><!-- m -->" \
       "<a href='/members/92'>View forum profile</a>" \
       "<!-- m --><a class='postlink' href='https://lab.example/my-account'>https://lab.example/my-account</a><!-- m --></small></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><small class='profile-contact'>" \
       "<a href='/members/92'><span class='contact-icon'></span>View forum profile</a></small></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><small class='profile-contact'>" \
       "<!-- m --><a class='postlink' href='/members/92'>View forum profile</a><!-- m --></small></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><small class='profile-contact'>" \
       "<a class='postlink' href='https://example.com/members/92' aria-label='View forum profile'><span class='contact-icon'>◉</span></a></small></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><dl><dd>" \
       "<!-- m --><a class='postlink' href='https://lab.example/one'>https://lab.example/one</a><!-- m -->" \
       "<!-- m --><a class='postlink' href='/members/92'>View forum profile</a><!-- m -->" \
       "<!-- m --><a class='postlink' href='https://lab.example/two'>https://lab.example/two</a><!-- m --></dd></dl></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><dl><dd class='profile-custom-field profile-coauthor'><small><span>" \
       "<!-- m --><a class='postlink' href='/members/92'>View forum profile</a><!-- m --></span></small></dd></dl></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><small class='profile-contact'>" \
       "<a href='#member-92' class='postlink' aria-label='View forum profile'><svg aria-hidden='true' viewBox='0 0 8 8'><circle cx='4' cy='4' r='2'/></svg></a></small></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren.Baker</span><small>Member directory: " \
       "<a class='postlink' href='https://directory.example/users/92/@Wren.Baker'>Wren.Baker</a></small></div>",
       "<a class='username' href='https://example.com/members/72'>Wren.Baker</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren.Baker</span><small class='profile-actions'>Member directory: " \
       "<span class='profile-custom-field profile-coauthor'><a class='postlink' href='https://directory.example/users/92/@Wren.Baker'>Wren.Baker</a></span></small></div>",
       "<a class='username' href='https://example.com/members/72'>Wren.Baker</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><small class='profile-actions'>Member directory: " \
       "<!-- l --><a class='postlink-local' href='https://example.com/Wren'>Wren</a><!-- l --></small></div>",
       "<a class='username' href='https://example.com/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><dl><dt>Member directory</dt><dd class='coauthor-directory'>Member directory: " \
       "<!-- l --><a class='postlink-local' href='https://example.com/Wren'>Wren</a><!-- l --></dd></dl></div>",
       "<a class='username' href='https://example.com/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>A.J.</span><small class='profile-actions'>Member directory: " \
       "<a class='postlink-local' href='https://directory.example/directory/92/A.J.'>A.J.</a></small></div>",
       "<a class='username' href='https://example.com/members/72'>A.J.</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><dl><dd><!-- m --><a class='postlink' href='/members/92'>Profile: Wren</a><!-- m --></dd></dl></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><dl><dd class='profile-directory'><!-- m --><a class='postlink' href='/members/92'>Profile</a><!-- m --></dd></dl></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><dl><dd class='profile-coauthor-directory'>Member directory: " \
       "<!-- l --><a class='postlink-local' href='https://example.com/Wren'>Wren</a><!-- l --></dd></dl></div>",
       "<a class='username' href='https://example.com/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><dl><dd class='profile-credit-field'>" \
       "<!-- m --><a class='postlink' href='https://example.com/memberlist.php?mode=viewprofile&amp;u=92'>profile</a><!-- m --></dd></dl></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><dl><dd class='profile-custom-field'>" \
       "<!-- m --><a class='postlink' href='/people/Wren.Baker/biography'>Wren</a><!-- m --></dd></dl></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><dl><dd class='profile-coauthor-field'>" \
       "<!-- m --><a class='postlink' href='/members/92'>Profile ... Wren</a><!-- m --></dd></dl></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>A.J.</span><dl><dd class='profile-custom-field profile-coauthor'>" \
       "<!-- l --><a class='postlink-local' href='https://directory.example/A.J.'>A.J.</a><!-- l --></dd></dl></div>",
       "<a class='username' href='https://example.com/members/72'>A.J.</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren.Baker</span><small class='member-directory'>Staff directory: " \
       "<a class='postlink-local' href='https://example.com/people/Wren.Baker'>Wren.Baker</a></small></div>",
       "<a class='username' href='/members/72'>Wren.Baker</a>"],
      ["<div class='user-info'>Co-author <span class='username'>gallery/profile/wren</span><small class='profile-custom-field'>" \
       "<a class='postlink' href='https://directory.example/people/92/gallery/profile/wren'>gallery/profile/wren</a></small></div>",
       "<a class='username' href='/members/72'>gallery/profile/wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren.Baker</span><dl><dd class='profile-custom-field profile-coauthor'>" \
       "<a class='postlink-local' href='https://example.com/staff/Wren.Baker'>Wren.Baker</a></dd></dl></div>",
       "<a class='username' href='/members/72'>Wren.Baker</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren.Baker</span><dl><dd class='profile-custom-field profile-coauthor'>" \
       "<a class='postlink-local' href='https://example.com/Wren.Baker'>Wren.Baker</a></dd></dl></div>",
       "<a class='username' href='/members/72'>Wren.Baker</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren.Baker</span><dl><dd>" \
       "<a class='postlink-local' href='https://example.com/THREADS/Wren.Baker'>Wren.Baker</a></dd></dl></div>",
       "<a class='username' href='/members/72'>Wren.Baker</a>"],
      ["<div class='user-info'>Co-author <span class='username'>profile/Wren.Baker</span><dl><dd class='profile-custom-field profile-coauthor'>" \
       "<a class='postlink' href='https://people.example.net/staff/profile/Wren.Baker'>profile/Wren.Baker</a></dd></dl></div>",
       "<a class='username' href='/members/72'>profile/Wren.Baker</a>"],
      ["<div class='user-info'>Co-author <span class='username'>team/profile/wren</span><dl><dd class='profile-custom-field profile-directory'>" \
       "<a class='postlink' href='https://example.com/people/team/profile/wren'>team/profile/wren</a></dd></dl></div>",
       "<a class='username' href='/members/72'>team/profile/wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>profile/Wren.Baker</span><dl><dd class='profile-custom-field profile-coauthor'>" \
       "<a class='postlink' href='/staff/profile/Wren.Baker'>profile/Wren.Baker</a></dd></dl></div>",
       "<a class='username' href='/members/72'>profile/Wren.Baker</a>"],
      ["<div class='user-info'>Co-author <span class='username'>profile/Wren.Baker</span><dl><dd class='profile-custom-field profile-coauthor'>" \
       "<a class='postlink-profile' href='https://directory.example.net/staff/profile/Wren.Baker'>profile/Wren.Baker</a></dd></dl></div>",
       "<a class='username' href='/members/72'>profile/Wren.Baker</a>"],
      ["<dl id='postprofile' aria-label='Co-author' itemprop='author'><dt>Co-author <span class='username'>Wren.Baker</span></dt><dd class='coauthor-directory'>" \
       "<a class='postlink-local' href='https://directory.example.net/staff/profile/Wren.Baker'>Wren.Baker</a></dd></dl>",
       "<a class='username' href='/members/72'>Wren.Baker</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><small class='profile-contact'>" \
       "<a href='#member-92' class='dropdown-trigger' rel='author'><img src='/i/user.png' alt=''></a></small></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<div class='user-info'>Co-author <span class='username'>Wren</span><small class='profile-contact'>" \
       "<a class='postlink' href='#'>View forum profile</a></small></div>",
       "<a class='username' href='/members/72'>Wren</a>"],
      ["<dl id='user-info' aria-label='Co-author'><dt>Co-author <span class='username'>Wren</span></dt><dd><div class='dropdown'>" \
       "<button type='button' class='dropdown-toggle'>Contributor actions</button><ul class='dropdown-menu dropdown-contents'><li>" \
       "<a class='dropdown-item' href='/members/92'><span class='person-icon'>View forum profile</span></a></li></ul></div></dd></dl>",
       "<a class='username' href='/members/72'>Wren</a>"]
    ].each do |panel, header|
      markdown = thread([
        "<article class='message'>#{panel}<header>#{header} <time datetime='2024-05-03'>May 3, 2024</time></header><p>#{question}</p></article>",
        post("basil", "<time datetime='2024-05-05T09:10:00Z'>May 5, 2024</time>", answer)
      ])

      name = header[/>([^<]+)</, 1]
      markdown.scan(/\*\*#{Regexp.escape(name)}\*\*/).size.should eq(2), panel
      markdown.should include("**#{name}** · May 3, 2024\n\n#{question}")
    end

    %w[postlink postlink-local].product(["/staff/profile/Wren.Baker", "https://directory.example.net/staff/profile/Wren.Baker"]).each do |klass, href|
      markdown = thread([
        "<article class='message'><div class='user-info'>Co-author <span class='username'>profile/Wren.Baker</span><dl><dd class='profile-custom-field profile-coauthor'>" \
        "<a class='#{klass}' href='#{href}'>profile/Wren.Baker</a></dd></dl></div>" \
        "<header><a class='username' href='/members/72'>profile/Wren.Baker</a> <time datetime='2024-05-03'>May 3, 2024</time></header><p>#{question}</p></article>",
        post("basil", "<time datetime='2024-05-05T09:10:00Z'>May 5, 2024</time>", answer)
      ], url: nil)
      markdown.scan(%r{\*\*profile/Wren\.Baker\*\*}).size.should eq(2), "#{klass} #{href}"
    end
  end

  it "keeps the member panel's line that links to the profile" do
    markdown = thread([
      "<article class='message'><a class='member-card' href='/members/101'><div class='message-user'><span class='username'>wren</span></div></a>" \
      "<header><a class='username' href='/members/wren'>wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header><p>#{question}</p></article>",
      post("basil", "<time datetime='2024-05-05T09:10:00Z'>May 5, 2024</time>", answer)
    ])

    markdown.should include("[**wren**](https://example.com/members/101)")
    markdown.should include("**wren** · May 3, 2024\n\n#{question}")
  end

  it "keeps the member panel's line where the post's line is not shown" do
    layouts = [
      lambda do |name, day, body|
        user = "<a class='username' href='/members/#{name}'>#{name}</a>"
        "<table class='tborder'><tr><td><div class='message-user'>#{user}</div></td></tr>" \
          "<tr><td><header>#{user} <time datetime='2024-05-0#{day}'>May #{day}, 2024</time></header></td></tr><tr><td><p>#{body}</p></td></tr></table>"
      end,
      lambda do |name, day, body|
        user = "<a class='username' href='/members/#{name}'>#{name}</a>"
        "<article class='message'><dl><dd><div class='message-user'>#{user}</div></dd>" \
          "<header>#{user} <time datetime='2024-05-0#{day}'>May #{day}, 2024</time></header><dd><p>#{body}</p></dd></dl></article>"
      end
    ]
    layouts.each do |layout|
      markdown = thread([layout.call("wren", 3, question), layout.call("basil", 5, answer)])

      markdown.should match(/\*\*wren\*\*.*\n\n(- )?#{Regexp.escape(question)}|\*\*wren\*\*; #{Regexp.escape(question)}/)
      markdown.should match(/\*\*basil\*\*.*\n\n(- )?#{Regexp.escape(answer)}|\*\*basil\*\*; #{Regexp.escape(answer)}/)
    end
  end

  it "keeps the member panel's line in a table" do
    row = lambda do |name, day, body, extra|
      user = "<a class='username' href='/members/#{name}'>#{name}</a>"
      "<tr><td>#{extra}<div class='message-user'>#{user}</div></td>" \
        "<td><header>#{user} <time datetime='2024-05-0#{day}'>May #{day}, 2024</time></header><p>#{body}</p></td></tr>"
    end
    {
      ["<table><caption><a href='/archives/friday'>Friday fermentation log</a></caption>", ""] => "[Friday fermentation log](https://example.com/archives/friday)",
      ["<table role='presentation'>", "<iframe src='https://www.youtube.com/embed/abcd1234567' title='Starter demonstration'></iframe>"] =>
        "[Starter demonstration](https://www.youtube.com/watch?v=abcd1234567)",
      ["<table role='presentation'>", "<math alttext='2^3'></math>"] => "$2^3$"
    }.each do |(open, extra), shown|
      markdown = thread(["#{open}#{row.call('wren', 3, question, extra)}#{row.call('basil', 5, answer, '')}</table>"],
                        head: '<meta name="generator" content="vBulletin">')

      markdown.should include(shown)
      markdown.should include(question)
      markdown.should include(answer)
    end

    user = "<a class='username' href='/members/wren'>wren</a>"
    head = "<header>#{user} <time datetime='2024-05-03'>May 3, 2024</time></header><p>#{question}</p>"
    basil = "<header><a class='username' href='/members/basil'>basil</a> <time datetime='2024-05-05'>May 5, 2024</time></header><p>#{answer}</p>"
    caption = "<caption><a href='/archives/friday'>Friday fermentation log</a></caption>"
    {
      "<table>#{caption}<tr><td><div class='desktop message-user'>#{user}</div><div class='mobile message-user'>#{user}</div></td>" \
      "<td>#{head}</td></tr><tr><td></td><td>#{basil}</td></tr></table>" => "[Friday fermentation log](https://example.com/archives/friday)",
      "<table>#{caption}<tr><td><table role='presentation'><tr><td><div class='message-user'>#{user}</div></td></tr></table></td>" \
      "<td>#{head}</td></tr><tr><td></td><td>#{basil}</td></tr></table>" => "[Friday fermentation log](https://example.com/archives/friday)",
      "<table><tr><td><div class='message-user'>#{user}</div></td><td>#{head}</td><td>Starter</td></tr>" \
      "<tr><td><div class='message-user'><a class='username' href='/members/basil'>basil</a></div></td><td>#{basil}</td><td>Starter</td></tr>" \
      "<tr><td>Attachment</td><td><iframe src='https://www.youtube.com/embed/abcd1234567' title='Starter demonstration'></iframe></td><td></td></tr>" \
      "<tr><td>Bake</td><td>Cover the loaf.</td><td></td></tr></table>" => "[Starter demonstration](https://www.youtube.com/watch?v=abcd1234567)"
    }.each do |table, shown|
      markdown = thread([table], head: '<meta name="generator" content="vBulletin">')

      markdown.should include(shown)
      markdown.should include(question)
      markdown.should include(answer)
    end
  end

  it "keeps the poster's name where the post's line has no place" do
    posts = [["wren", 3, question], ["basil", 5, answer]].map do |name, day, body|
      user = "<a class='username' href='/members/#{name}'>#{name}</a>"
      time = "<time datetime='2024-05-0#{day}'>May #{day}, 2024</time>"
      "<article class='message'><div class='message-cell message-cell--user'><div class='message-user'>#{user}</div><div>#{time}</div></div>" \
        "<div class='message-cell message-cell--main'><header>#{user} #{time}</header>" \
        "#{"<div class='share-buttons'>Share this post with other bakers</div>" if name == 'wren'}<p>#{body}</p></div></article>"
    end
    markdown = thread(posts)

    markdown.should match(/\*\*wren\*\*.*\n\n(May 3, 2024\n\n)?#{Regexp.escape(question)}/)
    markdown.should include("**basil** · May 5, 2024\n\n#{answer}")
  end

  it "shows a full date where the page shows a relative one" do
    markdown = thread([
      post("wren", "<time datetime='2024-04-02T05:03:15Z'><span>April 2, 2024</span><span>1 yr</span></time>", question),
      post("basil", "<time datetime='2024-04-02T07:41:00Z'>10 hours ago</time>", answer)
    ])

    markdown.should include("**wren** · April 2, 2024\n\n")
    markdown.should include("**basil** · 2024-04-02\n\n")
  end

  it "shows a relative date as the page does when it has no other" do
    markdown = thread([
      post("wren", "<time>Yesterday at 10:40</time>", question),
      post("basil", "<time>Today at 09:30</time>", answer)
    ])

    markdown.should include("**wren** · Yesterday at 10:40\n\n#{question}")
    markdown.should include("**basil** · Today at 09:30\n\n#{answer}")
  end

  it "drops a copy of the date shown above the body" do
    time = "<time datetime='2024-05-03T08:45:00Z'>May 3, 2024</time>"
    copy = "<div class='meta'><span class='date'>#{time}</span></div>"
    markdown = thread([post("wren", time, copy + question), post("basil", time.sub("08:45", "09:10"), answer)])

    markdown.scan("May 3, 2024").size.should == 2
  end

  it "keeps a date that is the body's text: a reply that is a date, a date after the text, a quoted date" do
    entry = lambda do |name, at, body|
      "<div class='post'><div class='post-head'><a class='username' href='/u/#{name}'>#{name}</a> " \
        "<time datetime='2024-05-03T#{at}:00Z'>May 3, 2024</time></div><div class='post-body'>#{body}</div></div>"
    end
    date = ->(at) { "<span><time datetime='2024-05-03T#{at}:00Z'>May 3, 2024</time></span>" }
    markdown = thread([
      entry.call("wren", "08:45", "<p>#{question}</p><p>#{date.call('08:45')}</p>"),
      entry.call("carol", "09:10", "<p>#{date.call('09:10')}</p>"),
      entry.call("basil", "09:10", "<blockquote><p>Booked for #{date.call('09:10')}</p></blockquote><p>#{answer}</p>")
    ])

    markdown.should include("#{question}\n\nMay 3, 2024")
    markdown.should include("**carol** · May 3, 2024\n\nMay 3, 2024")
    markdown.should include("> Booked for May 3, 2024")
  end

  it "keeps a quoted author's date in an element of phpBB's field class" do
    ["<small class='profile-custom-field'><time datetime='2024-05-02'>May 2, 2024</time></small>",
     "<span class='post-date profile-custom-field'>May 2, 2024</span>",
     "<span class='profile-custom-field' id='post-date-27'>May 2, 2024</span>",
     "<span class='profile-custom-field profile-post-date'>May 2, 2024</span>",
     "<span class='profile-custom-field profile-post_date' itemprop='datePublished'>May 2, 2024</span>",
     "<span class='profile-custom-field profile-post_date'>May 2, 2024</span>",
     "<span class='contact-icon quoted-date' itemprop='datePublished'>May 2, 2024</span>"].each do |date|
      quote = "<blockquote><div id='user-info' aria-label='Original author'><span class='username'>Basil</span>#{date}</div><p>#{answer}</p></blockquote>"
      markdown = thread([
        "<article class='message'><header><a class='username' href='/u/wren'>Wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
          "<p>#{question}</p>#{quote}</article>",
        post("fern", "<time datetime='2024-05-05T09:10:00Z'>May 5, 2024</time>", answer)
      ])

      markdown.should include("**Wren** · May 3, 2024")
      markdown.should include("> **Basil** · May 2, 2024")
    end

    ["<div id='user-info' aria-label='Review author'><a class='username' href='/members/73'>Wren Baker</a>" \
       "<span class='profile-custom-field profile-review_date'>Signed review, April 27, 2024</span></div>",
     "<div id='user-info' class='postprofile' aria-label='Review author'><a class='username' href='/members/73'>Wren Baker</a>" \
       "<div class='profile-custom-field profile-review_date'>Signed review, April 27, 2024</div></div>",
     "<div id='profile73' class='postprofile' aria-label='Review author'><div><a class='username' href='/members/73'>Wren Baker</a></div>" \
       "<div class='profile-custom-field profile-review_date'>Signed review, April 27, 2024</div></div>",
     "<section><div id='profile73' class='postprofile' aria-label='Review author'><div><a class='username' href='/members/73'>Wren Baker</a></div>" \
       "<div class='profile-custom-field profile-review_date'>Signed review, April 27, 2024</div></div>" \
       "<div class='postbody'><p>The second sample remained stable.</p></div></section>",
     "<dl id='user-info' aria-label='Review author'><dt><a class='username' href='/members/73'>Wren Baker</a></dt>" \
       "<dd class='profile-custom-field profile-review_date'>Signed review, April 27, 2024</dd></dl>"].each do |panel|
      markdown = thread([
        "<article class='message'>#{panel}" \
          "<header><a class='username' href='/members/72'>Wren Baker</a> <time datetime='2024-05-03'>May 3, 2024</time></header><p>#{question}</p></article>",
        post("fern", "<time datetime='2024-05-05T09:10:00Z'>May 5, 2024</time>", answer)
      ])
      markdown.should include("**Wren Baker** · Signed review, April 27, 2024"), panel
      markdown.should include("**Wren Baker** · May 3, 2024")
    end
  end

  it "keeps the subject of each post when the header goes" do
    posts = [["wren", "Is it ruined?", question], ["basil", "Feed it twice at room temperature for two days", answer]].map do |name, subject, body|
      "<div class='post'><div class='post-head'><div class='post-info'><h2>#{subject}</h2><a class='username' href='/u/#{name}'>#{name}</a></div>" \
        "<div class='post-date'><time datetime='2024-05-03T08:45:00Z'>May 3, 2024</time></div></div><div class='post-body'><p>#{body}</p></div></div>"
    end
    markdown = thread(posts)

    markdown.should include("## Is it ruined?\n\n**wren** · May 3, 2024\n\n#{question}")
    markdown.should include("## Feed it twice at room temperature for two days\n\n**basil** · May 3, 2024\n\n#{answer}")
    markdown.should_not include("/u/")
  end

  it "keeps a heading quoted in the header when the header goes" do
    markdown = thread([
      "<article class='message'><header><div role='blockquote'><h3><a href='/posts/14'>Original calibration failed</a></h3></div>" \
      "<a class='username' href='/u/wren'>wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header><p>#{question}</p></article>",
      "<article class='message'><header><a class='username' href='/u/basil'>basil</a> <time datetime='2024-05-05'>May 5, 2024</time></header><p>#{answer}</p></article>"
    ])

    markdown.should include("[Original calibration failed](https://example.com/posts/14)")
    markdown.should include("**wren** · May 3, 2024\n\n#{question}")
  end

  it "writes a line for an opening post outside the list of replies" do
    entry = lambda do |kind, name, body|
      "<article class='#{kind}'><header>Posted by <span class='author'><a href='/u/#{name}'>#{name}</a></span> " \
        "<time datetime='2024-05-03T08:45:00Z'>May 3, 2024</time></header><div class='content'><p>#{body}</p></div></article>"
    end
    replies = [entry.call("reply", "basil", answer), entry.call("reply", "sage", "Feed it twice a day for three days and it will smell sweet.")]
    markdown = thread([entry.call("topic", "wren", question), "<section class='replies'>#{replies.join}</section>"])

    markdown.should include("**wren** · May 3, 2024\n\n#{question}")
    markdown.should include("**basil** · May 3, 2024\n\n#{answer}")
  end

  it "keeps the line when the header is removed as an aside" do
    posts = [["wren", question], ["basil", answer]].map do |name, body|
      "<article class='entry'><aside class='entry-header'><h3><a class='username' href='/u/#{name}'>#{name}</a></h3> " \
        "<span>Members</span> <time datetime='2024-05-03T08:45:00Z'>May 3, 2024</time></aside>" \
        "<div class='entry-content'><p>#{body}</p></div></article>"
    end
    markdown = thread(posts)

    markdown.should include("**wren** · May 3, 2024\n\n#{question}")
    markdown.should include("**basil** · May 3, 2024\n\n#{answer}")
  end

  it "takes the post's author, not the author of a post it quotes" do
    quote = "<blockquote><a class='username' href='/members/wren'>wren</a> said: " \
            "<time datetime='2024-05-03T08:45:00Z'>May 3, 2024</time> Is it ruined?</blockquote>"
    markdown = thread([
      post("wren", "<time datetime='2024-05-03T08:45:00Z'>May 3, 2024</time>", question),
      post("basil", "<time datetime='2024-05-03T09:10:00Z'>May 3, 2024</time>", quote + answer)
    ])

    markdown.should include("**basil** · May 3, 2024\n\n> [wren](https://example.com/members/wren) said:")
  end

  it "keeps a one-word reply after the line, not the footer" do
    markdown = thread([
      post("wren", "<time datetime='2024-05-03T08:45:00Z'>May 3, 2024</time>", question),
      post("basil", "<time datetime='2024-05-03T09:10:00Z'>May 3, 2024</time>", "Agreed.")
    ])

    markdown.should include("**basil** · May 3, 2024\n\nAgreed.")
  end

  it "keeps a short reply without a body class after the line, not its signature" do
    posts = [["wren", question], ["basil", "Agreed."]].map do |name, body|
      "<div class='post'><div class='post-head'><a class='username' href='/u/#{name}'>#{name}</a> " \
        "<time datetime='2024-05-03T08:45:00Z'>May 3, 2024</time></div><div>#{body}</div>" \
        "<div class='signature'>Baking rye and spelt loaves since 1998, mostly by hand.</div></div>"
    end
    markdown = thread(posts)

    markdown.should include("**basil** · May 3, 2024\n\nAgreed.")
  end

  it "takes a body that has a signature for the body, not for the signature" do
    posts = [["wren", question], ["basil", answer]].map do |name, body|
      "<div class='post'><div class='post-head'><a class='username' href='/u/#{name}'>#{name}</a> " \
        "<time datetime='2024-05-03T08:45:00Z'>May 3, 2024</time></div><div class='post-text has-signature'><p>#{body}</p></div>" \
        "<div class='signature'>Baking rye and spelt loaves since 1998, mostly by hand.</div></div>"
    end
    markdown = thread(posts)

    markdown.should include("**wren** · May 3, 2024\n\n#{question}")
    markdown.should include("**basil** · May 3, 2024\n\n#{answer}")
  end

  it "dates a post by its own date, not the member's join date" do
    posts = [["wren", question], ["basil", answer]].map do |name, body|
      "<div class='post'><div class='post-user'><a class='username' href='/u/#{name}'>#{name}</a> " \
        "<span>Joined <time datetime='2016-01-04'>Jan 4, 2016</time></span></div>" \
        "<div class='post-main'><div class='post-date'><time datetime='2024-05-03T08:45:00Z'>May 3, 2024</time></div>" \
        "<div class='post-text'>#{body}</div></div></div>"
    end
    markdown = thread(posts)

    markdown.should include("**wren** · May 3, 2024\n\n#{question}")
    markdown.should include("**basil** · May 3, 2024\n\n#{answer}")
  end

  it "reads a date wrapped in another one from the inner date" do
    time = "<time class='date' title='Reply: 1'><time datetime='2024-07-03T15:30:35Z'>07/03/24 03:30 PM</time></time>"
    markdown = thread([post("wren", time, question), post("basil", time.sub("15:30", "16:10"), answer)])

    markdown.should include("**wren** · 2024-07-03\n\n#{question}")
  end

  it "drops an ad slot posted by an ad label, with no line for it" do
    time = "<time datetime='2024-05-03T08:45:00Z'>May 3, 2024</time>"
    ad = "<p>Shop this season's best sourdough starter kits at our partner store.</p>"
    markdown = thread([post("wren", time, question), post("Advertisement", time, ad), post("basil", time, answer)])

    markdown.should include("**basil** · May 3, 2024\n\n#{answer}")
    markdown.should_not include("starter kits")
    markdown.should_not match(/^\s*· /)
  end

  it "keeps the posts of a member named Ad" do
    time = "<time datetime='2024-05-03T08:45:00Z'>May 3, 2024</time>"
    markdown = thread([post("wren", time, question), post("Ad", time, answer)])

    markdown.should include("**wren** · May 3, 2024\n\n#{question}")
    markdown.should include(answer)
  end

  it "writes no line for a name the cleanup would remove" do
    time = "<time datetime='2024-05-03T08:45:00Z'>May 3, 2024</time>"
    markdown = thread([post("wren", time, question), post("Loading", time, answer)])

    markdown.should include("**wren** · May 3, 2024\n\n#{question}")
    markdown.should_not match(/^\s*· /)
  end

  it "finds the posts among many dated siblings in linear time" do
    posts = Array.new(2_000) do |index|
      "<div class='post-#{index} post'><div class='post-head'><a class='username' href='/u/#{index}'>member#{index}</a> " \
        "<time datetime='2024-05-03T08:45:00Z'>May 3, 2024</time></div><div class='post-body'><p>#{answer}</p></div></div>"
    end
    body = Nokolexbor::HTML("<html><body><div class='posts'>#{posts.join}</div></body></html>").at_css("body")
    Nokodown::Dom.assign_keys(body)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    described_class.new(body).call
    (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).should < 1
  end

  it "leaves answers signed below their body alone" do
    answers = [question, answer].map.with_index do |body, index|
      "<div class='answer'><div class='post-text'><p>#{body}</p></div>" \
        "<div class='signature'>answered <time datetime='2024-05-0#{index + 3}T08:45:00Z'>May #{index + 3}, 2024</time> " \
        "<a class='username' href='/users/#{index}'>user#{index}</a></div></div>"
    end
    markdown = thread(answers, head: '<script type="application/ld+json">{"@type": "QAPage"}</script>')

    markdown.should include(question)
    markdown.should_not include("**user")
  end

  it "leaves articles alone" do
    html = "<html><head><title>Harbor bridge reopens</title></head><body><article><h1>Harbor bridge reopens</h1>" \
           "<div class='byline'><a class='author' href='/staff/mara'>Mara Lindqvist</a> " \
           "<time datetime='2024-05-03T08:45:00Z'>May 3, 2024</time></div><p>#{question}</p><p>#{answer}</p></article></body></html>"

    Nokodown.to_markdown(html).should_not include("**Mara Lindqvist**")
  end

  it "keeps what a theme's panel of phpBB's shapes shows outside phpBB's post box" do
    later = "<article class='message'><header><a class='username' href='/u/fern'>Fern</a> <time datetime='2024-05-05'>May 5, 2024</time></header>" \
            "<p>Leave some room in the jar for the next feeding.</p></article>"
    signed = "<article class='message'><header><a class='username' href='/members/72'>Wren Baker</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
             "<div class='message-content'><p>The starter doubled after the second feeding.</p><h4>Signed peer review</h4><div class='inner'>" \
             "<dl id='profile73' class='postprofile' aria-label='Review author'><dt><a class='username' href='/members/73'>Wren Baker</a></dt>" \
             "<dd class='profile-custom-field profile-review_date' aria-label='Date the review was signed'>Signed review, April 27, 2024</dd></dl>" \
             "<div class='postbody'><p>The reviewer explains how the jar was weighed and records the second feeding.</p></div></div>" \
             "<p>The new flour was drier, and it took an extra spoonful of water before the dough came together.</p>" \
             "<p><a href='/signed-review.pdf'>The signed review (PDF)</a>.</p></div></article>"
    thread([signed, later]).should include("**Wren Baker** · Signed review, April 27, 2024")

    paragraphs = "<p>The starter rose overnight. By seven in the morning it was above the elastic band, even though the kitchen had cooled down.</p>" \
                 "<p>I weighed the jar again after feeding. The new flour was drier, and it took an extra spoonful of water to mix the dough.</p>" \
                 "<p>I recorded the same measurement at noon. By then the smaller jar was nearly full, with bubbles across the top of the culture.</p>"
    visible = "<article class='message'><div class='inner'><dl class='postprofile'><dt><a class='username' href='/members/87'>W. Baker</a></dt>" \
              "<dd class='office-hours'><div class='dropdown-container dropdown-left dropdown-down visible dropdown-visible'>" \
              "<a href='#' class='dropdown-trigger' title='Contact W. Baker'><span class='sr-only'>Contact W. Baker</span></a>" \
              "<div class='dropdown' style='display:block; margin-left:-46px;'><div class='dropdown-contents contact-icons'><div>" \
              "<a href='/schedule' class='last-cell' title='Office hours 09:00–12:00 UTC'><span class='contact-icon office_time-icon' itemprop='openingHours'>" \
              "Office hours 09:00–12:00 UTC</span></a></div></div></div></div></dd></dl><div class='postbody'><header><a class='username' href='/members/87'>W. Baker</a> " \
              "<time datetime='2024-05-03'>May 3, 2024</time></header>#{paragraphs}</div></div></article>"
    thread([visible, later]).should include("**W. Baker** · Office hours 09:00–12:00 UTC")

    html = "<!doctype html><meta name='generator' content='XenForo'><main><div class='reply-row'><article class='message'><header>" \
           "<a class='username' href='/u/Wren'>Wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header><p>The starter rose overnight. I fed it with rye flour. At dawn it had doubled in volume. The glass weighed the same. " \
           "I marked the level in pencil. The seal held overnight. The second sample was colder. It took an extra hour. I recorded the temperature. " \
           "The measurements agreed. The starter was ready.</p></article></div>" \
           "<div class='reply-row'><article class='message'><header><a class='username' href='/u/Fern'>Fern</a> <time datetime='2024-05-04'>May 4, 2024</time></header>" \
           "<div class='inner'><dl id='profile73' class='postprofile'><dt class='username'>Fern</dt><dd class='profile-custom-field profile-time_zone'>" \
           "Time zone: UTC+03:00 (Arabia Standard Time)</dd></dl><div class='postbody'><p>The instrument ran for twenty minutes. Here is my report. " \
           "<a href='/fern-lab.pdf'>Pressure report</a>.</p></div></div></article><div class='message-user'><strong class='username'>Fern</strong> </div></div>" \
           "<div class='message-user'><strong class='username'>Morgan</strong> </div></main>"
    markdown = Nokodown.to_markdown(html, url: "https://example.com/threads/starter")
    markdown.should include("**Fern** · May 4, 2024")
    markdown.should include("[Pressure report](https://example.com/fern-lab.pdf)")
  end

  it "keeps what a theme's panel shows in a box of phpBB's classes not numbered for the post" do
    url = "https://example.com/threads/starter"
    coauthor = "<!doctype html><meta name='generator' content='phpBB'><main><div class='card-body'><div class='row'>" \
               "<div class='postprofile' id='profile3' aria-label='Co-author' itemprop='author'><div>Co-author <span class='username'>Wren Baker</span></div>" \
               "<div class='profile-custom-field profile-contributor'><!-- l --><a class='postlink-local' href='https://example.com/members/92'>View forum profile</a><!-- l --></div></div>" \
               "<div class='col postbody'><header><a class='username' href='/members/72'>Wren Baker</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
               "<p>We checked the pressure at dawn and at noon.</p></div><div class='col revision'><time datetime='2024-05-06'>Last edited May 6, 2024</time></div></div></div></main>"
    Nokodown.to_markdown(coauthor, url: url).scan("**Wren Baker**").size.should eq(2)

    hours = "<!doctype html><meta name='generator' content='XenForo'><title>Starter</title><main><article class='message'><div class='post'><div class='inner'>" \
            "<dl class='postprofile'><dt><a class='username' href='/members/87'>W. Baker</a></dt><dd class='profile-contact' role='group' aria-label='Public office hours'>" \
            "<div class='dropdown-container dropdown-left dropdown-down visible dropdown-visible'><a href='#' class='dropdown-trigger' title='Contact W. Baker'><span class='sr-only'>Contact W. Baker</span></a>" \
            "<div class='dropdown' style='display:block; margin-left:-46px;'><div class='dropdown-contents contact-icons'><div><a href='/schedule' class='last-cell' title='Office hours 09:00–12:00 UTC'>" \
            "<span class='contact-icon office_time-icon' itemprop='openingHours'>Office hours 09:00–12:00 UTC</span></a></div></div></div></div></dd></dl>" \
            "<div class='postbody'><header><a class='username' href='/members/87'>W. Baker</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
            "<p>The starter rose overnight. By seven in the morning it was above the elastic band, even though the kitchen had cooled down.</p>" \
            "<p>I weighed the jar again after feeding. The new flour was drier, and it took an extra spoonful of water to mix the dough.</p>" \
            "<p>I recorded the same measurement at noon. By then the smaller jar was nearly full, with bubbles across the top of the culture.</p></div></div></div></article>" \
            "<article class='message'><header><a class='username' href='/members/89'>fern</a> <time datetime='2024-05-05'>May 5, 2024</time></header>" \
            "<p>The starter fern fed overnight went on to double in volume by the next morning, even on a cool counter.</p></article></main>"
    Nokodown.to_markdown(hours, url: url).should include("Office hours 09:00–12:00 UTC")

    signed = "<!doctype html><meta name='generator' content='XenForo'><main><article class='message'><header><a class='username' href='/members/72'>Wren Baker</a> " \
             "<time datetime='2024-05-03'>May 3, 2024</time></header><div class='message-content'><p>The starter doubled after the second feeding.</p><h4>Signed peer review</h4>" \
             "<div class='post'><div class='inner'><dl id='profile73' class='postprofile'><dt><a class='username' href='/members/73'>Wren Baker</a></dt>" \
             "<dd title='signature' class='profile-custom-field profile-review_date'>Signed review, April 27, 2024</dd></dl>" \
             "<div class='postbody'><p>The reviewer explains how the jar was weighed and records the second feeding.</p></div></div></div>" \
             "<p>The new flour was drier, and it took an extra spoonful of water before the dough came together.</p>" \
             "<p><a href='/signed-review.pdf'>The signed review (PDF)</a>.</p></div></article>" \
             "<article class='message'><header><a class='username' href='/u/fern'>Fern</a> <time datetime='2024-05-05'>May 5, 2024</time></header>" \
             "<p>Leave some room in the jar for the next feeding.</p></article></main>"
    Nokodown.to_markdown(signed, url: url).should include("Signed review, April 27, 2024")

    reply = "<!doctype html><meta name='generator' content='XenForo'><main><div class='reply-row'><article class='message'><header>" \
            "<a class='username' href='/u/Wren'>Wren</a> <time datetime='2024-05-03'>May 3, 2024</time></header><p>The starter rose overnight. I fed it with rye flour. " \
            "At dawn it had doubled in volume. The glass weighed the same. I marked the level in pencil. The seal held overnight. The second sample was colder. " \
            "It took an extra hour. I recorded the temperature. The measurements agreed. The starter was ready.</p></article></div>" \
            "<div class='reply-row'><article class='message'><header><a class='username' href='/u/Fern'>Fern</a> <time datetime='2024-05-04'>May 4, 2024</time></header>" \
            "<div class='card-body'><div class='row'><div id='profile73' class='postprofile'><div class='username'>Fern</div>" \
            "<div class='profile-custom-field profile-time_zone d-none d-md-block'>Time zone: UTC+03:00 (Arabia Standard Time)</div></div>" \
            "<div class='postbody'><p>The instrument ran for twenty minutes. Here is my report. <a href='/fern-lab.pdf'>Pressure report</a>.</p></div></div></div></article>" \
            "<div class='message-user'><strong class='username'>Fern</strong> </div></div><div class='message-user'><strong class='username'>Morgan</strong> </div></main>"
    markdown = Nokodown.to_markdown(reply, url: url)
    markdown.should include("**Fern** · May 4, 2024")
    markdown.should include("[Pressure report](https://example.com/fern-lab.pdf)")
  end

  it "writes one line per post on bootlike 3 and keeps a short reply beside a bootlike field" do
    url = "https://example.com/community/fermentation/viewtopic.php?t=25"
    card = lambda do |day, name, field, rule, body|
      "<div id='p#{day}' class='card mb-2 mb-md-3 shadow-sm'><div class='card-body p-0'><div class='row m-0'>" \
        "<div id='profile#{day}' class='postprofile col-lg-3 col-md-4 px-3 pb-3 bg2'><a href='./memberlist.php?mode=viewprofile&amp;u=7#{day}' class='username'>#{name}</a>#{field}</div>" \
        "<div class='postbody col-lg-9 col-md-8 p-0 border-start'>#{rule}#{field.empty? ? '' : "<a class='post-title' href='#p#{day}'>Re: Starter</a>"}" \
        "<time datetime='2024-05-0#{day}T08:45:00Z'>May #{day}, 2024</time>" \
        "<div class='px-3 py-2 bg-white'><div class='content pb-2'>#{body}</div></div></div></div></div></div>"
    end
    opening = "The starter doubled in volume overnight after its second feeding. I used the original flour and a clean jar, then left it on the kitchen counter " \
              "until the morning. I marked the level of both samples at eight in the evening, and the kitchen cooled down just before midnight. " \
              "The jar by the window stayed below the line until breakfast."
    reply = "The second sample was colder.<br>I recorded the result. See the <a href='https://example.com/community/fermentation/pressure.pdf' class='postlink'>pressure report</a>."
    zone = "<div class='profile-custom-field profile-time_zone d-none d-md-block'>Time zone: UTC+03:00</div>"
    html = "<!DOCTYPE html><html><head><meta name='generator' content='phpBB'><title>Starter</title></head><body><div id='page-body' class='page-body' role='main'>" \
           "#{card.call(3, 'Wren', '', '', opening)}#{card.call(4, 'Basil', zone, "<div class='opacity-50 d-md-none'><hr class='m-0'></div>", reply)}</div></body></html>"
    markdown = Nokodown.to_markdown(html, url: url)
    markdown.should include("**Basil** · May 4, 2024")
    markdown.should include("[pressure report](https://example.com/community/fermentation/pressure.pdf)")
    menu = "<div class='profile-custom-field profile-time_zone d-none d-md-block'>Time zone: UTC+03:00</div><div class='btn-group dropdown'>" \
           "<ul class='dropdown-menu dropdown-contents'><li><a class='dropdown-item' href='/office'><span class='office_time-icon'>24/7</span></a></li></ul></div>"
    html = "<!DOCTYPE html><html><head><meta name='generator' content='phpBB'><title>Starter</title></head><body>" \
           "<div id='page-body' class='page-body' role='main'>#{card.call(3, 'Wren', '', '', opening)}" \
           "#{card.call(4, 'Basil', menu, "<div class='opacity-50 d-md-none'><hr class='m-0'></div>", reply)}</div></body></html>"
    markdown = Nokodown.to_markdown(html, url: url)
    markdown.should include("**Basil** · May 4, 2024")
    markdown.should include("[pressure report](https://example.com/community/fermentation/pressure.pdf)")
    titled = html.sub("<ul class='dropdown-menu dropdown-contents'>", "<ul class='dropdown-menu dropdown-contents' title='Contact methods'>")
    markdown = Nokodown.to_markdown(titled, url: url)
    markdown.should include("**Basil** · May 4, 2024")
    markdown.should include("[pressure report](https://example.com/community/fermentation/pressure.pdf)")
    certified = "<div class='profile-custom-field profile-certification_date d-none d-md-block'><strong>Certification date:</strong> April 27, 2024</div>"
    stock = lambda do |day, name, field, body|
      "<div id='p#{day}' class='card mb-2 mb-md-3 shadow-sm'><div class='card-body p-0'><div class='row m-0'>" \
        "<div id='profile#{day}' class='postprofile col-lg-3 col-md-4 px-3 pb-3 bg2'><div class='text-center mb-2'><div class='mt-1 float-start float-md-none'>" \
        "<a href='./memberlist.php?mode=viewprofile&amp;u=7#{day}' class='username'>#{name}</a><br></div></div>#{field}</div>" \
        "<div class='postbody col-lg-9 col-md-8 p-0 border-start'><div class='opacity-50 d-md-none'><hr class='m-0'></div><div id='post_content#{day}'>" \
        "<div class='postbody-before d-flex px-3 py-2 justify-content-between align-items-center border-bottom bg1'><div><br>" \
        "<time datetime='2024-05-0#{day}T08:45:00Z'>May #{day}, 2024</time></div></div>" \
        "<div class='px-3 py-2 bg-white'><div class='content pb-2'>#{body}</div></div></div></div></div></div></div>"
    end
    html = "<!DOCTYPE html><html><head><meta name='generator' content='phpBB'><title>Starter</title></head><body>" \
           "<div id='page-body' class='page-body' role='main'>#{stock.call(3, 'Wren', '', opening)}#{stock.call(4, 'Basil', certified, reply)}</div></body></html>"
    markdown = Nokodown.to_markdown(html, url: url)
    markdown.should_not include("Certification date")
    markdown.scan("**Basil**").size.should eq(1)

    later = "Leave some room in the jar for the next feeding. Mine also doubled in volume after two feedings, even though it had barely moved the previous evening."
    rule = "<hr class='d-md-none m-0'>"
    html = "<!DOCTYPE html><html><head><meta name='generator' content='phpBB'><title>Starter</title></head><body>" \
           "#{card.call(3, 'Wren', '', rule, opening)}#{card.call(4, 'Basil', '', rule, later)}</body></html>"
    markdown = Nokodown.to_markdown(html, url: url)
    markdown.scan(/\*\*(?:Wren|Basil)\*\*/).size.should eq(2)
    markdown.should include("**Wren** · May 3, 2024")
  end

  it "writes one line per post on bootlike 3.0.5 and keeps what a theme's panel names" do
    url = "https://example.com/community/fermentation/viewtopic.php?t=25"
    card = lambda do |day, name, field, rule, body|
      "<div id='p#{day}' class='card mb-2 mb-md-3 shadow-sm'><div class='card-body p-0'><div class='row m-0'>" \
        "<div id='profile#{day}' class='postprofile col-lg-3 col-md-4 px-3 pb-3 bg2'><a href='./memberlist.php?mode=viewprofile&amp;u=7#{day}' class='username'>#{name}</a>#{field}</div>" \
        "<div class='postbody col-lg-9 col-md-8 p-0 bg1'>#{rule}<div id='post_content#{day}'><div class='postbody-before'><a href='#p#{day}'>Starter</a> " \
        "<time datetime='2024-05-0#{day}T08:45:00Z'>May #{day}, 2024</time></div><div class='opacity-50'><hr class='m-0'></div>" \
        "<div class='px-3 py-2 bg1'><div class='content pb-2'>#{body}</div></div></div></div></div></div></div>"
    end
    opening = "The starter doubled in volume overnight after its second feeding. I used the original flour and a clean jar, then left it on the kitchen counter " \
              "until the morning. I marked the level of both samples at eight in the evening, and the kitchen cooled down just before midnight."
    later = "Leave some room in the jar for the next feeding. Mine also doubled in volume after two feedings, even though it had barely moved the previous evening."
    rule = "<div class='vr h-100 float-end d-none d-md-block'></div><hr class='d-md-none m-0'>"
    html = "<!DOCTYPE html><html><head><meta name='generator' content='phpBB'><title>Starter</title></head><body>" \
           "#{card.call(3, 'Wren', '', rule, opening)}#{card.call(4, 'Basil', '', rule, later)}</body></html>"
    markdown = Nokodown.to_markdown(html, url: url)
    markdown.scan(/\*\*(?:Wren|Basil)\*\*/).size.should eq(2)
    markdown.should include("**Basil** · May 4, 2024")

    navbar = html.gsub(/<div id='p(\d)' class='card /, "<div id='p\\1' class='hiddenanchor'></div><div class='card ")
    Nokodown.to_markdown(navbar, url: url).scan(/\*\*(?:Wren|Basil)\*\*/).size.should eq(2)

    reply = "The second sample was colder.<br>I recorded the result. See the <a href='https://example.com/community/fermentation/pressure.pdf' class='postlink'>pressure report</a>."
    fields = "<div class='profile-custom-field profile-club_date d-none d-md-block'>Joined May 2016</div>" \
             "<div class='profile-custom-field profile-time_zone d-none d-md-block'>Time zone: UTC+03:00</div>"
    html = "<!DOCTYPE html><html><head><meta name='generator' content='phpBB'><title>Starter</title></head><body>" \
           "#{card.call(3, 'Wren', '', '', opening)}#{card.call(4, 'Basil', fields, '', reply)}</body></html>"
    markdown = Nokodown.to_markdown(html, url: url)
    markdown.should include("**Basil** · May 4, 2024")
    markdown.should include("[pressure report](https://example.com/community/fermentation/pressure.pdf)")

    post = "<div class='col postbody'><header><a class='username' href='/members/72'>Wren Baker</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
           "<p>We checked the pressure at dawn and at noon.</p></div>"
    uploader = "<!doctype html><meta name='generator' content='phpBB'><main><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p>" \
               "<div id='p3' class='card'><div class='card-body'><div class='row'><div class='postprofile' id='profile3' itemscope itemtype='https://schema.org/Person' " \
               "itemid='https://example.com/members/92' aria-label='Attachment uploader'><div><b class='username' itemprop='name'>Wren Baker</b></div></div>" \
               "#{post.sub("<header>", "<hr class='d-md-none m-0'><header>")}</div></div></div></main>"
    Nokodown.to_markdown(uploader, url: "https://example.com/threads/starter").should match(/submitted by\s+\*\*Wren Baker\*\*\n/)
    Nokodown.to_markdown(uploader.sub("<hr class='d-md-none m-0'>", ""), url: "https://example.com/threads/starter").should match(/submitted by\s+\*\*Wren Baker\*\*\n/)
    typed = uploader.sub("<hr class='d-md-none m-0'>", "").sub("'https://schema.org/Person'", "'https://schema.org/Person https://schema.org/Thing'")
                    .sub("</div></div></div></main>", "<div class='col revision'><time datetime='2024-05-06'>Last edited May 6, 2024</time></div></div></div></div></main>")
    Nokodown.to_markdown(typed, url: "https://example.com/threads/starter").should match(/submitted by\s+\*\*Wren Baker\*\*\n/)
    plain = typed.sub(" itemscope itemtype='https://schema.org/Person https://schema.org/Thing' itemid='https://example.com/members/92'", "")
    [plain.sub("<div><b", "<div itemscope itemtype='https://schema.org/Person' itemid='https://example.com/members/92'><b"),
     plain.sub("id='profile3'", "id='profile3' vocab='https://schema.org/' typeof='Person' resource='/members/92'"),
     plain.sub("<div><b", "<div data-member-id='92'><b").sub("<a class='username' href", "<a class='username' data-member-id='72' href"),
     typed.sub("<a class='username' href='/members/72'>Wren Baker</a>",
               "<span itemscope itemtype='https://schema.org/Person' itemid='https://example.com/members/72'><span class='username'>Wren Baker</span></span>")].each do |page|
      Nokodown.to_markdown(page, url: "https://example.com/threads/starter").should match(/submitted by\s+\*\*Wren Baker\*\*\n/)
    end

    head = post.sub("<div class='col postbody'>", "").chomp("</div>")
    credit = "<!doctype html><meta name='generator' content='phpBB'><main><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p>" \
             "<div class='card' id='p3'><div class='card-body'><div class='row'><div class='postprofile' id='profile3'><div><b class='username'>Wren Baker</b></div>" \
             "FIELD</div><div class='col postbody'>BODY</div><div class='col revision'><time datetime='2024-05-06'>Last edited May 6, 2024</time></div>" \
             "</div></div></div></main>"
    ["<div id='post_content3'><div class='opacity-50'><hr aria-label='End of uploader credit'></div>#{head}</div>",
     "<div class='vr d-none d-md-block'></div><hr class='d-md-none' aria-label='End of uploader credit'>#{head}"].each do |body|
      Nokodown.to_markdown(credit.sub("FIELD", "").sub("BODY", body), url: "https://example.com/threads/starter")
              .should match(/submitted by\s+\*\*Wren Baker\*\*\s+---/)
    end
    signed = credit.sub("<div class='card' id='p3'>", "<div class='hiddenanchor' id='p3'></div><div class='card'>").sub("BODY", head)
                   .sub("FIELD", "<div class='profile-custom-field profile-date_signed d-none d-md-block'>Signed April 27, 2024</div>")
    Nokodown.to_markdown(signed, url: "https://example.com/threads/starter").should include("**Wren Baker** · Signed April 27, 2024")
    Nokodown.to_markdown(signed.sub("April 27, 2024", "27 avril 2024"), url: "https://example.com/threads/starter")
            .should include("**Wren Baker** · Signed 27 avril 2024")
    reviewed = credit.sub("BODY", head).sub("FIELD", "<div class='profile-contact'><a href='mailto:uploader@example.com'>uploader@example.com</a></div>" \
                                                     "<dl class='reference'><dt>Verified by</dt><dd><span itemscope itemtype='https://schema.org/Person' " \
                                                     "itemid='/members/72'><span>Board reviewer</span></span></dd></dl>")
    Nokodown.to_markdown(reviewed, url: "https://example.com/threads/starter").should match(/submitted by\s+\*\*Wren Baker\*\*\n/)
    referral = credit.sub("BODY", head).sub("FIELD", "<small itemscope itemtype='https://schema.org/Person' itemid='/members/11' itemprop='knows'>" \
                                                     "Referral contact: Robin</small>")
    Nokodown.to_markdown(referral, url: "https://example.com/threads/starter").should match(/submitted by\s+\*\*Wren Baker\*\*\n/)
    wrapped = credit.sub("BODY", head.sub("<a class='username'", "<span class='member-ident' data-member-id='72'><a class='username'")
                                     .sub("Wren Baker</a>", "Wren Baker</a></span>"))
                    .sub("FIELD", "").sub("<div><b class='username'>", "<div data-member-id='92'><b class='username'>")
    Nokodown.to_markdown(wrapped, url: "https://example.com/threads/starter").should match(/submitted by\s+\*\*Wren Baker\*\*\n/)
    Nokodown.to_markdown(credit.sub("BODY", head).sub("FIELD", "").sub("<div><b class='username'>", "<div data-member-id='92'><b class='username'>"),
                         url: "https://example.com/threads/starter").should match(/submitted by\s+\*\*Wren Baker\*\*\n/)
    listed = signed.sub("<div class='card'><div class='card-body'><div class='row'><div class='postprofile'", "<div class='post'><div class='inner'><dl class='postprofile'")
                   .sub("<div><b class='username'>Wren Baker</b></div>", "<dt><b class='username'>Wren Baker</b></dt>")
                   .sub("<div class='profile-custom-field profile-date_signed d-none d-md-block'>Signed April 27, 2024</div></div>",
                        "<dd property='schema:dateCreated' content='2024-04-27' class='profile-custom-field profile-date_signed'>Signed April 27, 2024</dd></dl>")
                   .sub("</div></div></div></main>", "</div></div></main>")
    Nokodown.to_markdown(listed, url: "https://example.com/threads/starter").should include("**Wren Baker** · Signed April 27, 2024")
    Nokodown.to_markdown(signed.sub("April 27, 2024", "27 Apr 1898"), url: "https://example.com/threads/starter")
            .should include("**Wren Baker** · Signed 27 Apr 1898")

    hours = "<!doctype html><meta name='generator' content='phpBB'><main><div class='post' id='p87'><div class='inner'><dl class='postprofile' id='profile87'>" \
            "<dt><a class='username' href='/members/72'>Wren Baker</a></dt><dd class='profile-contact office-hours' aria-label='Public schedule'>" \
            "<div class='dropdown-container dropdown-down dropdown-visible visible'><button class='dropdown-trigger' aria-expanded='true'>Contact details</button>" \
            "<div class='dropdown' style='display: block; margin-left: -42px;'><div class='dropdown-contents contact-icons'><div>" \
            "<a href='/schedule' class='last-cell' title='Office hours 09:00–12:00 UTC'><span class='contact-icon office_time-icon'>Office hours 09:00–12:00 UTC</span></a>" \
            "</div></div></div></div></dd></dl>#{post}</div></div></main>"
    Nokodown.to_markdown(hours, url: "https://example.com/threads/starter").should include("Office hours 09:00–12:00 UTC")
    revision = "<div class='col revision'><time datetime='2024-05-06'>Last edited May 6, 2024</time></div>"
    labelled = hours.sub(" office-hours' aria-label='Public schedule'", "'").sub("</dl>#{post}", "</dl>#{post}#{revision}")
                    .sub("<div class='dropdown-container", "<div role='group' aria-label='Public office hours' class='dropdown-container")
    Nokodown.to_markdown(labelled, url: "https://example.com/threads/starter").should include("Office hours 09:00–12:00 UTC")
    row = hours.sub(" office-hours' aria-label='Public schedule'", "' role='group' aria-label='Public office hours'").sub("</dl>#{post}", "</dl>#{post}#{revision}")
               .sub("dropdown-container dropdown-down dropdown-visible visible", "dropdown-container").sub("<button class='dropdown-trigger' aria-expanded='true'>Contact details</button>", "")
               .sub(" style='display: block; margin-left: -42px;'", "")
    Nokodown.to_markdown(row, url: "https://example.com/threads/starter").should include("Office hours 09:00–12:00 UTC")
    boot = "<!doctype html><meta name='generator' content='phpBB'><main><div id='p87' class='card'><div class='card-body'><div class='row'>" \
           "<div id='profile87' class='postprofile'><div><a class='username' href='/members/72'>Wren Baker</a></div>" \
           "<div itemprop='contactPoint' itemscope itemtype='https://schema.org/ContactPoint' class='btn-group dropdown public-schedule'>" \
           "<button data-bs-toggle='dropdown' class='dropdown-toggle show' type='button' aria-expanded='true'>Contact</button>" \
           "<ul class='dropdown-menu dropdown-contents show' style='position:absolute; inset:0px auto auto 0px; margin:0; transform:translate(0px, 30px)'>" \
           "<li><a href='/schedule' class='dropdown-item'><span class='office_time-icon'>Office hours 09:00–12:00 UTC</span></a></li></ul></div></div>" \
           "#{post}#{revision}</div></div></div></main>"
    Nokodown.to_markdown(boot, url: "https://example.com/threads/starter").should include("Office hours 09:00–12:00 UTC")
  end

  it "keeps an uploader whom the panel and the post identify apart" do
    url = "https://example.com/threads/starter"
    credit = "<!doctype html><meta name='generator' content='phpBB'><main><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p>" \
             "<div><div class='postprofile' aria-label='Attachment uploader'>PANEL</div><div class='col postbody'>AUTHOR <time>May 3, 2024</time>" \
             "<p>We checked the pressure at dawn and at noon.</p></div><div class='col revision'><time>Last edited May 6, 2024</time></div></div></main>"
    linked = "<a class='username' href='/members/72'>Wren Baker</a>"
    bare = "<b class='username'>Wren Baker</b>"
    mail = "<b class='username'>Wren Baker</b><a href='mailto:wren@example.org'>Email uploader</a>"
    cases = {
      "<span vocab='http://xmlns.com/foaf/0.1/' typeof='Person' resource='/members/92'><b class='username' property='name'>Wren Baker</b></span>" => linked,
      "<span prefix='foaf: http://xmlns.com/foaf/0.1/' typeof='foaf:Person' resource='/members/92'><b class='username'>Wren Baker</b></span>" => linked,
      "<a href='/members/92'>Wren Baker</a>" => "<span data-member-id='72' class='username'>Wren Baker</span>",
      "<a href='/members/92'>Wren Baker</a> " => "<span itemprop='author'><b class='username'>Wren Baker</b></span>",
      "<div data-member-id='92'><b itemprop='name'>Wren Baker</b></div>" => "<span data-user-id='92' data-member-id='72'>#{linked}</span>",
      "<span itemprop='colleague' itemscope itemtype='https://schema.org/Person' itemid='/members/92'><b itemprop='name'>Wren Baker</b></span>" => linked,
      mail => "<span vocab='https://schema.org/' property='author'>#{bare}</span>",
      mail + " " => "<a rel='author' class='username'>Wren Baker</a>"
    }
    cases.each do |panel, author|
      html = credit.sub("PANEL", panel).sub("AUTHOR", author)
      markdown = Nokodown.to_markdown(html, url: url)
      markdown.should include("submitted by\n\n**Wren Baker**\n\n**Wren Baker** · May 3, 2024"), "#{panel} / #{author}"
    end
    nested = credit.sub("<div class='postprofile' aria-label='Attachment uploader'>PANEL",
                        "<div class='postprofile' itemscope itemtype='https://schema.org/Person' itemid='/members/72'>" \
                        "<span itemprop='colleague' itemscope itemtype='https://schema.org/Person' itemid='/members/92'><b itemprop='name'>Wren Baker</b></span>")
                   .sub("AUTHOR", linked)
    Nokodown.to_markdown(nested, url: url).should include("submitted by\n\n**Wren Baker**\n\n**Wren Baker** · May 3, 2024")
    details = credit.sub("<a href='/pressure.pdf'>", "<a aria-details='profile3' href='/pressure.pdf'>")
                    .sub("<div class='postprofile' aria-label='Attachment uploader'>", "<div class='postprofile' id='profile3'>")
                    .sub("PANEL", mail).sub("AUTHOR", "<span class='username'>Wren Baker</span>")
    Nokodown.to_markdown(details, url: url).should include("submitted by\n\n**Wren Baker**\n\n**Wren Baker** · May 3, 2024")
    same = credit.sub("PANEL", "<span vocab='http://xmlns.com/foaf/0.1/' typeof='Person' resource='/members/72'><b class='username'>Wren Baker</b></span>")
                 .sub("AUTHOR", linked)
    Nokodown.to_markdown(same, url: url).scan(/^\*\*Wren Baker\*\*/).size.should eq(1)
  end

  it "keeps a theme panel's field beside a post whose header is the theme's" do
    url = "https://example.com/threads/starter"
    field = "<dd class='profile-custom-field profile-time_zone'><strong>Time zone:</strong> UTC+03:00</dd>"
    menu = "<dd class='profile-contact'><div class='dropdown-container dropdown-down dropdown-visible visible'>" \
           "<button class='dropdown-trigger' aria-expanded='true'>Contact details</button><div class='dropdown' aria-expanded='true'>" \
           "<div class='dropdown-contents contact-icons'><div><a href='/schedule' class='last-cell' title='Office hours 09:00–12:00 UTC'>" \
           "<span class='contact-icon office_time-icon'>Office hours 09:00–12:00 UTC</span></a></div></div></div></div></dd>"
    html = "<!doctype html><meta name='generator' content='phpBB'><main><div class='post' id='p87'><div class='inner'>" \
           "<dl class='postprofile' id='profile87'><dt><a class='username' href='/members/72'>Wren Baker</a></dt>#{field}#{menu}</dl>" \
           "<div class='col postbody'><header><a class='username' href='/members/72'>Wren Baker</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
           "<p>We checked the pressure at dawn and at noon.</p></div><div class='col revision'><time datetime='2024-05-06'>Last edited May 6, 2024</time></div></div></div></main>"
    Nokodown.to_markdown(html, url: url).should include("**Wren Baker** · Time zone: UTC+03:00\n\n**Wren Baker** · May 3, 2024")
    stock = html.sub("<header><a class='username' href='/members/72'>Wren Baker</a> <time datetime='2024-05-03'>May 3, 2024</time></header>",
                     "<p class='author'><a href='#p87'>Post</a> by <strong><a class='username' href='/members/72'>Wren Baker</a></strong> » " \
                     "<time datetime='2024-05-03'>May 3, 2024</time></p>").sub(menu, "")
    Nokodown.to_markdown(stock, url: url).scan(/^\*\*Wren Baker\*\*/).size.should eq(1)
  end

  it "keeps the uploader above a theme's rule or a link to another post" do
    url = "https://example.com/threads/starter"
    base = "<!doctype html><meta name='generator' content='phpBB'><main><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p>" \
           "<div class='card' id='p3'><div class='card-body'><div class='row'><div class='postprofile' id='profile3'><div><b class='username'>Wren Baker</b></div></div>" \
           "<div class='col postbody'><div class='vr d-none d-md-block'></div>BETWEEN<header><a class='username' href='/members/72'>Wren Baker</a> " \
           "<time datetime='2024-05-03'>May 3, 2024</time></header><p>We checked the pressure at dawn and at noon.</p></div>" \
           "<div class='col revision'><time datetime='2024-05-06'>Last edited May 6, 2024</time></div></div></div></div></main>"
    ["<hr class='d-md-none' data-menu='schedule'>", "<hr class='d-md-none' about='#rule'>", "<a class='post-title' href='#p92'>Report submitter</a>"].each do |between|
      Nokodown.to_markdown(base.sub("BETWEEN", between), url: url).should include("submitted by\n\n**Wren Baker**\n\n"), between
    end
  end

  it "reads a Person's RDFa prefix where it is declared nearest" do
    url = "https://example.com/threads/starter"
    html = "<!doctype html><meta name='generator' content='phpBB'><main prefix='s: https://schema.org/'><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p>" \
           "<div class='card' id='p3'><div class='card-body'><div class='row'><div class='postprofile' id='profile3' aria-label='Attachment uploader'><div>" \
           "<b prefix='s: https://internal.example/' typeof='s:Person' resource='/members/92' class='username'>Wren Baker</b></div>" \
           "<div class='profile-contact'><a href='mailto:uploader@example.com'>uploader@example.com</a></div></div>" \
           "<div class='col postbody'><header><a class='username' href='/members/72'>Wren Baker</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
           "<p>We checked the pressure at dawn and at noon.</p></div><div class='col revision'><time datetime='2024-05-06'>Last edited May 6, 2024</time></div>" \
           "</div></div></div></main>"
    Nokodown.to_markdown(html, url: url).should include("submitted by\n\n**Wren Baker**\n\n**Wren Baker** · May 3, 2024")
  end

  it "keeps a theme panel's signing date in any form" do
    url = "https://example.com/threads/starter"
    html = "<!doctype html><meta name='generator' content='phpBB'><main><div class='hiddenanchor' id='p3'></div><div class='card'><div class='card-body'><div class='row'>" \
           "<div class='postprofile' id='profile3'><b class='username'>Wren Baker</b><div class='profile-custom-field profile-date_signed d-none d-md-block'>SIGNED</div></div>" \
           "<div class='col postbody'><a class='username'>Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div>" \
           "<div class='col revision'><time>Last edited May 6, 2024</time></div></div></div></div></main>"
    ["Signé le 27/04/24", "Signed 27 avril", "Signed 1898-04-27", "Signed 12 Ramadan 1445"].each do |signed|
      Nokodown.to_markdown(html.sub("SIGNED", signed), url: url).should include("**Wren Baker** · #{signed}\n\n**Wren Baker** · May 3, 2024")
    end
  end

  it "keeps an uploader whose identity differs from the poster's in RDFa, microdata or a profile button" do
    url = "https://example.com/threads/starter"
    tail = "<div class='col postbody'>AUTHOR <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div>" \
           "<div class='col revision'><time>Last edited May 6, 2024</time></div></div></main>"
    head = "<!doctype html><meta name='generator' content='phpBB'><main><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p><div>"
    linked = "<a class='username' href='/members/72'>Wren Baker</a>"
    panels = {
      "<div class='postprofile' aria-label='Attachment uploader'><span prefix='foaf: http://xmlns.com/foaf/0.1/' typeof='foaf:Person' " \
      "about='/members/92' rel='foaf:knows' resource='/members/72'><b class='username' property='name'>Wren Baker</b></span>" \
      "<a href='mailto:uploader@example.com'>Email uploader</a></div>" => linked,
      "<div class='postprofile' itemscope itemtype='https://schema.org/Person' itemid='/members/72' aria-label='Attachment uploader'>" \
      "<span itemprop='colleague' itemscope itemtype='https://schema.org/Person'><b itemprop='name'>Wren Baker</b></span></div>" => linked,
      "<div class='postprofile' aria-label='Attachment uploader'><b class='username'>Wren Baker</b><a href='/members/92' rel='author'>Profile</a></div>" =>
        "<span data-member-id='72' class='username'>Wren Baker</span>"
    }
    panels.each do |panel, author|
      Nokodown.to_markdown(head + panel + tail.sub("AUTHOR", author), url: url)
              .should include("submitted by\n\n**Wren Baker**\n\n**Wren Baker** · May 3, 2024"), panel
    end
  end

  it "keeps a theme panel's field when only a quote in the post has prosilver's author line" do
    url = "https://example.com/threads/starter"
    html = "<!doctype html><meta name='generator' content='phpBB'><main><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p>" \
           "<div class='post' id='p3'><div class='inner'><dl class='postprofile' id='profile3'><dt><b class='username'>Wren Baker</b></dt>" \
           "<dd class='profile-custom-field profile-date_signed'>Signed April 27, 2024</dd></dl><div class='col postbody'>" \
           "<header><a class='username' href='/members/72'>Wren Baker</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
           "<blockquote><p class='author'>Guest wrote:</p><p>The old gauge was calibrated at noon.</p></blockquote>" \
           "<p>We checked the pressure at dawn and at noon.</p></div><div class='col revision'><time>Last edited May 6, 2024</time></div></div></div></main>"
    Nokodown.to_markdown(html, url: url).should include("**Wren Baker** · Signed April 27, 2024\n\n**Wren Baker** · May 3, 2024")
  end

  it "keeps the uploader above a nested anchor to another post" do
    url = "https://example.com/threads/starter"
    html = "<!doctype html><meta name='generator' content='phpBB'><main><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p>" \
           "<div class='card' id='p3'><div class='card-body'><div class='row'><div class='postprofile' id='profile3'><div><b class='username'>Wren Baker</b></div></div>" \
           "<div class='col postbody'><div class='vr d-none d-md-block'></div><div id='p92'><a class='post-title' href='#p92'>Report submitter</a></div>" \
           "<header><a class='username' href='/members/72'>Wren Baker</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
           "<p>We checked the pressure at dawn and at noon.</p></div><div class='col revision'><time datetime='2024-05-06'>Last edited May 6, 2024</time></div>" \
           "</div></div></div></main>"
    Nokodown.to_markdown(html, url: url).should include("submitted by\n\n**Wren Baker**\n\nReport submitter\n\n**Wren Baker** · May 3, 2024")
  end

  it "keeps an uploader named by a Person inside the name's holder, an avatar link, or a report's details on the card's wrapper" do
    url = "https://example.com/threads/starter"
    tail = "<div class='col postbody'>AUTHOR <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div>" \
           "<div class='col revision'><time>Last edited May 6, 2024</time></div></div></body></html>"
    head = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><p><a LINK href='/pressure.pdf'>Pressure report</a> submitted by</p><div>"
    cases = [
      ["", "<div class='postprofile' itemscope itemtype='https://schema.org/Person' itemid='/members/72'><span class='username'>" \
           "<span property='schema:colleague' typeof='foaf:Person' about='/members/92'><span property='foaf:name'>Wren Baker</span></span></span></div>",
       "<a href='/members/72' class='username'>Wren Baker</a>"],
      ["", "<div class='postprofile' aria-label='Attachment uploader'><b class='username'>Wren Baker</b><a href='/members/92'><img src='/92.jpg' alt=''></a></div>",
       "<span data-member-id='72' class='username'>Wren Baker</span>"],
      ["aria-details='profile3'", "<section id='profile3'><div class='postprofile' id='member92' aria-label='Attachment uploader'><b class='username'>Wren Baker</b>" \
                                  "<a href='mailto:wren@example.org'>Email uploader</a></div></section>",
       "<span class='username'>Wren Baker</span>"]
    ]
    cases.each do |link, panel, author|
      Nokodown.to_markdown(head.sub("LINK", link) + panel + tail.sub("AUTHOR", author), url: url)
              .should include("submitted by\n\n**Wren Baker**\n\n**Wren Baker** · May 3, 2024"), panel
    end
  end

  it "keeps a theme panel's field when a p.author follows the post's text" do
    url = "https://example.com/threads/starter"
    html = "<!doctype html><meta name='generator' content='phpBB'><main><div class='post' id='p87'><div class='inner'>" \
           "<dl class='postprofile' id='profile87'><dt><a class='username' href='/members/72'>Wren Baker</a></dt>" \
           "<dd class='profile-custom-field profile-date_signed'>Signed April 27, 2024</dd></dl><div class='col postbody'>" \
           "<header><a class='username' href='/members/72'>Wren Baker</a> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
           "<p>We checked the pressure at dawn and at noon.</p><p class='author'>Graph prepared by Fern.</p></div>" \
           "<div class='col revision'><time datetime='2024-05-06'>Last edited May 6, 2024</time></div></div></div></main>"
    Nokodown.to_markdown(html, url: url).should include("**Wren Baker** · Signed April 27, 2024\n\n**Wren Baker** · May 3, 2024")
  end

  it "keeps the uploader above another post's bookmark inside this one" do
    url = "https://example.com/threads/starter"
    html = "<!doctype html><meta name='generator' content='phpBB'><body><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p>" \
           "<div id='p3' class='card'><div class='card-body'><div class='row'><div class='postprofile' id='profile3' aria-label='Attachment uploader'>" \
           "<b itemprop='name'>Wren Baker</b></div><div class='col postbody'><aside id='p57'><a class='post-title' href='#p57' rel='bookmark'>Original submission</a></aside>" \
           "<a class='username'>Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div>" \
           "<div class='col revision'><time>Last edited May 6, 2024</time></div></div></div></div>" \
           "<section><h2>Original submission</h2><p>The pressure report was first circulated to the lab here.</p></section></body>"
    Nokodown.to_markdown(html, url: url).should include("submitted by\n\n**Wren Baker**\n\n**Wren Baker** · May 3, 2024")
  end

  it "keeps the uploader when the post's author mark also holds a short label" do
    url = "https://example.com/threads/starter"
    ["property='schema:author'", "vocab='https://schema.org/' itemprop='author'"].each do |mark|
      html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p><div>" \
             "<div class='postprofile'><b class='username'>Wren Baker</b><a href='mailto:wren@example.org'>Email uploader</a></div>" \
             "<div class='col postbody'><span #{mark}><span property='schema:affiliation'>North lab</span><b class='username'>Wren Baker</b></span> " \
             "<time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div>" \
             "<div class='col revision'><time>Last edited May 6, 2024</time></div></div></body></html>"
      Nokodown.to_markdown(html, url: url).should include("submitted by\n\n**Wren Baker**\n\n**Wren Baker** · May 3, 2024"), mark
    end
  end

  it "keeps a theme panel's signing date when a quote's or a footer's p.author sits in the post" do
    url = "https://example.com/threads/starter"
    ["<section role='blockquote'><p class='author'>Fern wrote:</p><p>The old gauge was calibrated at noon.</p></section>",
     "<footer><p class='author'>Graph prepared by Fern.</p></footer>"].each do |inner|
      html = "<!doctype html><meta name='generator' content='phpBB'><h1>Staff availability</h1><div class='post' id='p87'><div class='inner'>" \
             "<dl class='postprofile' id='profile87'><dt><a href='/members/72'>Wren Baker</a></dt>" \
             "<dd class='profile-custom-field profile-date_signed'>Signed April 27, 2024</dd></dl><div class='col postbody'>" \
             "<a class='username'>Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p>#{inner}</div>" \
             "<div class='col revision'><time>Last edited May 6, 2024</time></div></div></div>"
      Nokodown.to_markdown(html, url: url).should include("**Wren Baker** · Signed April 27, 2024\n\n**Wren Baker** · May 3, 2024"), inner
    end
  end

  it "keeps the uploader above another post's source or quote whatever its link points to" do
    url = "https://example.com/threads/starter"
    [["", "<div id='p57'><h3><a class='post-title' rel='bookmark' href='./viewtopic.php?p=57#p57'>Original submission</a></h3></div>"],
     ["aria-label='Attachment uploader' id='profile3'",
      "<blockquote id='p92'><cite><a class='post-title' href='#p3'>Return to the discussion in post 3</a></cite></blockquote>"]].each do |attributes, source|
      html = "<!doctype html><meta name='generator' content='phpBB'><body><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p>" \
             "<div id='p3' class='card'><div class='card-body'><div class='row'><div class='postprofile' #{attributes}><b itemprop='name'>Wren Baker</b></div>" \
             "<div class='col postbody'>#{source}<a class='username' href='/members/72'>Wren Baker</a> <time>May 3, 2024</time>" \
             "<p>We checked the pressure at dawn and at noon.</p></div><div class='col revision'><time>Last edited May 6, 2024</time></div></div></div></div>" \
             "<h2>Original submission</h2><p>The pressure report was first circulated to the lab here.</p></body>"
      Nokodown.to_markdown(html, url: url).should include("submitted by\n\n**Wren Baker**"), source
    end
  end

  it "keeps an uploader whose card relates two people, binds its own prefix, or has a profile button beside an account id" do
    url = "https://example.com/threads/starter"
    linked = "<a class='username' href='/members/72'>Wren Baker</a>"
    cases = [
      ["<b class='username' typeof='foaf:Person' about='/members/92' property='foaf:name' content='Wren Baker'>" \
       "<span rel='foaf:knows' typeof='foaf:Person' resource='/members/72'><span property='foaf:nick'>Wren Baker</span></span></b>" \
       "<a href='mailto:uploader@example.com'>uploader@example.com</a>", linked],
      ["<span typeof='foaf:Person' about='/members/72' rel='foaf:knows' resource='/members/92'><span property='foaf:name' class='username'>Wren Baker</span></span>" \
       "<a href='mailto:uploader@example.com'>uploader@example.com</a>", linked],
      ["<b class='username' typeof='foaf:Person' prefix='member: https://uploads.example/members/' about='member:wren'><span property='foaf:name'>Wren Baker</span></b>" \
       "<a href='mailto:uploader@example.com'>uploader@example.com</a>",
       "<span typeof='foaf:Person' prefix='member: https://forum.example/users/' about='member:wren'><span class='username' property='foaf:name'>Wren Baker</span></span>"],
      ["<b class='username'>Wren Baker</b><a href='/members/92'>View forum profile</a>",
       "<span class='username'><span typeof='foaf:Person' about='/members/72'><span property='foaf:name'>Wren Baker</span></span></span>"],
      ["<b class='username'>Wren Baker</b><a rel='author' href='#member-92'>View forum profile</a>", "<span data-member-id='72' class='username'>Wren Baker</span>"],
      ["<b class='username'>Wren Baker</b><a href='/members/92' aria-label='View Wren Baker'><svg role='img' viewBox='0 0 16 16'><circle cx='8' cy='5' r='3'></circle></svg></a>",
       "<span data-member-id='72' class='username'>Wren Baker</span>"],
      ["<b class='username'>Wren Baker</b><a href='/members/92'>Member directory</a>", "<span data-member-id='72' class='username'>Wren Baker</span>"]
    ]
    cases.each do |panel, author|
      html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p><div>" \
             "<div class='postprofile'>#{panel}</div><div class='col postbody'>#{author} <time>May 3, 2024</time>" \
             "<p>We checked the pressure at dawn and at noon.</p></div><div class='col revision'><time>Last edited May 6, 2024</time></div></div>" \
             "<section id='member-92'><h2>Uploader directory</h2><p>Member 92 submitted the laboratory report.</p></section></body></html>"
      Nokodown.to_markdown(html, url: url).should include("submitted by\n\n**Wren Baker**\n\n**Wren Baker** · May 3, 2024"), panel
    end
  end

  it "keeps an uploader whose post holds another post's bookmark after its date" do
    url = "https://example.com/threads/starter"
    ["<aside id='p57'><a class='post-title' href='#p57'>Original submission #57</a></aside>",
     "<blockquote id='p57'><a class='post-title' href='#p3'>Back to the current post</a></blockquote>"].each do |source|
      html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p>" \
             "<div id='p3' class='card'><div class='card-body'><div class='row'><div class='postprofile' id='profile3'><b itemprop='name'>Wren Baker</b></div>" \
             "<div class='col postbody'><a class='username'>Wren Baker</a> <time>May 3, 2024</time>#{source}" \
             "<p>We checked the pressure at dawn and at noon.</p></div><div class='col revision'><time>Last edited May 6, 2024</time></div></div></div></div>" \
             "<h2>Original submission</h2><p>The pressure report was first circulated to the lab here.</p></body></html>"
      Nokodown.to_markdown(html, url: url).should include("submitted by\n\n**Wren Baker**\n\n**Wren Baker** · May 3, 2024"), source
    end
  end

  it "keeps an uploader whose name sits in an untyped relation to another member" do
    url = "https://example.com/threads/starter"
    ["<span rel='foaf:knows' resource='/members/92'>", "<span property='schema:colleague' resource='/members/92'>",
     "<span rel='foaf:knows' href='/members/92'>"].each do |relation|
      html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p><div>" \
             "<div class='postprofile'><span typeof='foaf:Person' about='/members/72'>#{relation}<span property='foaf:name' class='username'>Wren Baker</span></span></span>" \
             "<a href='mailto:uploader@example.com'>uploader@example.com</a></div><div class='col postbody'><a class='username' href='/members/72'>Wren Baker</a> " \
             "<time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class='col revision'><time>Last edited May 6, 2024</time></div></div></body></html>"
      Nokodown.to_markdown(html, url: url).should include("submitted by\n\n**Wren Baker**\n\n**Wren Baker** · May 3, 2024"), relation
    end

    [["", " class='username'"], [" class='username'", ""], [" src='/members/92'", " class='username'"],
     [" class='username'", "", "<span><meta property='foaf:name' content='Wren Baker'>Wren Baker</span>"],
     [" class='username'", "", "<meta property='foaf:name' content='Wren Baker'>Wren Baker"],
     [" class='username'", "", "Wren Baker<meta property='foaf:name' content='Wren Baker'>"],
     [" class='username'", "", "<span><b property='foaf:name'>Wren</b> Baker</span>"]].each do |holder, inner, name|
      name ||= "<span><b property='foaf:name'#{inner}>Wren Baker</b></span>"
      html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><a href='/pressure.pdf'>Pressure report</a> submitted by<div>" \
             "<div class='postprofile'><span prefix='account: https://example.com/board/people/'#{holder} typeof='foaf:Person' about='[account:wren]' rel='foaf:knows'>" \
             "#{name}</span><a href='mailto:uploader@example.com'>uploader@example.com</a></div>" \
             "<div class='col postbody'><a class='username' href='https://example.com/board/people/wren'>Wren Baker</a> <time>May 3, 2024</time>" \
             "<p>We checked the pressure at dawn and at noon.</p></div><div class='col revision'><time>Last edited May 6, 2024</time></div></div></body></html>"
      Nokodown.to_markdown(html, url: url).should include("submitted by\n\n**Wren Baker**\n\n**Wren Baker** · May 3, 2024"), name
      Nokodown.to_markdown(html, url: url).should_not include("data-nokodown")
    end
  end

  it "keeps an uploader beside a post whose name holder relates the poster to another Person" do
    url = "https://example.com/threads/starter"
    authors = [
      "<span class='username' about='/members/72' property='foaf:name' content='Wren Baker'><span typeof='foaf:Person' about='/members/92'><span property='foaf:nick'>Wren Baker</span></span></span>",
      "<span class='username' about='/members/72' property='foaf:name' content='Wren Baker'><span rel='foaf:knows' typeof='foaf:Person' resource='/members/92'><span property='foaf:nick'>Wren Baker</span></span></span>",
      "<span class='username'><span typeof='foaf:Person' about='/members/92' rel='foaf:knows' resource='/members/72'><span property='foaf:name'>Wren Baker</span></span></span>",
      "<span class='username'><span typeof='foaf:Person' about='/members/92'><span rel='foaf:knows' typeof='foaf:Person' resource='/members/72'><span property='foaf:name'>Wren Baker</span></span></span></span>",
      "<span class='username' typeof='foaf:Person'><span typeof='foaf:Person' about='/members/92'><span property='foaf:nick'>Wren Baker</span></span></span>"
    ]
    panels = ["<b class='username'>Wren Baker</b><a href='/members/92'>View forum profile</a>", "<a class='username' href='/members/92'>Wren Baker</a>",
              "<b class='username' typeof='foaf:Person' about='/members/92' property='foaf:name'>Wren Baker</b>"]
    authors.product(panels).each do |author, panel|
      html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p><div>" \
             "<div class='postprofile'>#{panel}</div><div class='col postbody'>#{author} <time>May 3, 2024</time>" \
             "<p>We checked the pressure at dawn and at noon.</p></div><div class='col revision'><time>Last edited May 6, 2024</time></div></div></body></html>"
      Nokodown.to_markdown(html, url: url).should include("submitted by\n\n**Wren Baker**\n\n**Wren Baker** · May 3, 2024"), [author, panel].join("\n")
    end
  end

  it "keeps an uploader beside a post whose author mark holds a long affiliation" do
    url = "https://example.com/threads/starter"
    html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p><div>" \
           "<div class='postprofile'><b class='username'>Wren Baker</b><a href='mailto:wren@example.org'>Email uploader</a></div><div class='col postbody'>" \
           "<span property='schema:author'><span property='schema:affiliation'>National Laboratory for Fermentation Research</span><b class='username'>Wren Baker</b></span> " \
           "<time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class='col revision'><time>Last edited May 6, 2024</time></div></div></body></html>"
    Nokodown.to_markdown(html, url: url).should include("submitted by\n\n**Wren Baker**\n\n**Wren Baker** · May 3, 2024")
  end

  it "keeps a theme panel's signed date beside a p.author dated outside it" do
    html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><h1>Staff availability</h1><div class='post' id='p87'><div class='inner'>" \
           "<dl class='postprofile' id='profile87'><dt><a href='/members/72'>Wren Baker</a></dt><dd class='profile-custom-field profile-date_signed'>Signed April 27, 2024</dd></dl>" \
           "<div class='col postbody'><h3>Graph availability</h3><p class='author'><a class='username'>Wren Baker</a></p> <time>May 3, 2024</time>" \
           "<p>We checked the pressure at dawn and at noon.</p></div><div class='col revision'><time>Last edited May 6, 2024</time></div></div></div></body></html>"
    Nokodown.to_markdown(html, url: "https://example.com/threads/starter").should include("**Wren Baker** · Signed April 27, 2024")
  end

  it "keeps an uploader whose post holds another post's bookmark on the link itself" do
    url = "https://example.com/threads/starter"
    [["<div class='card'>", "<h3><a rel='bookmark' class='post-title' href='./viewtopic.php?p=57#p57' id='p57'>Original submission</a></h3>", ""],
     ["<div id='p3' class='card'>", "<aside><a rel='bookmark' class='post-title' href='#p3' id='p57'>Original submission</a></aside>", ""],
     ["<div id='p3' class='card'>", "", "<a id='p57' class='post-title' rel='bookmark' href='#p57'>Original submission</a>"]].each do |card, before, after|
      html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p>" \
             "#{card}<div class='card-body'><div class='row'><div class='postprofile' aria-label='Report uploader'><b itemprop='name'>Wren Baker</b></div>" \
             "<div class='col postbody'>#{before}<a class='username'>Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p>#{after}</div>" \
             "<div class='col revision'><time>Last edited May 6, 2024</time></div></div></div></div>" \
             "<h2>Original submission</h2><p>The pressure report was first circulated to the lab here.</p></body></html>"
      Nokodown.to_markdown(html, url: url).should include("submitted by\n\n**Wren Baker**\n\n"), [card, before, after].join
    end
  end

  it "keeps a theme panel's signed date beside a credit after the post's own dated header" do
    ["<h3><a class='username'>Wren Baker</a> <time>May 3, 2024</time></h3><div class='credits'><p class='author'>Graph prepared by Fern.</p></div>",
     "<ul><li><a class='username'>Wren Baker</a> <time>May 3, 2024</time></li></ul><div class='credits'><p class='author'>Graph prepared by Fern.</p></div>",
     "<aside><p class='author'>Graph prepared by Fern.</p></aside><a class='username'>Wren Baker</a> <time>May 3, 2024</time>"].each do |header|
      html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><h1>Staff availability</h1><div class='post' id='p87'><div class='inner'>" \
             "<dl class='postprofile' id='profile87'><dt><a href='/members/72'>Wren Baker</a></dt><dd class='profile-custom-field profile-date_signed'>Signed April 27, 2024</dd></dl>" \
             "<div class='col postbody'>#{header}<p>We checked the pressure at dawn and at noon.</p></div><div class='col revision'><time>Last edited May 6, 2024</time></div></div></div></body></html>"
      Nokodown.to_markdown(html, url: "https://example.com/threads/starter").should include("**Wren Baker** · Signed April 27, 2024"), header
    end
  end

  it "keeps an uploader whose non-ASCII CURIE prefix binds another directory" do
    html = "<!doctype html><html><head><meta charset='utf-8'><meta name='generator' content='phpBB'></head><body><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p><div>" \
           "<div class='postprofile'><b class='username' typeof='foaf:Person' prefix='mémbre: https://uploads.example/members/' about='[mémbre:wren]'><span property='foaf:name'>Wren Baker</span></b>" \
           "<a href='mailto:uploader@example.com'>uploader@example.com</a></div><div class='col postbody'><span typeof='foaf:Person' prefix='mémbre: https://forum.example/users/' about='[mémbre:wren]'>" \
           "<span class='username' property='foaf:name'>Wren Baker</span></span> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div>" \
           "<div class='col revision'><time>Last edited May 6, 2024</time></div></div></body></html>"
    Nokodown.to_markdown(html, url: "https://example.com/threads/starter").should include("submitted by\n\n**Wren Baker**\n\n**Wren Baker** · May 3, 2024")

    ["", " resource=''"].each do |resource|
      html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p><div>" \
             "<div class='postprofile'><span typeof='foaf:Person' prefix='account: https://example.com/board/people/' about='[account:wren]' vocab='http://xmlns.com/foaf/0.1/'>" \
             "<span rel='foaf:knows'#{resource}><b property='foaf:name' class='username'>Wren Baker</b></span></span><a href='mailto:uploader@example.com'>uploader@example.com</a></div>" \
             "<div class='col postbody'><a class='username' href='https://example.com/board/people/wren'>Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div>" \
             "<div class='col revision'><time>Last edited May 6, 2024</time></div></div></body></html>"
      Nokodown.to_markdown(html, url: "https://example.com/threads/starter").should include("submitted by\n\n**Wren Baker**\n\n**Wren Baker** · May 3, 2024"), resource
    end
  end

  it "keeps an uploader beside a post whose author link sits next to its plain name" do
    ["<a rel='author' aria-label='Posting member profile' href='/members/72'><img src='/avatar72.jpg'></a><span class='username'>Wren Baker</span>",
     "<span class='username'>Wren Baker</span><a rel='author' aria-label='Posting member profile' href='/members/72'><span class='sr-only'>Author profile</span></a>"].each do |byline|
      html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p><div>" \
             "<div class='postprofile'><span class='username'>Wren Baker</span><a rel='author' href='/members/92'>Forum profile</a></div>" \
             "<div class='col postbody'><span class='post-byline'>#{byline}</span> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div>" \
             "<div class='col revision'><time>Last edited May 6, 2024</time></div></div></body></html>"
      Nokodown.to_markdown(html, url: "https://example.com/threads/starter").should include("submitted by\n\n**Wren Baker**\n\n**Wren Baker** · May 3, 2024"), byline
    end
  end

  it "keeps an uploader beside a post whose author mark holds a paragraph or a dated label" do
    ["<div itemprop='author' itemscope itemtype='https://schema.org/Person'><p><b class='username' itemprop='name'>Wren Baker</b></p></div>",
     "<div itemprop='author' itemscope itemtype='https://schema.org/Person'><b class='username' itemprop='name'>Wren Baker</b><p></p></div>",
     "<span itemprop='author'><span class='username'>Wren Baker</span><small><p>North lab</p></small></span>",
     "<span rel='author'><span class='username'>Wren Baker</span><small>Member since <time datetime='2019'>2019</time></small></span>"].each do |byline|
      html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p><div>" \
             "<div class='postprofile'><b class='username'>Wren Baker</b><a href='mailto:wren@example.org'>Email uploader</a></div>" \
             "<div class='col postbody'>#{byline} <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div>" \
             "<div class='col revision'><time>Last edited May 6, 2024</time></div></div></body></html>"
      Nokodown.to_markdown(html, url: "https://example.com/threads/starter").should include("submitted by\n\n**Wren Baker**\n\n"), byline
    end
  end

  it "keeps an uploader whose numbered panel links another member's profile than the post's id" do
    [["./memberlist.php?mode=viewprofile&amp;u=92", "data-member-id='72'", true],
     ["/members/92", "data-user-id='72'", true],
     ["./memberlist.php?mode=viewprofile&amp;u=72", "data-member-id='72'", false]].each do |href, id, kept|
      html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p>" \
             "<div class='post' id='p3'><div class='inner'><dl class='postprofile' id='profile3'><dt><span class='username'>Wren Baker</span>" \
             "<a rel='author' href='#{href}'>Forum profile</a></dt></dl><div class='col postbody'><b class='username' #{id}>Wren Baker</b> <time>May 3, 2024</time>" \
             "<p>We checked the pressure at dawn and at noon.</p></div><div class='col revision'><time>Last edited May 6, 2024</time></div></div></div></body></html>"
      markdown = Nokodown.to_markdown(html, url: "https://example.com/threads/starter")
      markdown.scan("**Wren Baker**").size.should eq(kept ? 2 : 1), href
    end
  end

  it "keeps an uploader beside a post whose author links or Person id disagree with the panel's" do
    ["<a rel='author' aria-label='Posting member profile' href='/members/92'><img src='/avatar72.jpg'></a><span class='username' typeof='foaf:Person' about='/members/72'>Wren Baker</span>",
     "<a rel='author' aria-label='Posting member profile' href='/members/92'><img src='/avatar72.jpg'></a><span class='username' itemscope itemtype='https://schema.org/Person' itemid='/members/72'>Wren Baker</span>",
     "<a rel='author' href='/members/72'><img src='/avatar72.jpg'></a><a rel='author' href='https://example.com/members/72'><img src='/a.jpg' alt=''></a><span class='username'>Wren Baker</span>",
     "<a rel='author' href='/members/72'><img src='/avatar72.jpg'></a><a rel='author' href='/members/72?view=compact'><img src='/a.jpg' alt=''></a><span class='username'>Wren Baker</span>"].each do |byline|
      html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p><div>" \
             "<div class='postprofile'><span class='username'>Wren Baker</span><a rel='author' href='/members/92'>Forum profile</a></div>" \
             "<div class='col postbody'><span class='post-byline'>#{byline}</span> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div>" \
             "<div class='col revision'><time>Last edited May 6, 2024</time></div></div></body></html>"
      Nokodown.to_markdown(html, url: "https://example.com/threads/starter").should include("submitted by\n\n**Wren Baker**\n\n**Wren Baker** · May 3, 2024"), byline
    end
  end

  it "keeps an uploader whose panel relates the name to another member under a vocab" do
    html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p><div>" \
           "<div class='postprofile'><span typeof='foaf:Person' about='/members/72'><span rel='knows' vocab='http://xmlns.com/foaf/0.1/' resource='/members/92'>" \
           "<span property='foaf:name' class='username'>Wren Baker</span></span></span><a href='mailto:uploader@example.com'>uploader@example.com</a></div>" \
           "<div class='col postbody'><a class='username' href='/members/72'>Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div>" \
           "<div class='col revision'><time>Last edited May 6, 2024</time></div></div></body></html>"
    Nokodown.to_markdown(html, url: "https://example.com/threads/starter").should include("submitted by\n\n**Wren Baker**\n\n**Wren Baker** · May 3, 2024")
  end

  it "reads a panel's member number through escapes, Invision slugs and a website's document id" do
    [["<a rel='author' href='./memberlist.php?mode=viewprofile&amp;u=92'>Forum profile</a></dt><dd class='profile-website'><a href='https://field.example/paper?id=72'>Website</a></dd>", 2],
     ["<a rel='author' href='./memberlist.php?mode=viewprofile&amp;u=%39%32'>Forum profile</a></dt>", 2],
     ["<a rel='author' href='/profile/92-wren-baker/'>Forum profile</a></dt>", 2],
     ["<a rel='author' href='member.php?92-Wren-Baker'>Forum profile</a></dt>", 2],
     ["<a rel='author' href='/?author=92'>Forum profile</a></dt>", 2],
     ["<a rel='author' href='/directory?member_number=92'>Forum profile</a></dt>", 2],
     ["<a rel='author' href='/profile/wren/u/92'>Forum profile</a></dt>", 2],
     ["<a rel='author' href='/profile/92-wren/?ref=search%26u%3D72'>Forum profile</a></dt>", 2],
     ["<a rel='author' href='/profile/92-wren/?ref=foo%3Buser_no%3D72'>Forum profile</a></dt>", 2],
     ["<a rel='author' href='/directory?id=92&amp;return=/members/72'>Forum profile</a></dt>", 2],
     ["<a rel='author' href='/directory?id=92&amp;return=%2Fmembers%2F72'>Forum profile</a></dt>", 2],
     ["<a rel='author' href='/directory#/users/92'>Forum profile</a></dt>", 2],
     ["<a rel='author' href='/directory#!/members/wren.92'>Forum profile</a></dt>", 2],
     ["<a rel='author' href='/index.php?/profile/92-wren/'>Forum profile</a></dt>", 2],
     ["<a rel='author' href='/index.php?rest_route=/wp/v2/users/92'>Forum profile</a></dt>", 2],
     ["<a rel='author' href='/index.php?rest_route=%2Fwp%2Fv2%2Fusers%2F92&amp;context=embed'>Forum profile</a></dt>", 2],
     ["<a rel='author' href='./?q=user/92'>Forum profile</a></dt>", 2],
     ["<a rel='author' href='https://directory.example?q=user/92'>Forum profile</a></dt>", 2],
     ["<a rel='author' href='/directory?q=user/92'>Forum profile</a></dt>", 2],
     ["<a rel='author' href='https://directory.example/search/?q=user/92'>Forum profile</a></dt>", 2],
     ["<a rel='author' href='/search/?rest_route=/wp/v2/users/92'>Forum profile</a></dt>", 2],
     ["<a href='./memberlist.php?mode=viewprofile&amp;u=92'>Member details</a><a rel='author' href='/memberlist.php?q=user/72'>Search profile references</a></dt>", 2],
     ["<a href='./memberlist.php?mode=viewprofile&amp;u=92'>Member details</a><a rel='author' href='/items/browse?q=user/72'>Search profile references</a></dt>", 2],
     ["<a href='./memberlist.php?mode=viewprofile&amp;u=92'>Member details</a><a rel='author' href='/index.php?q=search/node/users/72'>Search profile references</a></dt>", 2],
     ["<a rel='author' href='user-92.html'>Forum profile</a></dt>", 2],
     ["<a rel='author' href='https://mybb.example/user-92.html'>Forum profile</a></dt>", 2],
     ["<a rel='author' href='/index.php?route=/users/72/archive/users/92'>Forum profile</a></dt>", 2],
     ["<a href='./memberlist.php?mode=viewprofile&amp;u=92'>Member details</a><a href='https://directory.example/search.php?q=user/72'>Search profile references</a></dt>", 2],
     ["<a href='./memberlist.php?mode=viewprofile&amp;u=92'>Member details</a><a href='https://github.com/search/?q=%2Fusers%2F72&amp;type=code'>Search profile references</a></dt>", 2],
     ["<a href='./memberlist.php?mode=viewprofile&amp;u=92'>Member details</a><a href='https://directory.example/search?route=user/72'>Search profile references</a></dt>", 2],
     ["<a rel='author' href='/profile/92-wren.72/'>Forum profile</a></dt>", 2],
     ["<a rel='author' href='/members/72-wren.92/'>Forum profile</a></dt>", 2],
     ["<a rel='author' href='/member/92-wren.72'>Forum profile</a></dt>", 2],
     ["<a rel='author' href='/member.php/92-Wren'>Forum profile</a></dt>", 2],
     ["<a rel='author' href='/index.php?q=pressure&amp;rest_route=/wp/v2/users/92'>Forum profile</a></dt>", 2],
     ["<a rel='author' href='/?route=summary&amp;q=user/92'>Forum profile</a></dt>", 2],
     ["<a rel='author' href='/directory#/profile/92-wren.72/'>Forum profile</a></dt>", 2],
     ["<a href='./memberlist.php?mode=viewprofile&amp;u=92'>Member details</a><a href='https://github.com/search?q=%2Fusers%2F72&amp;type=code'>Search profile references</a></dt>", 2],
     ["<a href='./memberlist.php?mode=viewprofile&amp;u=92'>Member details</a><a rel='author' href='https://discuss.example/all?q=user%2F72'><img src='/media/wren-avatar.png'>View profile photo</a></dt>", 2],
     ["<a href='./memberlist.php?mode=viewprofile&amp;u=92'>Member details</a><a rel='author' href='https://otherforum.example/member/user-72.html'><img src='/media/wren-avatar.png'>View profile photo</a></dt>", 2],
     ["<a href='./memberlist.php?mode=viewprofile&amp;u=92'>Member details</a><a href='/index.php?q=user/72'>Forum profile</a></dt>", 2],
     ["<a rel='author' href='/index.php?members/72-wren.92/'>Forum profile</a></dt>", 2],
     ["</dt><dd class='profile-contact'><a href='./ucp.php?i=pm&amp;mode=compose&amp;u=92'>Send private message</a></dd><dd class='profile-custom-field profile-phpbb_website'>" \
      "<strong>Website:</strong> <!-- m --><a class='postlink' href='https://journal.example/?author=72'>https://journal.example/?author=72</a><!-- m --></dd>", 2],
     ["<a rel='author' href='./memberlist.php?q=a#c&amp;u=92'>Forum profile</a></dt>", 2],
     ["<a rel='author' href='/forum/index.php?members/wren.92/'>Forum profile</a></dt>", 2],
     ["<a rel='author' href='members/wren.92/'>Forum profile</a></dt>", 2],
     ["<a rel='author' href='u/92'>Forum profile</a></dt>", 2],
     ["<a rel='author' href='member.php?92;view=profile'>Forum profile</a></dt>", 2],
     ["<a rel='author' href='/memberlist.php?return=/viewforum.php?u=72&amp;u=92'>Forum profile</a></dt>", 2],
     ["<a rel='author' href='/profile/92-wren/?return=/viewtopic.php?u=72'>Forum profile</a></dt>", 2],
     ["<a href='./memberlist.php?mode=viewprofile&amp;u=92'>Member details</a><a href='/download/avatar.php?id=72'><img src='/media/wren-avatar.png'></a></dt>", 2],
     ["<a href='./memberlist.php?mode=viewprofile&amp;u=92'>Member details</a><a href='/users/72/image/wren.png'><img src='/media/wren-avatar.png'></a></dt>", 2],
     ["<a href='./memberlist.php?mode=viewprofile&amp;u=92'>Member details</a><a href='/download/avatar.php?id=72'><img src='/media/wren-avatar.png'>View profile photo</a></dt>", 2],
     ["<a href='./memberlist.php?mode=viewprofile&amp;u=92'>Member details</a><a href='/download/avatar.php?id=72'>Profile photo</a></dt>", 2],
     ["<a rel='author' href='/staff/wren-baker'>Forum profile</a></dt><dd class='profile-contact'><a href='./ucp.php?i=pm&amp;mode=compose&amp;u=92'>Send private message</a>" \
      "<a href='./search.php?user=72'>See cited bibliography</a></dd>", 2],
     ["<a rel='author' href='/profile/72-wren-baker/'>Forum profile</a></dt>", 1]].each do |links, count|
      html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p>" \
             "<div class='post' id='p3'><div class='inner'><dl class='postprofile' id='profile3'><dt><span class='username'>Wren Baker</span>#{links}" \
             "</dl><div class='col postbody'><b class='username' data-member-id='72'>Wren Baker</b> <time>May 3, 2024</time>" \
             "<p>We checked the pressure at dawn and at noon.</p></div><div class='col revision'><time>Last edited May 6, 2024</time></div></div></div></body></html>"
      Nokodown.to_markdown(html, url: "https://example.com/threads/starter").scan("**Wren Baker**").size.should eq(count), links
    end
  end

  it "keeps an uploader beside a post holding another post's dated bookmark linked through the topic page" do
    ["<aside id='p57'><a class='post-title' rel='bookmark' href='./viewtopic.php?p=57#p57'>Original submission <time datetime='2024-04-27'>April 27</time></a></aside>",
     "<a rel='bookmark' id='p57' href='./viewtopic.php?p=57'>Original submission <time datetime='2024-04-27'>April 27</time></a>",
     "<a rel='bookmark' id='p57' href='./viewtopic.php?p=%35%37'>Original submission <time datetime='2024-04-27'>April 27</time></a>",
     "<a rel='bookmark' id='p57' href='/posts/57/?view=full'>Original submission <time datetime='2024-04-27'>April 27</time></a>",
     "<a rel='bookmark' id='p57' href='./viewtopic.php?p=57#reply'>Original submission <time datetime='2024-04-27'>April 27</time></a>",
     "<a rel='bookmark' id='p57' href='/topic/12-pressure/?do=findComment&amp;comment=57'>Original submission <time datetime='2024-04-27'>April 27</time></a>",
     "<a rel='bookmark' id='p57' href='/posts/57/'>Original submission <time datetime='2024-04-27'>April 27</time></a>"].each do |bookmark|
      html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p>" \
             "<div id='p3' class='card'><div class='card-body'><div class='row'><div class='postprofile' aria-label='Report uploader'><b itemprop='name'>Wren Baker</b></div>" \
             "<div class='col postbody'><a class='username'>Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p>#{bookmark}</div>" \
             "<div class='col revision'><time>Last edited May 6, 2024</time></div></div></div></div><h2>Original submission</h2>" \
             "<p>The pressure report was first circulated to the lab here.</p></body></html>"
      Nokodown.to_markdown(html, url: "https://example.com/threads/starter").should include("submitted by\n\n**Wren Baker**\n\n"), bookmark
    end
  end

  it "reads CURIE prefixes holding a middle dot, an undertie or a zero-width joiner as their own bindings" do
    ["col·lega", "mem‿ber", "mem\u200Cber", "\u200Dmember", "mem\u0387ber"].each do |prefix|
      html = "<!doctype html><html><head><meta charset='utf-8'><meta name='generator' content='phpBB'></head><body><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p><div>" \
             "<div class='postprofile'><b class='username' typeof='foaf:Person' prefix='#{prefix}: https://uploads.example/members/' about='[#{prefix}:wren]'>" \
             "<span property='foaf:name'>Wren Baker</span></b><a href='mailto:uploader@example.com'>uploader@example.com</a></div>" \
             "<div class='col postbody'><span typeof='foaf:Person' prefix='#{prefix}: https://forum.example/users/' about='[#{prefix}:wren]'>" \
             "<span class='username' property='foaf:name'>Wren Baker</span></span> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div>" \
             "<div class='col revision'><time>Last edited May 6, 2024</time></div></div></body></html>"
      Nokodown.to_markdown(html, url: "https://example.com/threads/starter").should include("submitted by\n\n**Wren Baker**\n\n"), prefix
    end
  end

  it "reads an uppercase author relation beside the posting name as its profile link" do
    ["AUTHOR", "nofollow AuThOr"].each do |rel|
      html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p><div>" \
             "<div class='postprofile'><span class='username'>Wren Baker</span><a rel='author' href='/members/92'>Forum profile</a></div>" \
             "<div class='col postbody'><span class='post-byline'><a rel='#{rel}' aria-label='Posting member profile' href='/members/72'><img src='/avatar72.jpg'></a>" \
             "<span class='username'>Wren Baker</span></span> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div>" \
             "<div class='col revision'><time>Last edited May 6, 2024</time></div></div></body></html>"
      Nokodown.to_markdown(html, url: "https://example.com/threads/starter").should include("submitted by\n\n**Wren Baker**\n\n**Wren Baker** · May 3, 2024"), rel
    end
  end

  it "reads a panel's member number from SMF routes and user_id parameters" do
    ["./index.php?action=profile;u=92", "/member.php?92-Wren-Baker", "./memberlist.php?mode=viewprofile&amp;user_id=92", "./memberlist.php?mode=viewprofile&amp;id=72&amp;u=92"].each do |href|
      html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p>" \
             "<div class='post' id='p3'><div class='inner'><dl class='postprofile' id='profile3'><dt><span class='username'>Wren Baker</span>" \
             "<a rel='author' href='#{href}'>Forum profile</a></dt></dl><div class='col postbody'><b class='username' data-member-id='72'>Wren Baker</b> <time>May 3, 2024</time>" \
             "<p>We checked the pressure at dawn and at noon.</p></div><div class='col revision'><time>Last edited May 6, 2024</time></div></div></div></body></html>"
      Nokodown.to_markdown(html, url: "https://example.com/threads/starter").scan("**Wren Baker**").size.should eq(2), href
    end
  end

  it "keeps an uploader beside a post holding another post's dated permalink as its own bookmark" do
    [%w[p57 ./viewtopic.php?p=57#p57], %w[p57 #p%35%37], ["p57", "./viewtopic.php?p=57#p57 "], %w[post57 showthread.php?p=57#post57],
     %w[p57 ./viewtopic.php?p=057], %w[p057 /posts/57/], %w[p003 https://archive.example/viewtopic.php?p=003]].each do |id, href|
      html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p>" \
             "<div id='p3' class='card'><div class='card-body'><div class='row'><div class='postprofile' aria-label='Report uploader'><b itemprop='name'>Wren Baker</b></div>" \
             "<div class='col postbody'><a class='username'>Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p>" \
             "<a rel='bookmark' id='#{id}' href='#{href}'>Original submission <time datetime='2024-04-27'>April 27</time></a></div>" \
             "<div class='col revision'><time>Last edited May 6, 2024</time></div></div></div></div><h2>Original submission</h2>" \
             "<p>The pressure report was first circulated to the lab here.</p></body></html>"
      Nokodown.to_markdown(html, url: "https://example.com/threads/starter").should include("submitted by\n\n**Wren Baker**\n\n"), href
    end

    link = "<a rel='bookmark' href='showthread.php?p=57#post57'>Original submission <time datetime='2024-04-27'>April 27</time></a>"
    [link.sub("<a ", "<a class='postcounter' name='post57' "), "<div id='post57'>#{link}</div>", "<div id='p57'>#{link}</div>", "<span id='post57'>#{link}</span>",
     "<div id='post57'>Originally #{link}</div>", "<div id='post57'><span>#57</span> #{link}</div>",
     "<span id='post57'>Original submission <a href='showthread.php?p=57#post57'><img src='/viewpost.gif' alt='View Post'></a></span>",
     "<span id='p57'><a href='showthread.php?p=57#post57'><img src='/x.png'></a>#{link}</span>",
     "<div id='post57'><a rel='bookmark' aria-label='Original submission' href='showthread.php?p=57#post57'><svg><path d='M0 0'></path></svg></a></div>",
     "<div id='post57'><a rel='bookmark' href='showthread.php?p=57#post57'><span class='sr-only'>Permalink to the original post</span></a> <time datetime='2024-04-27'>April 27</time></div>",
     "<div id='post57'>Original submission in the laboratory's public pressure report archive #{link}</div>",
     "<div id='post57'><a rel='bookmark' href='showthread.php?p=57#post57'>#57</a> <a rel='bookmark' href='showpost.php?p=57'><time datetime='2024-04-27'>April 27</time></a></div>",
     "<a name='pid57' id='pid57'></a><div class='float_right'><strong><a href='post-57.html#pid57' title='Source report'>#57</a></strong></div>",
     link.sub("<a ", "<a class='postcounter' name='post-57' ").sub("#post57", "#post-57"),
     link.sub("<a ", "<a class='postcounter' id='p3' name='post57' "),
     link.sub("<a ", "<a class='postcounter' name='post3' ").sub("showthread.php?p=57#post57", "https://archive.example/showthread.php?p=3#post3"),
     link.sub("<a ", "<a class='postcounter' name='post3' ").sub("showthread.php?p=57#post57", "https://example.com/archive/showthread.php?p=3#post3"),
     link.sub("<a ", "<a class='postcounter' name='post3' ").sub("showthread.php?p=57#post57", "/old/showthread.php?p=3#post3"),
     link.sub("<a ", "<a class='postcounter' id='post3' ").sub("showthread.php?p=57#post57", "https://archive.example/showthread.php?p=3")].each do |mark|
      html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p>" \
             "<div id='p3' class='card'><div class='card-body'><div class='row'><div class='postprofile' aria-label='Report uploader'><b itemprop='name'>Wren Baker</b></div>" \
             "<div class='col postbody'><a class='username'>Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p>#{mark}</div>" \
             "<div class='col revision'><time>Last edited May 6, 2024</time></div></div></div></div><h2>Original submission</h2>" \
             "<p>The pressure report was first circulated to the lab here.</p></body></html>"
      Nokodown.to_markdown(html, url: "https://example.com/threads/starter").should include("submitted by\n\n**Wren Baker**\n\n"), mark
      next unless mark.include?("archive.example")

      Nokodown.to_markdown(html).should include("submitted by\n\n**Wren Baker**\n\n"), mark
    end
  end

  it "keeps a signing date beside a theme's author line dated by microdata or followed by the post's time" do
    ["<h3><b class='username'>Wren Baker</b> <span itemprop='datePublished' content='2024-05-03'>May 3, 2024</span></h3><p class='author'>Graph prepared by Fern.</p>We checked the pressure at dawn and at noon.",
     "<h3>Graph availability</h3><p class='author'><a class='username'>Wren Baker</a> <small>Joined <time datetime='2019-04-04'>April 4, 2019</time></small></p> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p>",
     "<h3>Graph availability</h3><p class='author'><a class='username'>Wren Baker</a> <small>Joined <time datetime='2019-04-04'>April 4, 2019</time></small></p> <a class='posted-on' href='#p87'><time>May 3, 2024</time></a><p>We checked the pressure at dawn and at noon.</p>",
     "<h3>Graph availability</h3><p class='author'><a class='username'>Wren Baker</a> <small>Joined <time datetime='2019-04-04'>April 4, 2019</time></small></p> <a class='posted-on' href='#p87'><span>Posted </span><time>May 3, 2024</time></a><p>We checked the pressure at dawn and at noon.</p>",
     "<h3>Graph availability</h3><p class='author'><a class='username'>Wren Baker</a> <small>Joined <time datetime='2019-04-04'>April 4, 2019</time></small></p> <a class='posted-on' href='#p87'> <span>#87</span><time>May 3, 2024</time></a><p>We checked the pressure at dawn and at noon.</p>",
     "<h3>Graph availability</h3><p class='author'><a class='username'>Wren Baker</a> <small>Joined <time datetime='2019-04-04'>April 4, 2019</time></small></p> <a class='posted-on' href='#p87'><span>Originally published on </span><time>May 3, 2024</time></a><p>We checked the pressure at dawn and at noon.</p>",
     "<h3>Graph availability</h3><p class='author'><a class='username'>Wren Baker</a> <small>Joined <time datetime='2019-04-04'>April 4, 2019</time></small></p> <a class='posted-on' href='#p87'><span>Ursprünglich veröffentlicht am </span><time>May 3, 2024</time></a><p>We checked the pressure at dawn and at noon.</p>",
     "<h3>Graph availability</h3><p class='author'><a class='username'>Wren Baker</a> <small>Joined <time datetime='2019-04-04'>April 4, 2019</time></small></p> <div class='posted-on'><span>Posted </span><time>May 3, 2024</time></div><p>We checked the pressure at dawn and at noon.</p>",
     "<h3>Graph availability</h3><p class='author'><a class='username'>Wren Baker</a> <small>Joined <time datetime='2019-04-04'>April 4, 2019</time></small></p> <div class='post-date'>Posted <div><time datetime='2024-05-03'>May 3, 2024</time></div></div><p>We checked the pressure at dawn and at noon.</p>",
     "<h3>Graph availability</h3><p class='author'><a class='username'>Wren Baker</a> <small>Joined <time datetime='2019-04-04'>April 4, 2019</time></small></p> <header><p class='posted-on'>Posted <time datetime='2024-05-03'>May 3, 2024</time></p></header><p>We checked the pressure at dawn and at noon.</p>",
     "<h3>Graph availability</h3><p class='author'><a class='username'>Wren Baker</a> <small>Joined <time datetime='2019-04-04'>April 4, 2019</time></small></p> <div class='post-date'><div class='published'>Posted <time datetime='2024-05-03'>May 3, 2024</time></div></div><p>We checked the pressure at dawn and at noon.</p>",
     "<h3>Graph availability</h3><p class='author'><a class='username'>Wren Baker</a> <small>Joined <time datetime='2019-04-04'>April 4, 2019</time></small></p> <header><div class='content'>Posted <time>May 3, 2024</time></div></header><p>We checked the pressure at dawn and at noon.</p>",
     "<h3>Graph availability</h3><p class='author'><a class='username'>Wren Baker</a> <small>Joined <time datetime='2019-04-04'>April 4, 2019</time></small></p> <div class='content'>Posted <time datetime='2024-05-03'>May 3, 2024</time></div><p>We checked the pressure at dawn and at noon.</p>",
     "<h3>Graph availability</h3><p class='author'><a class='username'>Wren Baker</a> <small>Joined <time datetime='2019-04-04'>April 4, 2019</time></small></p> <div class='post-date'><p>Posted <time datetime='2024-05-03'>May 3, 2024</time></p><div>UTC</div></div><p>We checked the pressure at dawn and at noon.</p>",
     "<h3>Graph availability</h3><p class='author'><a class='username'>Wren Baker</a> <small>Joined <time datetime='2019-04-04'>April 4, 2019</time></small></p> <div class='post-date'><p>Posted <time datetime='2024-05-03'>May 3, 2024</time></p><div>CEST (UTC+2)</div></div><p>We checked the pressure at dawn and at noon.</p>",
     "<h3>Graph availability</h3><p class='author'><a class='username'>Wren Baker</a> <small>Joined <time datetime='2019-04-04'>April 4, 2019</time></small></p> <div class='post-date'><p>Posted <time datetime='2024-05-03'>May 3, 2024</time></p><div>Europe/Paris</div></div><p>We checked the pressure at dawn and at noon.</p>",
     "<h3>Graph availability</h3><p class='author'><a class='username'>Wren Baker</a> <small>Joined <time datetime='2019-04-04'>April 4, 2019</time></small></p> <div class='post-date'><p>Posted <time datetime='2024-05-03'>May 3, 2024</time></p><div>+02:00</div></div><p>We checked the pressure at dawn and at noon.</p>",
     "<h3>Graph availability</h3><p class='author'><a class='username'>Wren Baker</a> <small>Joined <time datetime='2019-04-04'>April 4, 2019</time></small></p> <div class='post-date'><p>Posted <time datetime='2024-05-03'>May 3, 2024</time></p><div class='timezone'>Z</div></div><p>We checked the pressure at dawn and at noon.</p>",
     "<h3>Graph availability</h3><p class='author'><a class='username'>Wren Baker</a> <small>Joined <time datetime='2019-04-04'>April 4, 2019</time></small></p> <div class='post-date'><p>Posted <time datetime='2024-05-03'>May 3, 2024</time></p><div class='timezone'>U.T.C.</div></div><p>We checked the pressure at dawn and at noon.</p>",
     "<h3>Graph availability</h3><p class='author'><a class='username'>Wren Baker</a> <small>Joined <time datetime='2019-04-04'>April 4, 2019</time></small></p> <div class='post-date'><p>Posted <time datetime='2024-05-03'>May 3, 2024</time></p><div class='timezone'>Eastern Daylight Time</div></div><p>We checked the pressure at dawn and at noon.</p>",
     "<h3>Graph availability</h3><p class='author'><a class='username'>Wren Baker</a> <small>Joined <time datetime='2019-04-04'>April 4, 2019</time></small></p> <div class='post-date'><p>Posted <time datetime='2024-05-03'>May 3, 2024</time></p><div class='timezone'>local time</div></div><p>We checked the pressure at dawn and at noon.</p>",
     "<h3>Graph availability</h3><p class='author'><a class='username'>Wren Baker</a> <small>Joined <time datetime='2019-04-04'>April 4, 2019</time></small></p> <div class='post-date'><p>Posted <time datetime='2024-05-03'>May 3, 2024</time></p><div class='timezone'>Time zone: UTC</div></div><p>We checked the pressure at dawn and at noon.</p>",
     "<h3>Graph availability</h3><p class='author'><a class='username'>Wren Baker</a> <small>Joined <time datetime='2019-04-04'>April 4, 2019</time></small></p> <div class='post-date'><p>Posted <time datetime='2024-05-03'>May 3, 2024</time></p><div class='timezone'>America/New_York</div></div><p>We checked the pressure at dawn and at noon.</p>",
     "<h3>Graph availability</h3><p class='author'><a class='username'>Wren Baker</a> <small>Joined <time datetime='2019-04-04'>April 4, 2019</time></small></p> <header><div class='icon'><svg><path d='M0 0'></path></svg></div><p class='posted-on'>Posted <time datetime='2024-05-03'>May 3, 2024</time></p></header><p>We checked the pressure at dawn and at noon.</p>",
     "<h3>Graph availability</h3><p class='author'><a class='username'>Wren Baker</a> <small>Joined <time datetime='2019-04-04'>April 4, 2019</time></small></p> <span itemprop='datePublished' content='2024-05-03'>May 3, 2024</span><p>We checked the pressure at dawn and at noon.</p>"].each do |body|
      html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><h1>Staff availability</h1><div class='post' id='p87'><div class='inner'>" \
             "<dl class='postprofile' id='profile87'><dt><a href='/members/72'>Wren Baker</a></dt><dd class='profile-custom-field profile-date_signed'>Signed April 27, 2024</dd></dl>" \
             "<div class='col postbody'>#{body}</div><div class='col revision'><time>Last edited May 6, 2024</time></div></div></div></body></html>"
      Nokodown.to_markdown(html, url: "https://example.com/threads/starter").should include("Signed April 27, 2024"), body
    end
  end

  it "keeps an uploader whose number differs from the post's author links, avatar pages or route parameters" do
    profile = ->(links) { "<dl class='postprofile' id='profile3'><dt><span class='username'>Wren Baker</span>#{links}</dt></dl>" }
    byline = "<b class='username' data-member-id='72'>Wren Baker</b>"
    [[profile.call("<a rel='author' href='./index.php?action=profile;u=92'>Forum profile</a>"),
      "<span class='post-byline'><a rel='author' href='./index.php?action=profile;u=92'><img src='/a.jpg'></a><a rel='author' href='./index.php?action=profile;u=72'><img src='/b.jpg'></a><span class='username' data-member-id='72'>Wren Baker</span></span>"],
     [profile.call("<a rel='author' href='/members/92'>Forum profile</a>"),
      "<span class='post-byline'><a rel='author' href='/members/92'><img src='/a.jpg'></a><a rel='author' href='https://uploads.example/members/92'><img src='/b.jpg'></a><span class='username' data-member-id='72'>Wren Baker</span></span>"],
     [profile.call("<a rel='author' href='./index.php?action=profile;u=92'>Forum profile</a>"),
      "<span class='post-byline'><a rel='author' href='./index.php?action=profile;u=72'><img src='/a.jpg'></a><a rel='author' href='./index.php?action=profile;u=92'><img src='/b.jpg'></a><span class='username'>Wren Baker</span></span>"],
     [profile.call("<a href='./memberlist.php?mode=viewprofile&amp;u=92'>Member details</a><a href='/media/wren-avatar.png'><img src='/media/wren-avatar.png'></a>"), byline],
     [profile.call("<a href='./memberlist.php?mode=viewprofile&amp;u=92'>Member details</a><a href='/users/72/photos/wren.avif'><img src='/media/wren-avatar.png'>View profile photo</a>"), byline],
     [profile.call("<a href='./memberlist.php?mode=viewprofile&amp;u=92'>Member details</a><a href='/users/72/photos/wren.jxl'><img src='/media/wren-avatar.png'>View profile photo</a>"), byline],
     [profile.call("<a rel='author' href='/profile/92-wren-baker/?id=72'>Forum profile</a>"), byline],
     [profile.call("<a rel='author' href='/profile/92-wren-baker/#?id=72'>Forum profile</a>"), byline],
     [profile.call("<a rel='author' href='/member.php?92-wren-baker&amp;id=72'>Forum profile</a>"), byline]].each do |panel, name|
      html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p>" \
             "<div class='post' id='p3'><div class='inner'>#{panel}<div class='col postbody'>#{name} <time>May 3, 2024</time>" \
             "<p>We checked the pressure at dawn and at noon.</p></div><div class='col revision'><time>Last edited May 6, 2024</time></div></div></div></body></html>"
      Nokodown.to_markdown(html, url: "https://example.com/threads/starter").should include("submitted by\n\n**Wren Baker**\n\n**Wren Baker** · May 3, 2024"), panel
    end
  end

  it "keeps an uploader whose profile link the post's source cites beside another forum's or directory entry's" do
    [%w[https://uploads.example/members/72 https://forum.example/members/72],
     %w[/archive/?author=72 /community/?author=72],
     %w[/archive/members/72 /community/members/72],
     %w[/people?name=wren-baker /people?name=wren-lab],
     %w[/staff#wren-baker /staff#wren-lab]].each do |source, poster|
      html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p><div>" \
             "<div class='postprofile'><span class='username'>Wren Baker</span><a rel='author' href='#{source}'>Forum profile</a></div>" \
             "<div class='col postbody'><span class='post-byline'><cite>Source: <a rel='AUTHOR' href='#{source}'>original author</a></cite>" \
             "<a rel='author' aria-label='Posting member profile' href='#{poster}'><img src='/avatar72.jpg' alt=''></a><span class='username'>Wren Baker</span></span> " \
             "<time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div>" \
             "<div class='col revision'><time>Last edited May 6, 2024</time></div></div></body></html>"
      Nokodown.to_markdown(html, url: "https://example.com/threads/starter").should include("submitted by\n\n**Wren Baker**\n\n**Wren Baker** · May 3, 2024"), poster
    end
  end

  it "keeps an uploader whose profile the post's byline sets beside a cited posting account's or another installation's" do
    html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p><div>" \
           "<div class='postprofile'><span class='username'>Wren Baker</span><a rel='author' href='/directory/members/92'>Forum profile</a></div>" \
           "<div class='col postbody'><span class='post-byline'><a rel='author' href='/directory/members/92' aria-label='Original uploader profile'><img src='/a.jpg'></a>" \
           "<cite itemprop='author'><a rel='author' href='/directory/members/72' aria-label='Posting account profile'><img src='/b.jpg'></a></cite><span class='username'>Wren Baker</span></span> " \
           "<time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div>" \
           "<div class='col revision'><time>Last edited May 6, 2024</time></div></div></body></html>"
    Nokodown.to_markdown(html, url: "https://example.com/threads/starter").should include("submitted by\n\n**Wren Baker**\n\n**Wren Baker** · May 3, 2024")

    avatar = "<a rel='author' aria-label='Posting member profile' href='/community/memberlist.php?mode=viewprofile&amp;u=72'><img src='/avatar72.jpg' alt=''></a>"
    ["<cite class='fn'>#{avatar}<span class='username'>Wren Baker</span></cite>", "<cite class='fn'>#{avatar}</cite><span class='username'>Wren Baker</span>",
     "<cite class='fn'><cite itemprop='author'>#{avatar}</cite><span class='username'>Wren Baker</span></cite>", "<cite class='username'>#{avatar}Wren Baker</cite>",
     "<cite><span>Original source: <a rel='author' href='/archive/memberlist.php?mode=viewprofile&amp;u=92' aria-label='Original uploader profile'><img src='/source.jpg' alt=''></a></span> " \
     "<span class='username' itemprop='author'>Wren Baker</span></cite>",
     "<cite class='post-byline'><span>Source: <a rel='AUTHOR' href='/archive/memberlist.php?mode=viewprofile&amp;u=92'>original author</a></span>#{avatar}<span class='username'>Wren Baker</span></cite>",
     "<cite class='post-source' aria-label='Original uploader'><a rel='author' href='/archive/memberlist.php?mode=viewprofile&amp;u=92'><img src='/source.jpg' alt=''></a></cite><span class='username' itemprop='author'>Wren Baker</span>",
     "<cite><a rel='author' title='Original uploader' href='/archive/memberlist.php?mode=viewprofile&amp;u=92'><img src='/source.jpg' alt=''></a></cite><span class='username' itemprop='author'>Wren Baker</span>",
     "<span id='origin-label'>Original submitter</span><cite aria-labelledby='origin-label'><a rel='author' href='/archive/memberlist.php?mode=viewprofile&amp;u=92'><img src='/source.jpg' alt=''></a></cite><span class='username' itemprop='author'>Wren Baker</span>",
     "<span id='origin-note'>Original uploader</span><cite><a rel='author' aria-describedby='origin-note' href='/archive/memberlist.php?mode=viewprofile&amp;u=92'><img src='/source.jpg' alt=''></a></cite><span class='username' itemprop='author'>Wren Baker</span>",
     "<cite aria-description='Original uploader'><a rel='author' href='/archive/memberlist.php?mode=viewprofile&amp;u=92'><img src='/source.jpg' alt=''></a></cite><span class='username' itemprop='author'>Wren Baker</span>",
     "<cite><a rel='author' href='/archive/memberlist.php?mode=viewprofile&amp;u=92'><img src='/source.jpg' alt='' title='Original uploader'></a></cite><span class='username' itemprop='author'>Wren Baker</span>",
     "<cite><a rel='author' aria-label='Original uploader' href='/archive/memberlist.php?mode=viewprofile&amp;u=92'><svg aria-hidden='true'><use href='#source'></use></svg></a></cite><span class='username' itemprop='author'>Wren Baker</span>"].each do |byline|
      html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><a href='/pressure.pdf'>Pressure report</a> submitted by<div>" \
             "<div class='postprofile'><span class='username'>Wren Baker</span><a rel='author' href='/archive/memberlist.php?mode=viewprofile&amp;u=92'>Forum profile</a></div>" \
             "<div class='col postbody'><span class='post-byline'>#{byline}</span> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div>" \
             "<div class='col revision'><time>Last edited May 6, 2024</time></div></div></body></html>"
      Nokodown.to_markdown(html, url: "https://example.com/threads/starter").should include("submitted by\n\n**Wren Baker**\n\n**Wren Baker** · May 3, 2024"), byline
    end

    [%w[/archive/?author=72 /community/?author=72],
     %w[/members/archive/?author=72 /members/community/?author=72],
     %w[/members/archive/members/72 /members/community/members/72],
     %w[/profile/archive/memberlist.php?u=72 /profile/community/memberlist.php?u=72],
     %w[/apps/school.php/archive/memberlist.php?u=72 /apps/laboratory.php/archive/memberlist.php?u=72],
     %w[/index.php?route=/assembly/users/72 /index.php?route=/workshop/users/72],
     %w[/app/assembly.php?u=72 /app/workshop.php?u=72],
     %w[/app/assembly.php/members/72 /app/workshop.php/members/72],
     %w[/app/portal.php/memberlist.php?u=72 /app/board.php/memberlist.php?u=72],
     %w[/boards/current.dev?author=72 /boards/legacy.dev?author=72],
     %w[/boards/3.2?author=72 /boards/3.3?author=72],
     %w[/boards/3.2?route=/users/72 /boards/3.3?route=/users/72],
     %w[/users/314/archive/memberlist.php?u=72 /users/315/community/memberlist.php?u=72],
     %w[/boards/3.2/members/wren.72/ /boards/3.3/members/wren.72/],
     %w[/community/archive.2023/u/72 /community/archive.2024/u/72],
     %w[/directory#/archive/users/72 /directory#/community/users/72]].each do |source, other|
      html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p><div>" \
             "<div class='postprofile'><span class='username'>Wren Baker</span><a rel='author' href='#{source}'>Forum profile</a></div>" \
             "<div class='col postbody'><span class='post-byline'><a rel='author' href='#{source}' aria-label='Profile'><img src='/a.jpg'></a>" \
             "<a rel='author' href='#{other}' aria-label='Alternate profile'><img src='/b.jpg'></a><span class='username' data-member-id='72'>Wren Baker</span></span> " \
             "<time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div>" \
             "<div class='col revision'><time>Last edited May 6, 2024</time></div></div></body></html>"
      Nokodown.to_markdown(html, url: "https://example.com/threads/starter").should include("submitted by\n\n**Wren Baker**\n\n**Wren Baker** · May 3, 2024"), other
    end
  end

  it "drops a duplicate name whose profile aliases spell one board's member through its script or escapes" do
    [%w[/community/index.php?/profile/72-wren/ /community/index.php/profile/72-wren/],
     %w[/community/index.php?u=72 /community/app.php/u/72],
     %w[/community/%6dembers/72 /community/members/72]].each do |profile, alias_href|
      html = "<!doctype html><meta name='generator' content='XenForo'><title>Starter</title><main><article class='message'><div class='user-info'>" \
             "<a class='username' href='#{profile}'>Wren</a></div><header><span class='byline'><a href='#{profile}' rel='author' aria-label='Profile'><img src='/avatar.png'></a>" \
             "<a href='#{alias_href}' aria-label='Profile photo' rel='author'><img src='/photo.png'></a><span class='username'>Wren</span></span> <time datetime='2024-05-03'>May 3, 2024</time></header>" \
             "<p>The starter doubled in volume overnight after its second feeding on the kitchen counter.</p></article><article class='message'><header>" \
             "<a class='username' href='/members/fern'>Fern</a> <time datetime='2024-05-05'>May 5, 2024</time></header><p>A second feeding in a clean jar helped mine recover overnight too.</p></article></main>"
      Nokodown.to_markdown(html, url: "https://example.com/threads/starter").scan("**Wren**").size.should eq(1), alias_href
    end
  end

  it "keeps an uploader whose unnumbered profile the post's source cites beside the post's account id" do
    ["", "<a href='./ucp.php?i=pm&amp;mode=compose&amp;u=92'>Send private message</a>"].each do |pm|
      html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p><div>" \
             "<div class='postprofile'><span class='username'>Wren Baker</span><a rel='author' href='/staff/wren-baker'>Forum profile</a>#{pm}</div>" \
             "<div class='col postbody'><span class='post-byline'><cite>Source: <a rel='AUTHOR' href='/staff/wren-baker'>original author</a></cite>" \
             "<span class='username' data-member-id='72'>Wren Baker</span></span> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div>" \
             "<div class='col revision'><time>Last edited May 6, 2024</time></div></div></body></html>"
      Nokodown.to_markdown(html, url: "https://example.com/threads/starter").should include("submitted by\n\n**Wren Baker**\n\n**Wren Baker** · May 3, 2024"), pm
    end
  end

  it "keeps an uploader whose panel numbers another member beside a post's account id and matching profile link" do
    ["<a href='./ucp.php?i=pm&amp;mode=compose&amp;u=92'>Send private message</a>",
     "<a href='./memberlist.php?mode=viewprofile&amp;u=92'>Member details</a>",
     "<a href='./search.php?author_id=92'>Find posts by this member</a>"].each do |link|
      html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><a href='/pressure.pdf'>Pressure report</a> submitted by<div class='post' id='p3'><div class='inner'>" \
             "<dl class='postprofile' id='profile3'><dt><span class='username'>Wren Baker</span></dt><dd class='profile-contact'>#{link}</dd></dl>" \
             "<div class='col postbody'><a class='username' data-member-id='72' href='/members/72'>Wren Baker</a> <time>May 3, 2024</time>" \
             "<p>We checked the pressure at dawn and at noon.</p></div><div class='col revision'><time>Last edited May 6, 2024</time></div></div></div></body></html>"
      Nokodown.to_markdown(html, url: "https://example.com/threads/starter").should include("submitted by\n\n**Wren Baker**\n\n**Wren Baker** · May 3, 2024"), link
    end
  end

  it "keeps an uploader whose panel relates the name to one CURIE spelling under another binding" do
    html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p><div>" \
           "<div class='postprofile'><span typeof='foaf:Person' prefix='account: https://example.com/board/people/' about='[account:wren]' vocab='http://xmlns.com/foaf/0.1/'>" \
           "<span rel='knows' prefix='account: https://example.com/uploads/people/' resource='[account:wren]'><b property='foaf:name' class='username'>Wren Baker</b></span></span>" \
           "<a href='mailto:uploader@example.com'>uploader@example.com</a></div>" \
           "<div class='col postbody'><a class='username' href='https://example.com/board/people/wren'>Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div>" \
           "<div class='col revision'><time>Last edited May 6, 2024</time></div></div></body></html>"
    Nokodown.to_markdown(html, url: "https://example.com/threads/starter").should include("submitted by\n\n**Wren Baker**\n\n**Wren Baker** · May 3, 2024")
  end

  it "reads a router's route only where it routes, and an escaped or searched one only to doubt the panel" do
    [
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/index.php?q=user%2F92"><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a href="./memberlist.php?mode=viewprofile&amp;u=92">Member details</a><a rel="author" href="/all?q=user/72"><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a href="./memberlist.php?mode=viewprofile&amp;u=92">Member details</a><a rel="author" href="/search.php?rest_route=/wp/v2/users/72"><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="https://directory.example/department/index.php?q=user%2F92">Forum profile</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a href="./memberlist.php?mode=viewprofile&amp;u=92">Member details</a><a rel="author" href="/search/?q=user/72&amp;type=posts">Find my reports mentioning user/72</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps a signing date beside a posting date with a legacy, bracketed or spelled-out time zone" do
    [
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><h1>Staff availability</h1><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div>Etc/GMT+11</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        # Staff availability

        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><h1>Staff availability</h1><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div>UTC+05:30 (India)</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        # Staff availability

        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><h1>Staff availability</h1><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div>Central European Summer Time (CEST)</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        # Staff availability

        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        Central European Summer Time (CEST)

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div class="timezone">Etc/GMT+5</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps an uploader beside another post's bookmark given by an icon, an empty named anchor or an underscored id" do
    [
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p><span id="post57"><a href="showthread.php?p=57#post57" aria-label="Original submission"><svg viewBox="0 0 16 16"><path d="M1 0"/></svg></a><a href="#toolbar"></a></span></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div><h2>Original submission</h2>The pressure report was first circulated to the lab here.</body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024

        ## Original submission

        The pressure report was first circulated to the lab here.
        MARKDOWN
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p><a name="pid57"></a><div class="float_right"><strong><a href="/archive/thread-4-post-57.html#pid57">#57</a></strong></div></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div><h2>Original submission</h2>The pressure report was first circulated to the lab here.</body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        **[#57](https://example.com/archive/thread-4-post-57.html#pid57)**

        Last edited May 6, 2024

        ## Original submission

        The pressure report was first circulated to the lab here.
        MARKDOWN
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p><span id="post_57"><a href="showthread.php?p=57#post_57">Original submission</a></span></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div><h2>Original submission</h2>The pressure report was first circulated to the lab here.</body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        [Original submission](https://example.com/threads/showthread.php?p=57#post_57)

        Last edited May 6, 2024

        ## Original submission

        The pressure report was first circulated to the lab here.
        MARKDOWN
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>The report was posted today.</p><span id="post57"><a rel="bookmark" href="showthread.php?p=57#post57">Original submission</a><a rel="attachment" href="/pressure.pdf" aria-label="Download original PDF"><img src="/pdf.png" alt="PDF"></a></span></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original submission](https://example.com/threads/showthread.php?p=57#post57)

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>The report was posted today.</p><a name="pid57"></a><a rel="bookmark" href="post-57.html#pid57">Original submission</a></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original submission](https://example.com/threads/post-57.html#pid57)

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps an uploader beside a counter linking to a board in a folder below the page's" do
    [
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p><a name="post3" href="/threads/archive/showthread.php?p=3#post3"><time>April 27</time></a></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div><h2>Original submission</h2>The pressure report was first circulated to the lab here.</body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        [April 27](https://example.com/threads/archive/showthread.php?p=3#post3)

        Last edited May 6, 2024

        ## Original submission

        The pressure report was first circulated to the lab here.
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>The report was posted today.</p><a name="post3" rel="bookmark" href="https://example.com/board/archive/showthread.php?p=3#post3">Original submission on the retired board <time datetime="2024-04-27">April 27</time></a></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original submission on the retired board April 27](https://example.com/board/archive/showthread.php?p=3#post3)

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>The report was posted today.</p><a name="post3" rel="bookmark" href="https://example.com/archive/showthread.php?p=3#post3">University archive (2003) <time datetime="2024-04-27">April 27</time></a></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [University archive (2003) April 27](https://example.com/archive/showthread.php?p=3#post3)

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "drops the poster's duplicate name beside a page counter whose links carry its number as a page" do
    [
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!doctype html><meta name="generator" content="XenForo"><title>Starter</title><main><article class="message" id="p3"><div class="user-info"><a class="username" href="/members/72">Wren</a></div><header><span class="byline"><cite ><a href="/members/72" rel="author" ><img src="/avatar.png" alt="View Wren’s profile"></a></cite><span class="username">Wren</span></span> <time datetime="2024-05-03">May 3, 2024</time></header><p>The starter doubled in volume overnight after its second feeding on the kitchen counter.</p><span id="post57"><a href="?page=57">Page 57</a></span></article><article class="message"><header><a class="username" href="/members/fern">Fern</a> <time datetime="2024-05-05">May 5, 2024</time></header><p>A second feeding in a clean jar helped mine recover overnight too.</p></article></main>
        HTML
        # Starter

        **Wren** · May 3, 2024

        The starter doubled in volume overnight after its second feeding on the kitchen counter.

        [Page 57](https://example.com/threads/starter?page=57)

        **Fern** · May 5, 2024

        A second feeding in a clean jar helped mine recover overnight too.
        MARKDOWN
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!doctype html><meta name="generator" content="XenForo"><title>Starter</title><main><article class="message" id="p3"><div class="user-info"><a class="username" href="/members/72">Wren</a></div><header><span class="byline"><cite ><a href="/members/72" rel="author" ><img src="/avatar.png" alt="View Wren’s profile"></a></cite><span class="username">Wren</span></span> <time datetime="2024-05-03">May 3, 2024</time></header><p>The starter doubled in volume overnight after its second feeding on the kitchen counter.</p><span id="post57"><a href="?page=57">Page 57</a> <a href="?page=57&amp;format=print">Print page</a></span></article><article class="message"><header><a class="username" href="/members/fern">Fern</a> <time datetime="2024-05-05">May 5, 2024</time></header><p>A second feeding in a clean jar helped mine recover overnight too.</p></article></main>
        HTML
        # Starter

        **Wren** · May 3, 2024

        The starter doubled in volume overnight after its second feeding on the kitchen counter.

        [Page 57](https://example.com/threads/starter?page=57) [Print page](https://example.com/threads/starter?page=57&format=print)

        **Fern** · May 5, 2024

        A second feeding in a clean jar helped mine recover overnight too.
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps an uploader whose profile is on another board on this host, or on a named host without the page's URL" do
    [
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a href="./memberlist.php?mode=viewprofile&amp;u=92">Member details</a><a rel="author" href="https://example.com/archive/user-72.html"><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', nil, <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a href="./memberlist.php?mode=viewprofile&amp;u=92">Member details</a><a rel="author" href="https://otherforum.example/member/user-72.html"><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a href="./memberlist.php?mode=viewprofile&amp;u=92">Local member details</a><a rel="author" href="https://example.com/archive/user-72.html">Original uploader on the archived board</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', nil, <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a href="https://board.example/community/memberlist.php?mode=viewprofile&amp;u=92">Local member details</a><a rel="author" href="https://partner.example/user-72.html">Partner forum profile</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps two boards' members whose path-info routes go through two board scripts" do
    [
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div><div class="postprofile"><span class="username">Wren Baker</span><a rel="author" href="/app/portal.php/memberlist.php/members/72">Forum profile</a></div><div class="col postbody"><span class="post-byline"><a rel="author" href="/app/portal.php/memberlist.php/members/72" aria-label="Profile"><img src="/a.jpg"></a><a rel="author" href="/app/board.php/memberlist.php/members/72" aria-label="Alternate profile"><img src="/b.jpg"></a><span class="username" data-member-id="72">Wren Baker</span></span> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div><div class="postprofile"><span class="username">Wren Baker</span><a rel="author" href="/apps/forum.php/index.php/users/72">High school archive account</a></div><div class="col postbody"><span class="post-byline"><a rel="author" href="/apps/forum.php/index.php/users/72" aria-label="High school account"><img src="/a.jpg"></a><a rel="author" href="/apps/community.php/index.php/users/72" aria-label="Community college account"><img src="/b.jpg"></a><span class="username" data-member-id="72">Wren Baker</span></span> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps an uploader whose cite is labelled by hidden text, an image's alt or an SVG's title" do
    [
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div><div class="postprofile"><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a></div><div class="col postbody"><span class="post-byline"><span hidden id="source-credit">Original uploader</span><cite aria-labelledby="source-credit"><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92"><img src="/source.jpg" alt=""></a></cite><span class="username" itemprop="author">Wren Baker</span></span> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div><div class="postprofile"><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a></div><div class="col postbody"><span class="post-byline"><cite ><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92"><svg><title>Original uploader</title><path d="M1 0"/></svg></a></cite><span class="username" itemprop="author">Wren Baker</span></span> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        # Original uploader

        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div><div class="postprofile"><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a></div><div class="col postbody"><span class="post-byline"><span id="source-credit" hidden>Original submitter</span><cite ><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92" aria-labelledby="source-credit"><img src="/source.jpg" alt="" ></a></cite><span class="username" itemprop="author">Wren Baker</span></span> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div><div class="postprofile"><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a></div><div class="col postbody"><span class="post-byline"><span id="source-credit"><img src="/credit.png" alt="Original uploader"></span><cite ><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92" aria-labelledby="source-credit"><img src="/source.jpg" alt="" ></a></cite><span class="username" itemprop="author">Wren Baker</span></span> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div><div class="postprofile"><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a></div><div class="col postbody"><span class="post-byline"><span id="source-credit" hidden>Original uploader</span><cite ><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92" aria-labelledby="source-credit"><img src="/source.jpg" alt="" ></a></cite><span class="username" itemprop="author">Wren Baker</span></span> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps a colleague related through an RDFa link element in the name" do
    [
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div><div class="postprofile"><span prefix="account: https://example.com/board/people/" class="username" typeof="foaf:Person" about="[account:wren]" rel="foaf:knows"><link property="foaf:homepage" href="/people/uploader">Wren Baker</span><a href="mailto:uploader@example.com">uploader@example.com</a></div><div class="col postbody"><a class="username" href="https://example.com/board/people/wren">Wren Baker</a> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps an uploader whose profile's board has two hosts, or whose panel links to another host" do
    [
      [<<~'HTML', "https://forum.example/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a href="https://example.com/board/memberlist.php?u=92">Local member details</a><a rel="author" href="https://partner.example/user-72.html">Partner forum profile</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://forum.example/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://reader.example/board/topic", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a href="https://example.com/board/memberlist.php?u=92">Local member details</a><a rel="author" href="https://partner.example/user-72.html">Partner forum profile</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://reader.example/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads a query-only profile link's route against the page's path" do
    [
      [<<~'HTML', "https://example.com/search", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a href="./memberlist.php?mode=viewprofile&amp;u=92">Member details</a><a rel="author" href="?q=user/72">Find my reports</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps a signing date beside a posting date with a Windows time zone name" do
    [
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div class="timezone">(UTC+05:30) Chennai, Kolkata</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        (UTC+05:30) Chennai, Kolkata

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps an uploader beside another post's permalink with a long caption, or an archive's script in a parent folder" do
    [
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>The report was posted today.</p><div id="post57"><p>First published by the submitting member in the following permanent record of the original report.</p><a rel="bookmark" href="showthread.php?p=57#post57">Original submission</a></div></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        First published by the submitting member in the following permanent record of the original report.

        [Original submission](https://example.com/threads/showthread.php?p=57#post57)

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>The report was posted today.</p><a name="post3" rel="bookmark" href="https://example.com/showthread.php?p=3#post3">University archive (2003) <time datetime="2024-04-27">April 27</time></a></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [University archive (2003) April 27](https://example.com/showthread.php?p=3#post3)

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads a router's member over a member route in the link's or the page's path" do
    [
      [<<~'HTML', "https://example.com/users/72/threads", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="?q=user/92"><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/users/72/threads", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/users/72/threads?q=user/92"><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps an uploader beside a front controller's search or lookup holding a member route" do
    [
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a href="./memberlist.php?mode=viewprofile&amp;u=92">Member details</a><a rel="author" href="/index.php?app=core&amp;module=search&amp;controller=search&amp;q=user/72&amp;type=posts">Find my reports mentioning user/72</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a href="./memberlist.php?mode=viewprofile&amp;u=92">Member details</a><a rel="author" href="/index.php?q=user/72&amp;rest_route=/wp/v2/users/92">Find my reports mentioning user/72</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps an uploader beside an archive's permalink with the post's own number or another post's mark" do
    [
      [<<~'HTML', "https://example.com/current/showthread.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p><a name="post3" rel="bookmark" href="/showthread.php?p=3#post3">Original report #3</a></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div><h2>Original submission</h2>The pressure report was first circulated to the lab here.</body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        [Original report #3](https://example.com/showthread.php?p=3#post3)

        Last edited May 6, 2024

        ## Original submission

        The pressure report was first circulated to the lab here.
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p><span id="post3"><a rel="bookmark" href="/archive/showthread.php?p=3#post3">Original report #3</a><a href="/members/92">Uploader profile</a></span></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div><h2>Original submission</h2>The pressure report was first circulated to the lab here.</body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        [Original report #3](https://example.com/archive/showthread.php?p=3#post3)[Uploader profile](https://example.com/members/92)

        Last edited May 6, 2024

        ## Original submission

        The pressure report was first circulated to the lab here.
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p><a name="post3" rel="bookmark" href="/current/archive/posts/3#post3">Original report #3</a></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div><h2>Original submission</h2>The pressure report was first circulated to the lab here.</body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        [Original report #3](https://example.com/current/archive/posts/3#post3)

        Last edited May 6, 2024

        ## Original submission

        The pressure report was first circulated to the lab here.
        MARKDOWN
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p><a name="pid3"></a><p><a href="/archive/showthread.php?p=3">Original submission #3</a></p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div><h2>Original submission</h2>The pressure report was first circulated to the lab here.</body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        [Original submission #3](https://example.com/archive/showthread.php?p=3)

        Last edited May 6, 2024

        ## Original submission

        The pressure report was first circulated to the lab here.
        MARKDOWN
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p><a id="post_57" href="?page=57#post3">Press report pagination</a></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div><h2>Original submission</h2>The pressure report was first circulated to the lab here.</body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        [Press report pagination](https://example.com/threads/starter?page=57#post3)

        Last edited May 6, 2024

        ## Original submission

        The pressure report was first circulated to the lab here.
        MARKDOWN
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p><span id="post57"><a rel="bookmark" href="/archive/showthread.php?p=57#post57"><svg><title>View original post 57</title><path d="M1 0"/></svg></a><a href="/members/92">Uploader profile</a></span></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div><h2>Original submission</h2>The pressure report was first circulated to the lab here.</body></html>
        HTML
        # View original post 57

        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        [Uploader profile](https://example.com/members/92)

        Last edited May 6, 2024

        ## Original submission

        The pressure report was first circulated to the lab here.
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps an uploader whose profile is on another installation of the page's host" do
    [
      [<<~'HTML', "https://example.com/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a href="./memberlist.php?mode=viewprofile&amp;u=92">Member details</a><a rel="author" href="/archive/members/wren.72/"><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a href="/research/memberlist.php?mode=viewprofile&amp;u=92">Member details</a><a rel="author" href="/archive/user-72.html"><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads a cite's hidden description and a label beside its link" do
    [
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div><div class="postprofile"><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a></div><div class="col postbody"><span class="post-byline"><span hidden id="source-credit">Original uploader</span><cite><a aria-describedby="source-credit" rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92"><img src="/source.jpg" alt=""></a></cite><span class="username" itemprop="author">Wren Baker</span></span> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div><div class="postprofile"><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a></div><div class="col postbody"><span class="post-byline"><span hidden id="source-credit"><img src="/source.svg" alt="Original uploader">Wren Baker</span><cite aria-labelledby="source-credit"><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92"><img src="/source.jpg" alt=""></a></cite><span class="username" itemprop="author">Wren Baker</span></span> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps a colleague named by an RDFa resource" do
    [
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div><div class="postprofile"><span prefix="account: https://example.com/board/people/" class="username" typeof="foaf:Person" about="[account:wren]" rel="foaf:knows"><link property="foaf:homepage" resource="/people/uploader">Wren Baker</span><a href="mailto:uploader@example.com">uploader@example.com</a></div><div class="col postbody"><a class="username" href="https://example.com/board/people/wren">Wren Baker</a> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div><div class="postprofile"><span prefix="account: https://example.com/board/people/" class="username" typeof="foaf:Person" about="[account:wren]" rel="foaf:knows"><meta property="foaf:name" resource="/people/uploader">Wren Baker</span><a href="mailto:uploader@example.com">uploader@example.com</a></div><div class="col postbody"><a class="username" href="https://example.com/board/people/wren">Wren Baker</a> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps a signing date beside a localized time zone or a zone's punctuated place" do
    [
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><h1>Staff availability</h1><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div>(UTC-06:00) Guadalajara, Ciudad de México, Monterrey</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        # Staff availability

        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        (UTC-06:00) Guadalajara, Ciudad de México, Monterrey

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><h1>Staff availability</h1><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div>UTC-03:30 (St. John’s)</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        # Staff availability

        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end
  it "reads a route given as a query, not the mount's or the page's member number" do
    [
      [<<~'HTML', "https://example.com/u/72/community/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="?q=user/92">Forum profile</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/u/72/community/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="?members/wren.92/">Forum profile</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/u/72/community/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="?id=92">Forum profile</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/profile/72-wren/content/", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a href="./memberlist.php?mode=viewprofile&amp;u=92">Member details</a><a rel="author" href="?id=92">Find my reports mentioning user/72</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads WordPress's rest_route over q and doubts a router parameter repeated with two members" do
    [
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/search/index.php?q=user/72&amp;rest_route=/wp/v2/users/92">Forum profile</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/index.php?q=user/72&amp;q=user/92">Forum profile</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps an uploader beside a captioned permalink with a file link or an icon-only permalink" do
    [
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>The report was posted today.</p><div id="post57"><p>This archived submission identifies the original report uploader.</p><a rel="bookmark" href="showthread.php?p=57#post57">Original submission</a><a rel="attachment" href="/report.pdf">PDF</a></div></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        This archived submission identifies the original report uploader.

        [Original submission](https://example.com/current/showthread.php?p=57#post57)[PDF](https://example.com/report.pdf)

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>The report was posted today.</p><div id="post57"><p>First published by the submitting member in the following permanent record of the original report.</p><a rel="bookmark" href="showthread.php?p=57#post57">Original submission</a><a href="printthread.php?t=71">Printer version</a></div></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        First published by the submitting member in the following permanent record of the original report.

        [Original submission](https://example.com/board/showthread.php?p=57#post57)[Printer version](https://example.com/board/printthread.php?t=71)

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>The report was posted today.</p><span id="post57"><a rel="bookmark" href="showthread.php?p=57#post57"><svg role="img"><title>Original report permalink</title><use href="#permalink"></use></svg></a><a rel="attachment" href="/pressure.pdf">Download PDF</a></span></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div></body></html>
        HTML
        # Original report permalink

        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Download PDF](https://example.com/pressure.pdf)

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><span hidden id="origin-label">Original report permalink</span><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>The report was posted today.</p><span id="post57"><a rel="bookmark" href="showthread.php?p=57#post57" aria-labelledby="origin-label"><i class="icon icon-link" aria-hidden="true"></i></a><a rel="attachment" href="/pressure.pdf">Download PDF</a></span></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Download PDF](https://example.com/pressure.pdf)

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps an uploader beside an empty named anchor and a permalink spelling its number another way" do
    [
      [<<~'HTML', "https://reader.example/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>The report was posted today.</p><a name="pid57"></a><a rel="bookmark" href="https://retired.example/topic/19-pressure/?do=findComment&amp;comment=57">Original submission</a></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div></body></html>
        HTML
        [Pressure report](https://reader.example/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original submission](https://retired.example/topic/19-pressure/?do=findComment&comment=57)

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>The report was posted today.</p><a name="pid57"></a><a rel="bookmark" href="/index.php?topic=409.msg57#msg57">Original submission</a></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original submission](https://example.com/index.php?topic=409.msg57#msg57)

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>The report was posted today.</p><a name="pid57"></a><a rel="bookmark" href="/t/report/31/57">Original submission</a></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original submission](https://example.com/t/report/31/57)

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps an uploader whose profile link is an activity page under a member route" do
    [
      [<<~'HTML', "https://example.com/profile/72-wren/content/", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a href="./memberlist.php?mode=viewprofile&amp;u=92">Member details</a><a rel="author" href="/profile/72-wren/content/?tab=files">Find my reports mentioning user/72</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads a cite's label from an accessible name before its text, and from a title" do
    [
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div><div class="postprofile"><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a></div><div class="col postbody"><span class="post-byline"><span id="source-credit" hidden role="img" aria-label="Original uploader">Wren Baker</span><cite ><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92" aria-labelledby="source-credit"><img src="/source.jpg" alt="" ></a></cite><span class="username" itemprop="author">Wren Baker</span></span> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div><div class="postprofile"><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a></div><div class="col postbody"><span class="post-byline"><span id="source-credit">Original uploader</span><cite ><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92"><svg aria-describedby="source-credit"><use href="#icon"></use></svg></a></cite><span class="username" itemprop="author">Wren Baker</span></span> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div><div class="postprofile"><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a></div><div class="col postbody"><span class="post-byline"><span role="img" title="Original uploader" id="source-credit"></span><cite ><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92" aria-labelledby="source-credit"><img src="/source.jpg" alt="" ></a></cite><span class="username" itemprop="author">Wren Baker</span></span> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div><div class="postprofile"><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a></div><div class="col postbody"><span class="post-byline"><span id="source-credit">Original uploader</span><cite ><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92"><svg title="Original uploader"><use href="#icon"></use></svg></a></cite><span class="username" itemprop="author">Wren Baker</span></span> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps a signing date beside a tzdb link name or a zero offset" do
    [
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div class="timezone">Etc/GMT0</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div class="timezone">Japan</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div class="timezone">GB-Eire</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div class="timezone">(UTC-03:00) Brasília</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps an uploader whose icon cite names the poster beside a source description" do
    [
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div><div class="postprofile"><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a></div><div class="col postbody"><span class="post-byline"><span id="source-credit">Original uploader</span><span hidden id="cite-own">Wren Baker</span><span hidden id="cite-different">Different uploader</span><cite><a aria-labelledby="cite-own" aria-describedby="source-credit" rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92"><img src="/source.jpg" alt=""></a></cite><span class="username" itemprop="author">Wren Baker</span></span> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div><div class="postprofile"><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a></div><div class="col postbody"><span class="post-byline"><span id="source-credit">Original uploader</span><span hidden id="cite-own">Wren Baker</span><span hidden id="cite-different">Different uploader</span><cite><a aria-labelledby="cite-own" aria-details="cite-different" aria-describedby="source-credit" rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92"><img src="/source.jpg" alt=""></a></cite><span class="username" itemprop="author">Wren Baker</span></span> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div><div class="postprofile"><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a></div><div class="col postbody"><span class="post-byline"><span id="source-credit">Original uploader</span><cite><a aria-labelledby="cite-own" aria-describedby="source-credit" rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92"><img src="/source.jpg" alt=""></a></cite><span id="cite-own" class="username" itemprop="author">Wren Baker</span></span> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "doubts a Drupal q repeated with a member route and another value" do
    [
      [<<~'HTML', "https://example.com/community/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/index.php?q=user/72&amp;q=search/node/pump"><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/community/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/index.php?q=user/72&amp;q="><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/community/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/index.php?q=user/72&amp;q[]=user/92"><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads a router's member route over a member parameter beside it" do
    [
      [<<~'HTML', "https://example.com/community/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/index.php?rest_route=/wp/v2/users/92&amp;author=72"><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/community/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/index.php?q=user/92&amp;u=72"><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/community/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/index.php?members/wren.92/&amp;u=72"><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps two boards mounted under one numbered folder apart" do
    [
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div><div class="postprofile"><span class="username">Wren Baker</span><a rel="author" href="/u/72/west/index.php?members/wren.72/">Forum profile</a></div><div class="col postbody"><span class="post-byline"><a rel="author" href="/u/72/west/index.php?members/wren.72/" aria-label="Profile"><img src="/a.jpg"></a><a rel="author" href="/u/72/east/index.php?members/wren.72/" aria-label="Alternate profile"><img src="/b.jpg"></a><span class="username" data-member-id="72">Wren Baker</span></span> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div><div class="postprofile"><span class="username">Wren Baker</span><a rel="author" href="/u/72/west/index.php?/profile/72-wren/">Forum profile</a></div><div class="col postbody"><span class="post-byline"><a rel="author" href="/u/72/west/index.php?/profile/72-wren/" aria-label="Profile"><img src="/a.jpg"></a><a rel="author" href="/u/72/east/index.php?/profile/72-wren/" aria-label="Alternate profile"><img src="/b.jpg"></a><span class="username" data-member-id="72">Wren Baker</span></span> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps an archived uploader beside local links carrying the number as a topic, member or offset" do
    [
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p><span id="post3"><a rel="bookmark" href="/archive/showthread.php?p=3#post3">Original report #3</a><a href="/current/viewtopic.php?t=3">Back to live topic</a></span></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div><h2>Original submission</h2>The pressure report was first circulated to the lab here.</body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        [Original report #3](https://example.com/archive/showthread.php?p=3#post3)[Back to live topic](https://example.com/current/viewtopic.php?t=3)

        Last edited May 6, 2024

        ## Original submission

        The pressure report was first circulated to the lab here.
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p><span id="post3"><a rel="bookmark" href="/archive/showthread.php?p=3#post3">Original report #3</a><a href="/current/memberlist.php?u=3">Uploader profile</a></span></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div><h2>Original submission</h2>The pressure report was first circulated to the lab here.</body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        [Original report #3](https://example.com/archive/showthread.php?p=3#post3)[Uploader profile](https://example.com/current/memberlist.php?u=3)

        Last edited May 6, 2024

        ## Original submission

        The pressure report was first circulated to the lab here.
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p><span id="post3"><a rel="bookmark" href="/archive/showthread.php?p=3#post3">Original report #3</a><a href="/current/viewtopic.php?start=3#p1">Page start</a></span></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div><h2>Original submission</h2>The pressure report was first circulated to the lab here.</body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        [Original report #3](https://example.com/archive/showthread.php?p=3#post3)[Page start](https://example.com/current/viewtopic.php?start=3#p1)

        Last edited May 6, 2024

        ## Original submission

        The pressure report was first circulated to the lab here.
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps an archived uploader beside a captioned permalink and another post's permalink" do
    [
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p><div id="post57"><p>Here is the long caption for this archived original submission together with a link to the subsequent conversation about how it was archived.</p><a rel="bookmark" href="/archive/showthread.php?p=57#post57">Original report #3</a><a rel="bookmark" href="/current/viewtopic.php?p=88#p88">Follow-up comment</a></div></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div><h2>Original submission</h2>The pressure report was first circulated to the lab here.</body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Here is the long caption for this archived original submission together with a link to the subsequent conversation about how it was archived.

        [Original report #3](https://example.com/archive/showthread.php?p=57#post57)[Follow-up comment](https://example.com/current/viewtopic.php?p=88#p88)

        Last edited May 6, 2024

        ## Original submission

        The pressure report was first circulated to the lab here.
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps an archived uploader beside an icon permalink labelled by title or reference" do
    [
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p><span id="post57"><a href="/archive/showthread.php?p=57#post57"><svg role="img" title="Original report 57"><path d="M1 0"/></svg></a><a href="/members/92">Uploader profile</a></span></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div><h2>Original submission</h2>The pressure report was first circulated to the lab here.</body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        [Uploader profile](https://example.com/members/92)

        Last edited May 6, 2024

        ## Original submission

        The pressure report was first circulated to the lab here.
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p><span id="post57"><span id="original-report-icon" class="sr-only">Original report 57</span><a href="/archive/showthread.php?p=57#post57"><svg role="img" aria-labelledby="original-report-icon"><path d="M1 0"/></svg></a><a href="/members/92">Uploader profile</a></span></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div><h2>Original submission</h2>The pressure report was first circulated to the lab here.</body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        [Uploader profile](https://example.com/members/92)

        Last edited May 6, 2024

        ## Original submission

        The pressure report was first circulated to the lab here.
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p><span id="post57"><span id="original-report-icon" class="sr-only">Original report 57</span><a href="/archive/showthread.php?p=57#post57"><svg role="img" aria-details="original-report-icon"><path d="M1 0"/></svg></a><a href="/members/92">Uploader profile</a></span></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div><h2>Original submission</h2>The pressure report was first circulated to the lab here.</body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        [Uploader profile](https://example.com/members/92)

        Last edited May 6, 2024

        ## Original submission

        The pressure report was first circulated to the lab here.
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps a signing date beside a zone whose place has lowercase particles" do
    [
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><h1>Staff availability</h1><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div>UTC+00:00 (Côte d’Ivoire)</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        # Staff availability

        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        UTC+00:00 (Côte d’Ivoire)

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><h1>Staff availability</h1><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div>UTC+03:00 (São Tomé and Príncipe)</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        # Staff availability

        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        UTC+03:00 (São Tomé and Príncipe)

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps an uploader beside a profile tab or sort link on the member's own page" do
    [
      [<<~'HTML', "https://example.com/board/profile/92-wren/", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="?tab=about">Forum profile</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/members/wren.92/", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="?sort=recent">Forum profile</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/user/92", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="?tab=about">Forum profile</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads router parameters case-sensitively and drops an empty REST route" do
    [
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="?q=user/92&amp;rest_route=">Forum profile</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="?q=user/92&amp;rest_route=%2F">Uploader profile</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="?q=user/92&amp;REST_ROUTE=/wp/v2/users/72">Forum profile</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps installations apart by case, router and client-route folders" do
    [
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a href="https://archive.example/index.php#/east/users/92">East campus member details</a><a rel="author" href="https://archive.example/index.php#/west/users/72">West campus directory</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a href="https://archive.example/directory#/East/users/92">East campus member details</a><a rel="author" href="https://archive.example/directory#/West/users/72">West campus directory</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a href="https://archive.example/West/memberlist.php?u=92">East campus member details</a><a rel="author" href="https://archive.example/west/user-72.html">West campus directory</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads an outside-cite icon link's description, references, labelled span and screen-reader text" do
    [
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><span hidden id="origin">Original submission</span><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>The report was posted today.</p><span id="post57"><a  href="showthread.php?p=57#post57"><svg role="img"><desc>Original submission</desc></svg></a><a rel="attachment" href="/pressure.pdf">Download PDF</a></span></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Download PDF](https://example.com/pressure.pdf)

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><span hidden id="origin">Original submission</span><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>The report was posted today.</p><span id="post57"><a  href="showthread.php?p=57#post57"><span aria-labelledby="origin"></span></a><a rel="attachment" href="/pressure.pdf">Download PDF</a></span></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Download PDF](https://example.com/pressure.pdf)

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><span hidden id="origin">Original submission</span><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>The report was posted today.</p><span id="post57"><a  href="showthread.php?p=57#post57"><span role="img" aria-label="Original submission"></span></a><a rel="attachment" href="/pressure.pdf">Download PDF</a></span></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Download PDF](https://example.com/pressure.pdf)

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><span hidden id="origin">Original submission</span><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>The report was posted today.</p><span id="post57"><a  href="showthread.php?p=57#post57"><span class="sr-only">Original submission</span></a><a rel="attachment" href="/pressure.pdf">Download PDF</a></span></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Download PDF](https://example.com/pressure.pdf)

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads a citation's labelled span icon" do
    [
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div><div class="postprofile"><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a></div><div class="col postbody"><span class="post-byline"><span id="source-credit" hidden role="img" aria-label="Original uploader">Wren Baker</span><cite ><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92"><span role="img" aria-label="Original uploader"></span></a></cite><span class="username" itemprop="author">Wren Baker</span></span> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div><div class="postprofile"><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a></div><div class="col postbody"><span class="post-byline"><span id="source-credit" hidden role="img" aria-label="Original uploader">Wren Baker</span><cite ><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92"><span role="img" title="Original uploader"></span></a></cite><span class="username" itemprop="author">Wren Baker</span></span> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps an uploader labelled by a description or a long second caption" do
    [
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><span hidden id="origin">Original uploader</span><span id="credit-name" hidden>Wren Baker</span><a href="/pressure.pdf">Pressure report</a> submitted by<div><div class="postprofile"><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a></div><div class="col postbody"><span class="post-byline"><span id="source-credit" hidden role="img" aria-label="Original uploader">Wren Baker</span><cite ><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92" aria-label="Original uploader" aria-describedby="credit-name"><img src="/source.jpg" alt=""></a></cite><span class="username" itemprop="author">Wren Baker</span></span> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>The report was posted today.</p><div id="post57"><p>This archived submission identifies the original report uploader.</p><a rel="bookmark" href="showthread.php?p=57#post57">Original submission</a><a rel="bookmark" href="/original/posts/83">Revised submission</a></div></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        This archived submission identifies the original report uploader.

        [Original submission](https://example.com/board/showthread.php?p=57#post57)[Revised submission](https://example.com/original/posts/83)

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "holds an RDFa resource link or a plain relation under a vocab as metadata" do
    [
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div><div class="postprofile"><span prefix="account: https://example.com/board/people/" class="username" typeof="foaf:Person" about="[account:wren]" rel="foaf:knows"><link rel="foaf:homepage" resource="/people/uploader">Wren Baker</span><a href="mailto:uploader@example.com">uploader@example.com</a></div><div class="col postbody"><a class="username" href="https://example.com/board/people/wren">Wren Baker</a> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div><div class="postprofile"><span prefix="account: https://example.com/board/people/" class="username" typeof="foaf:Person" about="[account:wren]" rel="foaf:knows"><link rev="foaf:knows" resource="/people/uploader">Wren Baker</span><a href="mailto:uploader@example.com">uploader@example.com</a></div><div class="col postbody"><a class="username" href="https://example.com/board/people/wren">Wren Baker</a> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div><div class="postprofile"><span prefix="account: https://example.com/board/people/" class="username" typeof="foaf:Person" about="[account:wren]" rel="foaf:knows"><link vocab="http://xmlns.com/foaf/0.1/" rel="homepage" href="/people/uploader">Wren Baker</span><a href="mailto:uploader@example.com">uploader@example.com</a></div><div class="col postbody"><a class="username" href="https://example.com/board/people/wren">Wren Baker</a> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads a localized or bracketed zone name beside a post's date" do
    [
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div class="timezone">heure d’été d’Europe centrale</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        heure d’été d’Europe centrale

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div class="timezone">UTC+02:00 (heure de Paris)</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        UTC+02:00 (heure de Paris)

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div class="timezone">GMT+02:00 (Europe/Paris)</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div class="timezone">UTC+02:00 Europe/Paris</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div class="timezone">توقيت وسط أوروبا الصيفي</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div class="timezone">Mitteleuropäische Sommerzeit</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        Mitteleuropäische Sommerzeit

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div class="timezone">中央ヨーロッパ夏時間</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div class="timezone">Центральная Европа, летнее время</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        Центральная Европа, летнее время

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps an archived permalink counting beside a backlink to the post's empty anchor" do
    [
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>The report was posted today.</p><a name="post3"></a><a rel="bookmark" href="https://retired.example/showthread.php?p=3#archived">Original submission</a><a class="backlink" href="#post3">Return to source</a></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original submission](https://retired.example/showthread.php?p=3#archived)Return to source

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>The report was posted today.</p><a name="post3"></a><a rel="bookmark" href="https://retired.example/showthread.php?p=3#archived">Original submission</a><a class="backlink" href="showthread.php?p=3#post3">Return to current post</a></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original submission](https://retired.example/showthread.php?p=3#archived)[Return to current post](https://example.com/board/showthread.php?p=3#post3)

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>The report was posted today.</p><a name="pid3"></a><a rel="bookmark" href="https://retired.example/topic/19-pressure/?do=findComment&amp;comment=3">Original submission</a><a class="backlink" href="#pid3">Return to source</a></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original submission](https://retired.example/topic/19-pressure/?do=findComment&comment=3)Return to source

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=71", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>The report was posted today.</p><a name="post3"></a><a rel="bookmark" href="https://retired.example/showthread.php?p=3#archived">Original submission</a><a class="backlink" href="#top">Back to top</a></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original submission](https://retired.example/showthread.php?p=3#archived)Back to top

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads a cite's description and second SVG label apart from its subject's name" do
    [
      [<<~'HTML', "https://example.com/community/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div><div class="postprofile"><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a></div><div class="col postbody"><span class="post-byline"><span id="source-credit">Original uploader profile</span><span hidden id="cite-own">Wren Baker</span><span hidden id="cite-different">Different uploader</span><cite><a aria-labelledby="cite-own" aria-describedby="source-credit" rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92"><img src="/source.jpg" alt=""></a></cite><span class="username" itemprop="author">Wren Baker</span></span> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/community/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div><div class="postprofile"><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a></div><div class="col postbody"><span class="post-byline"><span id="source-credit">Original uploader</span><span hidden id="cite-own">Wren Baker</span><span hidden id="cite-different">Different uploader</span><cite><a aria-labelledby="cite-own" rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92"><svg role="img" aria-label="Profile photo"><desc>Original submitter</desc></svg></a></cite><span class="username" itemprop="author">Wren Baker</span></span> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/threads/starter", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><span hidden id="origin">Original uploader</span><span id="credit-name" hidden>Wren Baker</span><a href="/pressure.pdf">Pressure report</a> submitted by<div><div class="postprofile"><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a></div><div class="col postbody"><span class="post-byline"><span id="source-credit" hidden role="img" aria-label="Original uploader">Wren Baker</span><cite ><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92" aria-label="Original uploader’s profile" aria-describedby="credit-name"><img src="/source.jpg" alt=""></a></cite><span class="username" itemprop="author">Wren Baker</span></span> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><span hidden id="id-name">Wren Baker</span><span hidden id="id-uploader">Original uploader</span><a href="/pressure.pdf">Pressure report</a> submitted by<div><div class="postprofile"><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a></div><div class="col postbody"><span class="post-byline"><span id="source-credit" hidden role="img" aria-label="Original uploader">Wren Baker</span><cite ><a aria-label="Wren Baker" aria-description="Original uploader" rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92"><span role="img"></span></a></cite><span class="username" itemprop="author">Wren Baker</span></span> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads an outside-cite permalink's label references on the link itself" do
    [
      [<<~'HTML', "https://example.com/current/showthread.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p><span id="post57"><span id="original-report-icon" class="sr-only">Original report 57</span><a href="/archive/showthread.php?p=57#post57" aria-labelledby="original-report-icon"><svg aria-hidden="true"><use href="#external"></use></svg></a><a href="/members/92">Uploader profile</a></span></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div><h2>Original submission</h2>The pressure report was first circulated to the lab here.</body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        [Uploader profile](https://example.com/members/92)

        Last edited May 6, 2024

        ## Original submission

        The pressure report was first circulated to the lab here.
        MARKDOWN
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><span hidden id="origin">Original submission</span><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>The report was posted today.</p><span id="post57"><a aria-labelledby="origin" href="showthread.php?p=57#post57"><span role="img"></span></a><a rel="attachment" href="/pressure.pdf">Download PDF</a></span></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Download PDF](https://example.com/pressure.pdf)

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><span hidden id="origin">Original submission</span><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>The report was posted today.</p><span id="post57"><a aria-label="Original submission" href="showthread.php?p=57#post57"><i class="fa fa-link"></i></a><a rel="attachment" href="/pressure.pdf">Download PDF</a></span></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Download PDF](https://example.com/pressure.pdf)

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads a profile script's member parameter before any router's" do
    [
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/board/memberlist.php?mode=viewprofile&amp;u=92&amp;route=/users/72">Forum profile</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/board/index.php?action=profile;u=92&amp;q=user/72">Forum profile</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/community/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/index.php?q=user/92&amp;rest_route=/catalog/superuser/72"><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads encoded, raw and conflicting router parameters as doubt" do
    [
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/board/index.php?q=user/72&amp;q%5B%5D=user/92"><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="?q=user/72&amp;q[]=user/92"><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="?route=/users/72&amp;q=user/92">Forum profile</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads a fragment or query tab on a member's own profile as that member" do
    [
      [<<~'HTML', "https://example.com/board/profile/92-wren/", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="#activity">Forum profile</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/members/wren.92/", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="?idno=72">Forum profile</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps two client-routed directories on the page's host apart" do
    [
      [<<~'HTML', "https://example.com/directory#/East/topics/45", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a href="https://example.com/directory#/East/users/92">East campus member details</a><a rel="author" href="https://example.com/directory#/West/users/72">West campus directory</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps an archived post's link counting beside a local backlink, search or return URL" do
    [
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>The report was posted today.</p><a name="post3"></a><a  href="https://retired.example/showthread.php?p=3#archived">Original submission</a><a class="backlink" href="#post3">Return to source</a></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original submission](https://retired.example/showthread.php?p=3#archived)Return to source

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p><span id="post3"><a rel="bookmark" href="/archive/showthread.php?p=3#post3">Original report #3</a><a href="/current/search.php?keywords=post-3">Search the board</a></span></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div><h2>Original submission</h2>The pressure report was first circulated to the lab here.</body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        [Original report #3](https://example.com/archive/showthread.php?p=3#post3)[Search the board](https://example.com/current/search.php?keywords=post-3)

        Last edited May 6, 2024

        ## Original submission

        The pressure report was first circulated to the lab here.
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=81", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p><span id="post3"><a rel="bookmark" href="/archive/showthread.php?p=3#post3">Original report #3</a><a href="/current/viewtopic.php?t=81&amp;return=/posts/3">Back to live topic</a></span></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div><h2>Original submission</h2>The pressure report was first circulated to the lab here.</body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        [Original report #3](https://example.com/archive/showthread.php?p=3#post3)[Back to live topic](https://example.com/current/viewtopic.php?t=81&return=/posts/3)

        Last edited May 6, 2024

        ## Original submission

        The pressure report was first circulated to the lab here.
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "counts a foreign permalink to the post's own number without a numbered wrapper" do
    [
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p><span><a rel="bookmark" href="/archive/showthread.php?p=3#post3">Original report #3</a><a href="/members/92">Uploader profile</a></span></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div><h2>Original submission</h2>The pressure report was first circulated to the lab here.</body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        [Original report #3](https://example.com/archive/showthread.php?p=3#post3)[Uploader profile](https://example.com/members/92)

        Last edited May 6, 2024

        ## Original submission

        The pressure report was first circulated to the lab here.
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p><span aria-label="Original submission and uploader"><a rel="bookmark" href="/archive/showthread.php?p=3#post3">Original report #3</a><a href="/members/92">Uploader profile</a></span></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div><h2>Original submission</h2>The pressure report was first circulated to the lab here.</body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        [Original report #3](https://example.com/archive/showthread.php?p=3#post3)[Uploader profile](https://example.com/members/92)

        Last edited May 6, 2024

        ## Original submission

        The pressure report was first circulated to the lab here.
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "holds a plain relation under a page-level RDFa vocab as metadata" do
    [
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body vocab="http://xmlns.com/foaf/0.1/"><a href="/pressure.pdf">Pressure report</a> submitted by<div><div class="postprofile"><span prefix="account: https://example.com/board/people/" class="username" typeof="foaf:Person" about="[account:wren]" rel="foaf:knows"><link rel="homepage" href="/people/uploader">Wren Baker</span><a href="mailto:uploader@example.com">uploader@example.com</a></div><div class="col postbody"><a class="username" href="https://example.com/board/people/wren">Wren Baker</a> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html vocab="http://xmlns.com/foaf/0.1/"><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div><div class="postprofile"><span prefix="account: https://example.com/board/people/" class="username" typeof="foaf:Person" about="[account:wren]" rel="foaf:knows"><link rel="homepage" href="/people/uploader">Wren Baker</span><a href="mailto:uploader@example.com">uploader@example.com</a></div><div class="col postbody"><a class="username" href="https://example.com/board/people/wren">Wren Baker</a> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads bracketed, localized and right-to-left zone labels beside a post's date" do
    [
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=81", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><h1>Staff availability</h1><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div>(Europe/Paris)</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        # Staff availability

        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div class="timezone">temps universel coordonné</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        temps universel coordonné

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div class="timezone">協定世界時</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div class="timezone">غرينتش+٠١:٠٠</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div class="timezone">GMT-2:30‎‎</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div class="timezone">GMT-2.30</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div class="timezone">GMT+02:00 [Europe/Paris]</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div class="timezone">توقيت وسط أوروبا، التوقيت الصيفي</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        توقيت وسط أوروبا، التوقيت الصيفي

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads a nested title inside a cite's link as its label" do
    [
      [<<~'HTML', "https://example.com/community/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div><div class="postprofile"><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a></div><div class="col postbody"><span class="post-byline"><span id="source-credit">Original uploader profile</span><span hidden id="cite-own">Wren Baker</span><span hidden id="cite-different">Different uploader</span><cite><a aria-labelledby="cite-own"  rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92"><span><b title="Original uploader profile"></b></span></a></cite><span class="username" itemprop="author">Wren Baker</span></span> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads PHP's cast of a profile script's member parameter and phpBB's username lookup" do
    [
      [<<~'HTML', "https://example.com/community/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/memberlist.php?mode=viewprofile&amp;u=%2B92&amp;route=/users/72"><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/community/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/memberlist.php?mode=viewprofile&amp;u=%2092&amp;route=/users/72"><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/community/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/memberlist.php?mode=viewprofile&amp;u=72&amp;un=WrenUploader"><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "cuts a router value's own encoded query" do
    [
      [<<~'HTML', "https://example.com/community/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/index.php?q=user/92&amp;rest_route=/catalog%3Fpath=/users/72"><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads a query-flagged profile beside a router holding another member as doubt" do
    [
      [<<~'HTML', "https://forum.example/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="https://directory.example/index.php?rest_route=/wp/v2/users/92&amp;u=72&amp;action=profile">Forum profile</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://forum.example/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/board/index.php?q=user/92&amp;u=72&amp;action=profile">Forum profile</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/board/index.php?rest_route=/wp/v2/users/92&amp;u=72&amp;mode=viewprofile">Forum profile</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/board/index.php?rest_route=/wp/v2/users/92&amp;mode=viewprofile&amp;author=72">Forum profile</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads a mixed-case member parameter on a profile script as doubt" do
    [
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/board/users/92?user_ID=72">Forum profile</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/user/92", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="?user_ID=72">Forum profile</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads any fragment-only link as the member's own page" do
    [
      [<<~'HTML', "https://example.com/board/user/92", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="#/activity">Forum profile</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/profile/92-wren/", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="#!activity">Forum profile</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "counts a renumbered or numberless archived permalink to another board" do
    [
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p103" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p><span><a rel="bookmark" href="https://retired.example/showthread.php?p=3#post3">Original report #3</a><a href="/members/92">Uploader profile</a></span></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div><h2>Original submission</h2>The pressure report was first circulated to the lab here.</body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        [Original report #3](https://retired.example/showthread.php?p=3#post3)[Uploader profile](https://example.com/members/92)

        Last edited May 6, 2024

        ## Original submission

        The pressure report was first circulated to the lab here.
        MARKDOWN
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p><span><a rel="bookmark" href="https://retired.example/showthread.php?p=57#post57">Original report #57</a><a href="/members/92">Uploader profile</a></span></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div><h2>Original submission</h2>The pressure report was first circulated to the lab here.</body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        [Original report #57](https://retired.example/showthread.php?p=57#post57)[Uploader profile](https://example.com/members/92)

        Last edited May 6, 2024

        ## Original submission

        The pressure report was first circulated to the lab here.
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=81", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p><span><a rel="bookmark" href="/archive/showthread.php?p=3#post3">Original report #3</a><a href="/members/92">Uploader profile</a></span></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div><h2>Original submission</h2>The pressure report was first circulated to the lab here.</body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        [Original report #3](https://example.com/archive/showthread.php?p=3#post3)[Uploader profile](https://example.com/members/92)

        Last edited May 6, 2024

        ## Original submission

        The pressure report was first circulated to the lab here.
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "counts a same-host backlink to another board's post" do
    [
      [<<~'HTML', "https://forum.example/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>The report was posted today.</p><a name="post3"></a><a  href="https://forum.example/archive/showthread.php?p=3#archived">Original submission</a><a class="backlink" href="#post3">Return to source</a></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div></body></html>
        HTML
        [Pressure report](https://forum.example/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original submission](https://forum.example/archive/showthread.php?p=3#archived)Return to source

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads a repeated post parameter by its last value and whole name" do
    [
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p><span><a rel="bookmark" href="/archive/showthread.php?p=3#post3">Original report #3</a><a href="/current/viewtopic.php?p=3&amp;p=678">Back to live post</a><a href="/members/92">Uploader profile</a></span></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div><h2>Original submission</h2>The pressure report was first circulated to the lab here.</body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        [Original report #3](https://example.com/archive/showthread.php?p=3#post3)[Back to live post](https://example.com/current/viewtopic.php?p=3&p=678)[Uploader profile](https://example.com/members/92)

        Last edited May 6, 2024

        ## Original submission

        The pressure report was first circulated to the lab here.
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=81", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p><span id="post3"><a rel="bookmark" href="/archive/showthread.php?p=3#post3">Original report #3</a><a href="/current/viewtopic.php?t=81&amp;redirect_post_id=3">Back to live topic</a></span></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div><h2>Original submission</h2>The pressure report was first circulated to the lab here.</body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        [Original report #3](https://example.com/archive/showthread.php?p=3#post3)[Back to live topic](https://example.com/current/viewtopic.php?t=81&redirect_post_id=3)

        Last edited May 6, 2024

        ## Original submission

        The pressure report was first circulated to the lab here.
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads a cite's hidden tooltip label" do
    [
      [<<~'HTML', "https://forum.example/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><span id="credit-name" hidden>Wren Baker</span><a href="/pressure.pdf">Pressure report</a> submitted by<div><div class="postprofile"><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a></div><div class="col postbody"><span class="post-byline"><cite ><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92" aria-labelledby="credit-name"><span class="sr-only">Original uploader</span></a></cite><span class="username" itemprop="author">Wren Baker</span></span> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://forum.example/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps a signing date beside a posting date with a short aside in any words" do
    [
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><h1>Staff availability</h1><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div>غرينتش+٠٣٫٣٠</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        # Staff availability

        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><h1>Staff availability</h1><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div>EST5EDT,M3.2.0,M11.1.0</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        # Staff availability

        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div class="timezone">חתמה בזמן שנקבע</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div class="timezone">St John’s Time</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div class="timezone">שעון מערב ארה״ב</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div class="timezone">за північноамериканським тихоокеанським літнім часом</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        за північноамериканським тихоокеанським літнім часом

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div class="timezone">‎+۰۲:۰۰ گرینویچ</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div class="timezone">America/Toronto / Eastern Time</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        America/Toronto / Eastern Time

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=81", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><h1>Staff availability</h1><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div>דני בדק את השעון לפני הניסוי</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        # Staff availability

        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        דני בדק את השעון לפני הניסוי

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads a profile script's member value as PHP casts it" do
    [
      [<<~'HTML', "https://forum.example/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=72e1&amp;route=/users/720"><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://forum.example/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://forum.example/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/memberlist.php?mode=viewprofile&amp;u=72.9e1&amp;route=/users/729"><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://forum.example/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3">
        <div class="inner">
        <dl class="postprofile" id="profile3">
        <dt>
        <span class="username">Wren Baker</span>
        <a rel="author" href="/board/memberlist.php?mode=viewprofile&amp;u=72e1&amp;route=/users/720" >Forum profile</a>
        </dt>
        </dl>
        <div class="col postbody">
        <b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3">
        <div class="inner">
        <dl class="postprofile" id="profile3">
        <dt>
        <span class="username">Wren Baker</span>
        <a rel="author" href="/board/member.php?92-Wren&amp;author=72ndStreet" >Forum profile</a>
        </dt>
        </dl>
        <div class="col postbody">
        <b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3">
        <div class="inner">
        <dl class="postprofile" id="profile3">
        <dt>
        <span class="username">Wren Baker</span>
        <a rel="author" href="/board/wp-json/wp/v2/users/92?mode=viewprofile&amp;author=72ndStreet" >Forum profile</a>
        </dt>
        </dl>
        <div class="col postbody">
        <b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads phpBB's username lookup by PHP's parameter names" do
    [
      [<<~'HTML', "https://forum.example/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;un=WrenUploader"><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://forum.example/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://forum.example/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=%2072&amp;%20un=WrenUploader&amp;route=/users/720"><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://forum.example/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3">
        <div class="inner">
        <dl class="postprofile" id="profile3">
        <dt>
        <span class="username">Wren Baker</span>
        <a rel="author" href="/board/memberlist.php?mode=viewprofile&amp;un=WrenUploader" >Forum profile</a>
        </dt>
        </dl>
        <div class="col postbody">
        <b class="username" data-member-id="72" data-username="PostingWren">Wren Baker</b> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3">
        <div class="inner">
        <dl class="postprofile" id="profile3">
        <dt>
        <span class="username">Wren Baker</span>
        <a rel="author" href="/board/memberlist.php?mode=viewprofile&amp;u=72&amp;%20un=WrenUploader" >Forum profile</a>
        </dt>
        </dl>
        <div class="col postbody">
        <b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads a fragment-only profile control as doubt" do
    [
      [<<~'HTML', "https://forum.example/board/profile/72-wren/", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel=author href="#" data-profile="/board/profile/92-wren/">Forum profile</a><a href="/board/profile/92-wren/">Show posts</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://forum.example/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://forum.example/board/profile/72-wren/", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel=author href="#!" data-profile="/board/profile/92-wren/">Forum profile</a><a href="/board/profile/92-wren/">Show posts</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://forum.example/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/memberlist.php?mode=viewprofile&u=72", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3">
        <div class="inner">
        <dl class="postprofile" id="profile3">
        <dt>
        <span class="username">Wren Baker</span>
        <a rel="author" href="#" data-url="/board/users/92" data-bs-toggle="modal" data-bs-target="#uploader-dialog">Forum profile</a>
        <a href="./ucp.php?i=pm&amp;mode=compose&amp;u=92">Message uploader</a>
        </dt>
        </dl>
        <div class="col postbody">
        <b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        <dialog id="uploader-dialog">
        <a href="/board/users/92">Uploader profile</a>
        </dialog>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/board/memberlist.php?mode=viewprofile&u=72", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3">
        <div class="inner">
        <dl class="postprofile" id="profile3">
        <dt>
        <span class="username">Wren Baker</span>
        <a rel="author" href="#" >Forum profile</a>
        <a href="./ucp.php?i=pm&amp;mode=compose&amp;u=92">Message uploader</a>
        </dt>
        </dl>
        <div class="col postbody">
        <b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "counts an archived permalink in other boards' formats" do
    [
      [<<~'HTML', "https://forum.example/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p><span><a rel="bookmark" href="/archive/index.php?msg=57">Original report #57</a><a href="/members/92">Uploader profile</a></span></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div><h2>Original submission</h2>The pressure report was first circulated to the lab here.</body></html>
        HTML
        [Pressure report](https://forum.example/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        [Original report #57](https://forum.example/archive/index.php?msg=57)[Uploader profile](https://forum.example/members/92)

        Last edited May 6, 2024

        ## Original submission

        The pressure report was first circulated to the lab here.
        MARKDOWN
      [<<~'HTML', "https://forum.example/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p><span><a rel="bookmark" href="/archive/index.php?app=forums&amp;module=forums&amp;do=findComment&amp;comment=57">Original report #57</a><a href="/members/92">Uploader profile</a></span></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div><h2>Original submission</h2>The pressure report was first circulated to the lab here.</body></html>
        HTML
        [Pressure report](https://forum.example/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        [Original report #57](https://forum.example/archive/index.php?app=forums&module=forums&do=findComment&comment=57)[Uploader profile](https://forum.example/members/92)

        Last edited May 6, 2024

        ## Original submission

        The pressure report was first circulated to the lab here.
        MARKDOWN
      [<<~'HTML', "https://forum.example/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p><span><a rel="bookmark" href="/archive/t/report/188/57">Original report #57</a><a href="/members/92">Uploader profile</a></span></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div><h2>Original submission</h2>The pressure report was first circulated to the lab here.</body></html>
        HTML
        [Pressure report](https://forum.example/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        [Original report #57](https://forum.example/archive/t/report/188/57)[Uploader profile](https://forum.example/members/92)

        Last edited May 6, 2024

        ## Original submission

        The pressure report was first circulated to the lab here.
        MARKDOWN
      [<<~'HTML', "https://forum.example/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card"><div class="card-body"><div class="row"><div class="postprofile" aria-label="Report uploader"><b itemprop="name">Wren Baker</b></div><div class="col postbody"><a class="username">Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p><span><a rel="bookmark" href="/archive/d/188-report/57">Original report #57</a><a href="/members/92">Uploader profile</a></span></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></div><h2>Original submission</h2>The pressure report was first circulated to the lab here.</body></html>
        HTML
        [Pressure report](https://forum.example/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        [Original report #57](https://forum.example/archive/d/188-report/57)[Uploader profile](https://forum.example/members/92)

        Last edited May 6, 2024

        ## Original submission

        The pressure report was first circulated to the lab here.
        MARKDOWN
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card">
        <div class="card-body">
        <div class="row">
        <div class="postprofile" aria-label="Report uploader">
        <b itemprop="name">Wren Baker</b>
        </div>
        <div class="col postbody">
        <a class="username">Wren Baker</a> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        <span>
        <a rel="bookmark" href="https://www.simplemachines.org/community/index.php?msg=4175227">Original report #4175227</a>
        <a href="/members/92">Uploader profile</a>
        </span>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original report #4175227](https://www.simplemachines.org/community/index.php?msg=4175227) [Uploader profile](https://example.com/members/92)

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card">
        <div class="card-body">
        <div class="row">
        <div class="postprofile" aria-label="Report uploader">
        <b itemprop="name">Wren Baker</b>
        </div>
        <div class="col postbody">
        <a class="username">Wren Baker</a> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        <span>
        <a rel="bookmark" href="https://retired.example/index.php?/topic/9-report/&amp;do=findComment&amp;comment=57">Original report #57</a>
        <a href="/members/92">Uploader profile</a>
        </span>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original report #57](https://retired.example/index.php?/topic/9-report/&do=findComment&comment=57) [Uploader profile](https://example.com/members/92)

        Edited May 6
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads an archived link strictly and a local link by PHP's names" do
    [
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card">
        <div class="card-body">
        <div class="row">
        <div class="postprofile" aria-label="Report uploader">
        <b itemprop="name">Wren Baker</b>
        </div>
        <div class="col postbody">
        <a class="username">Wren Baker</a> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        <span>
        <a rel="bookmark" href="/archive/viewtopic.php?p=3&amp;p=57">Original report #57</a>
        <a href="/current/viewtopic.php?p=3">Back to live post</a>
        <a href="/members/92">Uploader profile</a>
        </span>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original report #57](https://example.com/archive/viewtopic.php?p=3&p=57) [Back to live post](https://example.com/current/viewtopic.php?p=3) [Uploader profile](https://example.com/members/92)

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card">
        <div class="card-body">
        <div class="row">
        <div class="postprofile" aria-label="Report uploader">
        <b itemprop="name">Wren Baker</b>
        </div>
        <div class="col postbody">
        <a class="username">Wren Baker</a> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        <span>
        <a rel="bookmark" href="/archive/viewtopic.php?redirect_post_id=3&amp;p=57">Original report #57</a>
        <a href="/current/viewtopic.php?p=3">Back to live post</a>
        <a href="/members/92">Uploader profile</a>
        </span>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original report #57](https://example.com/archive/viewtopic.php?redirect_post_id=3&p=57) [Back to live post](https://example.com/current/viewtopic.php?p=3) [Uploader profile](https://example.com/members/92)

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card">
        <div class="card-body">
        <div class="row">
        <div class="postprofile" aria-label="Report uploader">
        <b itemprop="name">Wren Baker</b>
        </div>
        <div class="col postbody">
        <a class="username">Wren Baker</a> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        <span>
        <a rel="bookmark" href="/archive/showthread.php?p=3#post3">Original report #3</a>
        <a href="/current/viewtopic.php?p=3&amp;p&amp;t=678">Back to live post</a>
        <a href="/members/92">Uploader profile</a>
        </span>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original report #3](https://example.com/archive/showthread.php?p=3#post3) [Back to live post](https://example.com/current/viewtopic.php?p=3&p&t=678) [Uploader profile](https://example.com/members/92)

        Edited May 6
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads a cited profile image's text alternative as its label" do
    [
      [<<~'HTML', "https://example.com/community/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div><div class="postprofile"><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a></div><div class="col postbody"><span class="post-byline"><span id="source-credit">Original uploader profile</span><span hidden id="cite-own">Wren Baker</span><span hidden id="cite-different">Different uploader</span><cite><a   rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92"><span class="sr-only"><img alt="Original uploader" src="/pixel.png"></span></a></cite><span class="username" itemprop="author">Wren Baker</span></span> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/community/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><a href="/pressure.pdf">Pressure report</a> submitted by<div><div class="postprofile"><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a></div><div class="col postbody"><span class="post-byline"><span id="source-credit">Original uploader profile</span><span hidden id="cite-own">Wren Baker</span><span hidden id="cite-different">Different uploader</span><cite><a   rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92"><span class="sr-only"><img alt="" title="Original uploader" src="/pixel.png"></span></a></cite><span class="username" itemprop="author">Wren Baker</span></span> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://forum.example/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <span id="credit-name" hidden>Wren Baker</span>
        <a href="/pressure.pdf">Pressure report</a> submitted by<div>
        <div class="postprofile">
        <span class="username">Wren Baker</span>
        <a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a>
        </div>
        <div class="col postbody">
        <span class="post-byline">
        <cite >
        <a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92" aria-labelledby="credit-name">
        <img alt="Original uploader" src="/uploader.svg">
        </a>
        </cite>
        <span class="username" itemprop="author">Wren Baker</span>
        </span> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        HTML
        [Pressure report](https://forum.example/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://forum.example/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><span id="credit-name" hidden>Wren Baker</span><a href="/pressure.pdf">Pressure report</a> submitted by<div><div class="postprofile"><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a></div><div class="col postbody"><span class="post-byline"><cite ><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92" aria-labelledby="credit-name"><span class="sr-only"><img alt="Original uploader" src="/uploader.svg"></span></a></cite><span class="username" itemprop="author">Wren Baker</span></span> <time>May 3, 2024</time><p>The report was posted today.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></body></html>
        HTML
        [Pressure report](https://forum.example/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps a signing date beside a posting date with long or nested asides" do
    [
      [<<~'HTML', "https://forum.example/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><h1>Staff availability</h1><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div>Hora d’Antàrtida i de les Terres Australs Antàrtiques Franceses</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        # Staff availability

        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        Hora d’Antàrtida i de les Terres Australs Antàrtiques Franceses

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://forum.example/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><h1>Staff availability</h1><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div>Ħin ta’ ir-Reġjun Amministrattiv Speċjali ta’ Hong Kong tar-Repubblika tal-Poplu taċ-Ċina</div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        # Staff availability

        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        Ħin ta’ ir-Reġjun Amministrattiv Speċjali ta’ Hong Kong tar-Repubblika tal-Poplu taċ-Ċina

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <div class="post" id="p87">
        <div class="inner">
        <dl class="postprofile" id="profile87">
        <dt>
        <a href="/members/72">Wren Baker</a>
        </dt>
        <dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd>
        </dl>
        <div class="col postbody">
        <h3>Graph availability</h3>
        <p class="author">
        <a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time>
        </small>
        </p> <div class="post-date">
        <p>Posted <time datetime="2024-05-03">May 3, 2024</time>
        </p>
        <div class="timezone">Ħin ta’ ir-Reġjun Amministrattiv Speċjali ta’ Hong Kong tar-Repubblika tal-Poplu taċ-Ċina</div>
        </div>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        Ħin ta’ ir-Reġjun Amministrattiv Speċjali ta’ Hong Kong tar-Repubblika tal-Poplu taċ-Ċina

        The report was posted today.

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <div class="post" id="p87">
        <div class="inner">
        <dl class="postprofile" id="profile87">
        <dt>
        <a href="/members/72">Wren Baker</a>
        </dt>
        <dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd>
        </dl>
        <div class="col postbody">
        <h3>Graph availability</h3>
        <p class="author">
        <a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time>
        </small>
        </p> <div class="post-date">
        <p>Posted <time datetime="2024-05-03">May 3, 2024</time>
        </p>
        <div>
        <div>Original measurement was recorded in the south lab.</div>
        <div>Calibration was due the next day.</div>
        </div>
        </div>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        Original measurement was recorded in the south lab.

        Calibration was due the next day.

        The report was posted today.

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div><div><span itemprop="datePublished">June 2</span></div></div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://forum.example/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><h1>Staff availability</h1><div class="post" id="p87"><div class="inner"><dl class="postprofile" id="profile87"><dt><a href="/members/72">Wren Baker</a></dt><dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd></dl><div class="col postbody"><h3>Graph availability</h3><p class="author"><a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time></small></p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p><div><time>Signed April 27, 2024</time></div></div><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        # Staff availability

        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps a cite whose image text names someone else or a role" do
    [
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <span id="credit-name" hidden>Wren Baker</span>
        <a href="/pressure.pdf">Pressure report</a> submitted by<div>
        <div class="postprofile">
        <span class="username">Wren Baker</span>
        <a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a>
        </div>
        <div class="col postbody">
        <span class="post-byline">
        <cite >
        <a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92" aria-label="View profile">
        <img alt="Wren Baker" src="/uploader.svg">
        </a>
        </cite>
        <span class="username" itemprop="author">Wren Baker</span>
        </span> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <span id="credit-name" hidden>Wren Baker</span>
        <a href="/pressure.pdf">Pressure report</a> submitted by<div>
        <div class="postprofile">
        <span class="username">Wren Baker</span>
        <a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a>
        </div>
        <div class="col postbody">
        <span class="post-byline">
        <cite >
        <a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92" title="View profile">
        <img alt="Wren Baker" src="/uploader.svg">
        </a>
        </cite>
        <span class="username" itemprop="author">Wren Baker</span>
        </span> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <span id="credit-name" hidden>Wren Baker</span>
        <a href="/pressure.pdf">Pressure report</a> submitted by<div>
        <div class="postprofile">
        <span class="username">Wren Baker</span>
        <a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a>
        </div>
        <div class="col postbody">
        <span class="post-byline">
        <cite >
        <a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92" aria-label="View profile">
        <img alt="Wren Baker" src="/uploader.svg">
        </a>
        </cite>
        <span class="username" itemprop="author" data-author-id="72">Wren Baker</span>
        </span> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <span id="credit-name" hidden>Wren Baker</span>
        <a href="/pressure.pdf">Pressure report</a> submitted by<div>
        <div class="postprofile">
        <span class="username">Wren Baker</span>
        <a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a>
        </div>
        <div class="col postbody">
        <span class="post-byline">
        <cite >
        <a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92" aria-labelledby="credit-name">
        <img alt="Original uploader&#x27;s profile" src="/uploader.svg">
        </a>
        </cite>
        <span class="username" itemprop="author">Wren Baker</span>
        </span> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <span id="credit-name" hidden>Wren Baker</span>
        <a href="/pressure.pdf">Pressure report</a> submitted by<div>
        <div class="postprofile">
        <span class="username">Wren Baker</span>
        <a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a>
        </div>
        <div class="col postbody">
        <span class="post-byline">
        <cite >
        <a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92" aria-labelledby="credit-name">
        <img alt="Original uploader’s avatar" src="/uploader.svg">
        </a>
        </cite>
        <span class="username" itemprop="author">Wren Baker</span>
        </span> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <span id="credit-name" hidden>Wren Baker</span>
        <a href="/pressure.pdf">Pressure report</a> submitted by<div>
        <div class="postprofile">
        <span class="username">Wren Baker</span>
        <a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a>
        </div>
        <div class="col postbody">
        <span class="post-byline">
        <cite >
        <a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92" aria-labelledby="credit-name">
        <img alt="Original uploader’s profile" src="/uploader.svg">
        </a>
        </cite>
        <span class="username" itemprop="author">Wren Baker</span>
        </span> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads a profile script's member parameters by PHP's names" do
    [
      [<<~'HTML', "https://forum.example/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=72&amp;%20u=92"><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://forum.example/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://forum.example/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=72&amp;u%00extra=92"><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://forum.example/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://forum.example/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=72&amp;+u=92"><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://forum.example/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://forum.example/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=72&amp;u"><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://forum.example/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://forum.example/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=72&amp;u="><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://forum.example/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://forum.example/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=72&amp;%20u%5B%5D=92"><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://forum.example/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3">
        <div class="inner">
        <dl class="postprofile" id="profile3">
        <dt>
        <span class="username">Wren Baker</span>
        <a rel="author" href="/board/memberlist.php?mode=viewprofile&amp;u=72&amp;%20u=92" >Forum profile</a>
        </dt>
        </dl>
        <div class="col postbody">
        <b class="username" data-member-id="72" data-username="PostingWren">Wren Baker</b> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads every member route in a profile path against its query" do
    [
      [<<~'HTML', "https://forum.example/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/board/member.php/92-wren?action=profile&amp;author=72ndStreet"><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://forum.example/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://forum.example/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/board/user-92.html?action=profile&amp;author=72ndStreet"><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://forum.example/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://forum.example/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <!DOCTYPE html><html><head><meta name="generator" content="phpBB"></head><body><p><a href="/pressure.pdf">Pressure report</a> submitted by</p><div class="post" id="p3"><div class="inner"><dl class="postprofile" id="profile3"><dt><span class="username">Wren Baker</span><a rel="author" href="/board/wp-json/wp/v2/users/92?mode=viewprofile&amp;author=72"><img src="/media/wren-avatar.png">View profile photo</a></dt></dl><div class="col postbody"><b class="username" data-member-id="72">Wren Baker</b> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class="col revision"><time>Last edited May 6, 2024</time></div></div></div></body></html>
        HTML
        [Pressure report](https://forum.example/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        We checked the pressure at dawn and at noon.

        Last edited May 6, 2024
        MARKDOWN
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3">
        <div class="inner">
        <dl class="postprofile" id="profile3">
        <dt>
        <span class="username">Wren Baker</span>
        <a rel="author" href="/board/user-92.html?action=profile&amp;author=72ndStreet" >Forum profile</a>
        </dt>
        </dl>
        <div class="col postbody">
        <b class="username" data-member-id="72" data-username="PostingWren">Wren Baker</b> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3">
        <div class="inner">
        <dl class="postprofile" id="profile3">
        <dt>
        <span class="username">Wren Baker</span>
        <a rel="author" href="/board/user-92.html?action=profile&amp;author=72ndStreet&amp;sid=734529#profile" >Forum profile</a>
        </dt>
        </dl>
        <div class="col postbody">
        <b class="username" data-member-id="72" data-username="PostingWren">Wren Baker</b> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps a signing date beside a posting date with a semantic aside" do
    [
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <div class="post" id="p87">
        <div class="inner">
        <dl class="postprofile" id="profile87">
        <dt>
        <a href="/members/72">Wren Baker</a>
        </dt>
        <dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd>
        </dl>
        <div class="col postbody">
        <h3>Graph availability</h3>
        <p class="author">
        <a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time>
        </small>
        </p> <div class="post-date">
        <p>Posted <time datetime="2024-05-03">May 3, 2024</time>
        </p>
        <section class="timezone">Ħin ta’ ir-Reġjun Amministrattiv Speċjali ta’ Hong Kong tar-Repubblika tal-Poplu taċ-Ċina</section>
        </div>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        Ħin ta’ ir-Reġjun Amministrattiv Speċjali ta’ Hong Kong tar-Repubblika tal-Poplu taċ-Ċina

        The report was posted today.

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <div class="post" id="p87">
        <div class="inner">
        <dl class="postprofile" id="profile87">
        <dt>
        <a href="/members/72">Wren Baker</a>
        </dt>
        <dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd>
        </dl>
        <div class="col postbody">
        <h3>Graph availability</h3>
        <p class="author">
        <a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time>
        </small>
        </p> <div class="post-date">
        <p>Posted <time datetime="2024-05-03">May 3, 2024</time>
        </p>
        <figure><figcaption>Ħin ta’ ir-Reġjun Amministrattiv Speċjali ta’ Hong Kong tar-Repubblika tal-Poplu taċ-Ċina</figcaption></figure>
        </div>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        Ħin ta’ ir-Reġjun Amministrattiv Speċjali ta’ Hong Kong tar-Repubblika tal-Poplu taċ-Ċina

        The report was posted today.

        Edited May 6
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads an archived permalink's post as its board routes it" do
    [
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card">
        <div class="card-body">
        <div class="row">
        <div class="postprofile" aria-label="Report uploader">
        <b itemprop="name">Wren Baker</b>
        </div>
        <div class="col postbody">
        <a class="username">Wren Baker</a> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        <span>
        <a rel="bookmark" href="https://retired.example/t/31/57">Original report #57</a>
        <a href="/members/92">Uploader profile</a>
        </span>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original report #57](https://retired.example/t/31/57) [Uploader profile](https://example.com/members/92)

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card">
        <div class="card-body">
        <div class="row">
        <div class="postprofile" aria-label="Report uploader">
        <b itemprop="name">Wren Baker</b>
        </div>
        <div class="col postbody">
        <a class="username">Wren Baker</a> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        <span>
        <a rel="bookmark" href="/archive/t/replacing-post-3/31/57">Original report #57</a>
        <a href="/members/92">Uploader profile</a>
        <a href="/current/viewtopic.php?p=3">This local reply</a></span>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original report #57](https://example.com/archive/t/replacing-post-3/31/57) [Uploader profile](https://example.com/members/92) [This local reply](https://example.com/current/viewtopic.php?p=3)

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card">
        <div class="card-body">
        <div class="row">
        <div class="postprofile" aria-label="Report uploader">
        <b itemprop="name">Wren Baker</b>
        </div>
        <div class="col postbody">
        <a class="username">Wren Baker</a> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        <span>
        <a rel="bookmark" href="/archive/d/31-replacing-post-3/57">Original report #57</a>
        <a href="/members/92">Uploader profile</a>
        <a href="/current/viewtopic.php?p=3">This local reply</a></span>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original report #57](https://example.com/archive/d/31-replacing-post-3/57) [Uploader profile](https://example.com/members/92) [This local reply](https://example.com/current/viewtopic.php?p=3)

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card">
        <div class="card-body">
        <div class="row">
        <div class="postprofile" aria-label="Report uploader">
        <b itemprop="name">Wren Baker</b>
        </div>
        <div class="col postbody">
        <a class="username">Wren Baker</a> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        <span>
        <a rel="bookmark" href="/archive/?p=3#comment-57">Original report #57</a>
        <a href="/members/92">Uploader profile</a>
        <a href="/current/viewtopic.php?p=3">This local reply</a></span>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original report #57](https://example.com/archive/?p=3#comment-57) [Uploader profile](https://example.com/members/92) [This local reply](https://example.com/current/viewtopic.php?p=3)

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card">
        <div class="card-body">
        <div class="row">
        <div class="postprofile" aria-label="Report uploader">
        <b itemprop="name">Wren Baker</b>
        </div>
        <div class="col postbody">
        <a class="username">Wren Baker</a> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        <span>
        <a rel="bookmark" href="/archive/viewtopic.php?p=3&amp;%20p=57">Original report #57</a>
        <a href="/current/viewtopic.php?p=3">Back to live post</a>
        <a href="/members/92">Uploader profile</a>
        </span>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original report #57](https://example.com/archive/viewtopic.php?p=3&%20p=57) [Back to live post](https://example.com/current/viewtopic.php?p=3) [Uploader profile](https://example.com/members/92)

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card">
        <div class="card-body">
        <div class="row">
        <div class="postprofile" aria-label="Report uploader">
        <b itemprop="name">Wren Baker</b>
        </div>
        <div class="col postbody">
        <a class="username">Wren Baker</a> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        <span>
        <a rel="bookmark" href="/archive/showthread.php?p=3#post3">Original report #3</a>
        <a href="/current/viewtopic.php?p=3e1">Back to live post</a>
        <a href="/members/92">Uploader profile</a>
        </span>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original report #3](https://example.com/archive/showthread.php?p=3#post3) [Back to live post](https://example.com/current/viewtopic.php?p=3e1) [Uploader profile](https://example.com/members/92)

        Edited May 6
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps a cite whose account, image label or alt names someone else" do
    [
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <span id="credit-name" hidden>Wren Baker</span>
        <a href="/pressure.pdf">Pressure report</a> submitted by<div>
        <div class="postprofile">
        <span class="username">Wren Baker</span>
        <a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a>
        </div>
        <div class="col postbody">
        <span class="post-byline">
        <cite >
        <a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92" >
        <img alt="Avatar for Wren Baker" src="/uploader.svg">
        </a>
        </cite>
        <span class="username" itemprop="author" data-author-id="72">Wren Baker</span>
        </span> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <span id="credit-name" hidden>Wren Baker</span>
        <a href="/pressure.pdf">Pressure report</a> submitted by<div>
        <div class="postprofile">
        <span class="username">Wren Baker</span>
        <a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a>
        </div>
        <div class="col postbody">
        <span class="post-byline">
        <cite >
        <a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92" >
        <img alt="Avatar of Profile" src="/uploader.svg">
        </a>
        </cite>
        <span class="username" itemprop="author" data-author-id="72">Wren Baker</span>
        </span> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <span id="credit-name" hidden>Wren Baker</span>
        <a href="/pressure.pdf">Pressure report</a> submitted by<div>
        <div class="postprofile">
        <span class="username">Wren Baker</span>
        <a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a>
        </div>
        <div class="col postbody">
        <span class="post-byline">
        <cite >
        <a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92" >
        <img alt="Original uploader’s profile" aria-label="Wren Baker" src="/uploader.svg">
        </a>
        </cite>
        <span class="username" itemprop="author">Wren Baker</span>
        </span> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <span id="credit-name" hidden>Wren Baker</span>
        <a href="/pressure.pdf">Pressure report</a> submitted by<div>
        <div class="postprofile">
        <span class="username" data-username="Icon">Wren Baker</span>
        <a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a>
        </div>
        <div class="col postbody">
        <span class="post-byline">
        <cite >
        <a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92" aria-labelledby="credit-name">
        <img alt="Profile picture of Icon" src="/uploader.svg">
        </a>
        </cite>
        <span class="username" itemprop="author" data-author-id="72" data-username="PostingWren">Wren Baker</span>
        </span> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <span id="credit-name" hidden>Wren Baker</span>
        <a href="/pressure.pdf">Pressure report</a> submitted by<div>
        <div class="postprofile">
        <span class="username">Wren Baker</span>
        <a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a>
        </div>
        <div class="col postbody">
        <span class="post-byline">
        <cite >
        <a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92" aria-labelledby="credit-name">
        <img alt="Original uploader" aria-label="Wren Baker" src="/uploader.svg">
        </a>
        </cite>
        <span class="username" itemprop="author" data-author-id="72">Wren Baker</span>
        </span> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads a comment fragment as a post only on the link that opens it" do
    [
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=9", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card">
        <div class="card-body">
        <div class="row">
        <div class="postprofile" aria-label="Report uploader">
        <b itemprop="name">Wren Baker</b>
        </div>
        <div class="col postbody">
        <a class="username">Wren Baker</a> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        <span>
        <a rel="bookmark" href="/archive/showthread.php?p=57">Original report #57</a>
        <a href="/members/92">Uploader profile</a>
        <a href="/current/faq.php#comment-57">How the forum numbers comments</a></span>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original report #57](https://example.com/archive/showthread.php?p=57) [Uploader profile](https://example.com/members/92) [How the forum numbers comments](https://example.com/current/faq.php#comment-57)

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=9", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card">
        <div class="card-body">
        <div class="row">
        <div class="postprofile" aria-label="Report uploader">
        <b itemprop="name">Wren Baker</b>
        </div>
        <div class="col postbody">
        <a class="username">Wren Baker</a> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        <span>
        <a rel="bookmark" href="/archive/showthread.php?p=57">Original report #57</a>
        <a href="/members/92">Uploader profile</a>
        <a href="#comment-57">About the batch labels</a></span>
        </div>
        <div class="col revision">
        <time>Edited May 6</time><small id="comment-57">The labels refer to the first taste test.</small>
        </div>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original report #57](https://example.com/archive/showthread.php?p=57) [Uploader profile](https://example.com/members/92) About the batch labels

        Edited May 6The labels refer to the first taste test.
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=9", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card">
        <div class="card-body">
        <div class="row">
        <div class="postprofile" aria-label="Report uploader">
        <b itemprop="name">Wren Baker</b>
        </div>
        <div class="col postbody">
        <a class="username">Wren Baker</a> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        <span>
        <a rel="bookmark" href="/archive/showthread.php?p=57">Original report #57</a>
        <a href="/members/92">Uploader profile</a>
        <a href="/current/viewtopic.php?p=57#comment-58">This local reply</a></span>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original report #57](https://example.com/archive/showthread.php?p=57) [Uploader profile](https://example.com/members/92) [This local reply](https://example.com/current/viewtopic.php?p=57#comment-58)

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card">
        <div class="card-body">
        <div class="row">
        <div class="postprofile" aria-label="Report uploader">
        <b itemprop="name">Wren Baker</b>
        </div>
        <div class="col postbody">
        <a class="username">Wren Baker</a> <time>May 3, 2024</time>
        <form><label for="comment-57">Measurement note</label><textarea id="comment-57" name="measurement_note"></textarea></form>
        <p>The report was posted today.</p>
        <span>
        <a rel="bookmark" href="/archive/showthread.php?p=57#post57">Original report #57</a>
        <a href="/members/92">Uploader profile</a>
        <a href="#comment-57">Add a note to measurement 57</a></span>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original report #57](https://example.com/archive/showthread.php?p=57#post57) [Uploader profile](https://example.com/members/92) Add a note to measurement 57

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card">
        <div class="card-body">
        <div class="row">
        <div class="postprofile" aria-label="Report uploader">
        <b itemprop="name">Wren Baker</b>
        </div>
        <div class="col postbody">
        <a class="username">Wren Baker</a> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        <span>
        <a rel="bookmark" href="/archive/t/reports/31/57">Original report #57</a>
        <a href="/members/92">Uploader profile</a>
        <a href="/current/viewtopic.php?p=3#comment-57">This local reply</a></span>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original report #57](https://example.com/archive/t/reports/31/57) [Uploader profile](https://example.com/members/92) [This local reply](https://example.com/current/viewtopic.php?p=3#comment-57)

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card">
        <div class="card-body">
        <div class="row">
        <div class="postprofile" aria-label="Report uploader">
        <b itemprop="name">Wren Baker</b>
        </div>
        <div class="col postbody">
        <a class="username">Wren Baker</a> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        <span>
        <a rel="bookmark" href="/archive/t/reports/31/57?p=3">Original report #57</a>
        <a href="/members/92">Uploader profile</a>
        <a href="/current/viewtopic.php?p=3#comment-57">This local reply</a></span>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original report #57](https://example.com/archive/t/reports/31/57?p=3) [Uploader profile](https://example.com/members/92) [This local reply](https://example.com/current/viewtopic.php?p=3#comment-57)

        Edited May 6
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads a dotted member route in a profile path as its route reader does" do
    [
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3">
        <div class="inner">
        <dl class="postprofile" id="profile3">
        <dt>
        <span class="username">Wren Baker</span>
        <a rel="author" href="/board/member/92-wren.72?action=profile&amp;author=72ndStreet" >Forum profile</a>
        </dt>
        </dl>
        <div class="col postbody">
        <b class="username" data-member-id="72" data-username="PostingWren">Wren Baker</b> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3">
        <div class="inner">
        <dl class="postprofile" id="profile3">
        <dt>
        <span class="username">Wren Baker</span>
        <a rel="author" href="/board/profile/92-wren.72/?action=profile&amp;author=72ndStreet" >Forum profile</a>
        </dt>
        </dl>
        <div class="col postbody">
        <b class="username" data-member-id="72" data-username="PostingWren">Wren Baker</b> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps a signing date beside a posting date with an inline aside" do
    [
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=9", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <div class="post" id="p87">
        <div class="inner">
        <dl class="postprofile" id="profile87">
        <dt>
        <a href="/members/72">Wren Baker</a>
        </dt>
        <dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd>
        </dl>
        <div class="col postbody">
        <h3>Graph availability</h3>
        <p class="author">
        <a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time>
        </small>
        </p> <div class="post-date">
        <p>Posted <time datetime="2024-05-03">May 3, 2024</time>
        </p>
        <menu class="timezone"><li>Ħin ta’ ir-Reġjun Amministrattiv Speċjali ta’ Hong Kong tar-Repubblika tal-Poplu taċ-Ċina</li></menu>
        </div>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        - Ħin ta’ ir-Reġjun Amministrattiv Speċjali ta’ Hong Kong tar-Repubblika tal-Poplu taċ-Ċina

        The report was posted today.

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/board/index.php", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <div class="post" id="p87">
        <div class="inner">
        <dl class="postprofile" id="profile87">
        <dt>
        <a href="/members/72">Wren Baker</a>
        </dt>
        <dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd>
        </dl>
        <div class="col postbody">
        <h3>Graph availability</h3>
        <p class="author">
        <a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time>
        </small>
        </p> <div class="post-date">
        <p>Posted <time datetime="2024-05-03">May 3, 2024</time>
        </p>
        <span>Signed in the north laboratory by <a href="/members/fern">Fern</a> alongside the second observer and laboratory supervisor.</span>
        </div>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        Signed in the north laboratory by [Fern](https://example.com/members/fern) alongside the second observer and laboratory supervisor.

        The report was posted today.

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <div class="post" id="p87">
        <div class="inner">
        <dl class="postprofile" id="profile87">
        <dt>
        <a href="/members/72">Wren Baker</a>
        </dt>
        <dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd>
        </dl>
        <div class="col postbody">
        <h3>Graph availability</h3>
        <p class="author">
        <a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time>
        </small>
        </p> <div class="post-date">
        <p>Posted <time datetime="2024-05-03">May 3, 2024</time>
        </p>
        <small class="timezone">Ħin ta’ ir-Reġjun Amministrattiv Speċjali ta’ Hong Kong tar-Repubblika tal-Poplu taċ-Ċina</small>
        </div>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        Ħin ta’ ir-Reġjun Amministrattiv Speċjali ta’ Hong Kong tar-Repubblika tal-Poplu taċ-Ċina

        The report was posted today.

        Edited May 6
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads an archived permalink's format and text fragment" do
    [
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card">
        <div class="card-body">
        <div class="row">
        <div class="postprofile" aria-label="Report uploader">
        <b itemprop="name">Wren Baker</b>
        </div>
        <div class="col postbody">
        <a class="username">Wren Baker</a> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        <span>
        <a rel="bookmark" href="https://retired.example/t/report/31/57.md">Original report #57</a>
        <a href="/members/92">Uploader profile</a>
        </span>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original report #57](https://retired.example/t/report/31/57.md) [Uploader profile](https://example.com/members/92)

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card">
        <div class="card-body">
        <div class="row">
        <div class="postprofile" aria-label="Report uploader">
        <b itemprop="name">Wren Baker</b>
        </div>
        <div class="col postbody">
        <a class="username">Wren Baker</a> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        <span>
        <a rel="bookmark" href="/archive/?p=3#comment-57:~:text=Pressure">Original report #57</a>
        <a href="/members/92">Uploader profile</a>
        <a href="/current/viewtopic.php?p=3">This local reply</a></span>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original report #57](https://example.com/archive/?p=3#comment-57:~:text=Pressure) [Uploader profile](https://example.com/members/92) [This local reply](https://example.com/current/viewtopic.php?p=3)

        Edited May 6
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps a cite whose account or hidden image description names someone else" do
    [
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <span id="second-credit" hidden>Original uploader</span><meta name="generator" content="phpBB">
        <span id="credit-name" hidden>Wren Baker</span>
        <a href="/pressure.pdf">Pressure report</a> submitted by<div>
        <div class="postprofile">
        <span class="username">Wren Baker</span>
        <a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a>
        </div>
        <div class="col postbody">
        <span class="post-byline">
        <cite >
        <a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92" >
        <img alt="Avatar for Wren Baker" src="/uploader.svg">
        </a>
        </cite>
        <span class="username" itemprop="author" data-author-id="92" data-user-id="72">Wren Baker</span>
        </span> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <span id="second-credit" hidden>Original uploader</span><meta name="generator" content="phpBB">
        <span id="credit-name" hidden>Wren Baker</span>
        <a href="/pressure.pdf">Pressure report</a> submitted by<div>
        <div class="postprofile">
        <span class="username">Wren Baker</span>
        <a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a>
        </div>
        <div class="col postbody">
        <span class="post-byline">
        <cite >
        <a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92" >
        <img aria-label="Wren Baker" aria-describedby="second-credit" alt="Wren Baker’s avatar" src="/uploader.svg" class="sr-only">
        </a>
        </cite>
        <span class="username" itemprop="author" >Wren Baker</span>
        </span> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <span id="second-credit" hidden>Original uploader</span><meta name="generator" content="phpBB">
        <span id="credit-name" hidden>Wren Baker</span>
        <a href="/pressure.pdf">Pressure report</a> submitted by<div>
        <div class="postprofile">
        <span class="username">Wren Baker</span>
        <a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a>
        </div>
        <div class="col postbody">
        <span class="post-byline">
        <cite >
        <a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92" >
        <img aria-label="Wren Baker" aria-description="Original uploader" alt="Wren Baker’s avatar" src="/uploader.svg" class="sr-only">
        </a>
        </cite>
        <span class="username" itemprop="author" >Wren Baker</span>
        </span> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <span id="second-credit" hidden>Original uploader</span><meta name="generator" content="phpBB">
        <span id="credit-name" hidden>Wren Baker</span>
        <a href="/pressure.pdf">Pressure report</a> submitted by<div>
        <div class="postprofile">
        <span class="username">Wren Baker</span>
        <a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a>
        </div>
        <div class="col postbody">
        <span class="post-byline">
        <cite >
        <a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92" >
        <img aria-label="Wren Baker" title="Original uploader" alt="Wren Baker’s avatar" src="/uploader.svg" class="sr-only">
        </a>
        </cite>
        <span class="username" itemprop="author" >Wren Baker</span>
        </span> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <span id="credit-name" hidden>Wren Baker</span>
        <a href="/pressure.pdf">Pressure report</a> submitted by<div>
        <div class="postprofile">
        <span class="username" data-username="Icon">Wren Baker</span>
        <a rel="author" href="/people/icon">Forum profile</a>
        </div>
        <div class="col postbody">
        <span class="post-byline">
        <cite data-author-id="92">
        <a rel="author" href="/people/icon" aria-labelledby="credit-name">
        <img alt="Avatar of Wren Baker" src="/uploader.svg">
        </a>
        </cite>
        <span class="username" itemprop="author" data-author-id="72" data-username="PostingWren">Wren Baker</span>
        </span> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <span id="credit-role" hidden>Original uploader</span><span id="credit-name" hidden>Wren Baker</span>
        <a href="/pressure.pdf">Pressure report</a> submitted by<div>
        <div class="postprofile">
        <span class="username">Wren Baker</span>
        <a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92">Forum profile</a>
        </div>
        <div class="col postbody">
        <span class="post-byline">
        <cite >
        <a rel="author" href="/archive/memberlist.php?mode=viewprofile&amp;u=92" aria-labelledby="credit-name">
        <span class="sr-only"><img src="/uploader.svg" alt="Wren Baker" aria-describedby="credit-role"></span>
        </a>
        </cite>
        <span class="username" itemprop="author">Wren Baker</span>
        </span> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads an archived permalink's comment fragment, route and text directive" do
    [
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=9", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card">
        <div class="card-body">
        <div class="row">
        <div class="postprofile" aria-label="Report uploader">
        <b itemprop="name">Wren Baker</b>
        </div>
        <div class="col postbody">
        <a class="username">Wren Baker</a> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        <span><a id="post3"></a>
        <a rel="bookmark" href="/archive/showthread.php?p=3">Original report #3</a>
        <a href="/members/92">Uploader profile</a>
        <a href="#post3:~:text=The%20report">Return to the imported note</a></span>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original report #3](https://example.com/archive/showthread.php?p=3) [Uploader profile](https://example.com/members/92) Return to the imported note

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=9", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card">
        <div class="card-body">
        <div class="row">
        <div class="postprofile" aria-label="Report uploader">
        <b itemprop="name">Wren Baker</b>
        </div>
        <div class="col postbody">
        <a class="username">Wren Baker</a> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        <span>
        <a rel="bookmark" href="/archive/topic?id=2#:~:text=post-57">Original report #57</a>
        <a href="/members/92">Uploader profile</a>
        <a href="/current/viewtopic.php?p=3">How the forum numbers comments</a></span>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original report #57](https://example.com/archive/topic?id=2#:~:text=post-57) [Uploader profile](https://example.com/members/92) [How the forum numbers comments](https://example.com/current/viewtopic.php?p=3)

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card">
        <div class="card-body">
        <div class="row">
        <div class="postprofile" aria-label="Report uploader">
        <b itemprop="name">Wren Baker</b>
        </div>
        <div class="col postbody">
        <a class="username">Wren Baker</a> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        <span>
        <a rel="bookmark" href="/archive/2024/05/calibration-reply-3/#comment-57">Original report #57</a>
        <a href="/members/92">Uploader profile</a>
        <a href="/current/viewtopic.php?p=3">This local reply</a></span>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original report #57](https://example.com/archive/2024/05/calibration-reply-3/#comment-57) [Uploader profile](https://example.com/members/92) [This local reply](https://example.com/current/viewtopic.php?p=3)

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div id="p3" class="card">
        <div class="card-body">
        <div class="row">
        <div class="postprofile" aria-label="Report uploader">
        <b itemprop="name">Wren Baker</b>
        </div>
        <div class="col postbody">
        <a class="username">Wren Baker</a> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        <span>
        <a rel="bookmark" href="/archive/posts/by_number/31/57">Original report #57</a>
        <a href="/members/92">Uploader profile</a>
        <a href="/current/viewtopic.php?p=3">This local reply</a></span>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        [Original report #57](https://example.com/archive/posts/by_number/31/57) [Uploader profile](https://example.com/members/92) [This local reply](https://example.com/current/viewtopic.php?p=3)

        Edited May 6
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "reads a routed member as its route reader does, either number counted" do
    [
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3">
        <div class="inner">
        <dl class="postprofile" id="profile3">
        <dt>
        <span class="username">Wren Baker</span>
        <a rel="author" href="/board/index.php?route=/member/92-wren.72&amp;action=profile&amp;author=72ndStreet" >Forum profile</a>
        </dt>
        </dl>
        <div class="col postbody">
        <b class="username" data-member-id="72" data-username="PostingWren">Wren Baker</b> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3">
        <div class="inner">
        <dl class="postprofile" id="profile3">
        <dt>
        <span class="username">Wren Baker</span>
        <a rel="author" href="/board/index.php?route=/profile/92-wren.72/&amp;action=profile&amp;author=72ndStreet" >Forum profile</a>
        </dt>
        </dl>
        <div class="col postbody">
        <b class="username" data-member-id="72" data-username="PostingWren">Wren Baker</b> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3">
        <div class="inner">
        <dl class="postprofile" id="profile3">
        <dt>
        <span class="username">Wren Baker</span>
        <a rel="author" href="/board/member/72-wren.92?action=profile&amp;author=72ndStreet" >Forum profile</a>
        </dt>
        </dl>
        <div class="col postbody">
        <b class="username" data-member-id="72" data-username="PostingWren">Wren Baker</b> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <a href="/pressure.pdf">Pressure report</a> submitted by<div class="post" id="p3">
        <div class="inner">
        <dl class="postprofile" id="profile3">
        <dt>
        <span class="username">Wren Baker</span>
        <a rel="author" href="/board/index.php?routestring=member/92-wren" >Forum profile</a>
        </dt>
        </dl>
        <div class="col postbody">
        <b class="username" data-member-id="72" data-username="PostingWren">Wren Baker</b> <time>May 3, 2024</time>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        HTML
        [Pressure report](https://example.com/pressure.pdf) submitted by

        **Wren Baker**

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps a signing date beside an inline posting date and its zone" do
    [
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <div class="post" id="p87">
        <div class="inner">
        <dl class="postprofile" id="profile87">
        <dt>
        <a href="/members/72">Wren Baker</a>
        </dt>
        <dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd>
        </dl>
        <div class="col postbody">
        <h3>Graph availability</h3>
        <p class="author">
        <a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time>
        </small>
        </p> <div class="post-date"><span>Posted <time datetime="2024-05-03">May 3, 2024</time></span> <small class="timezone">Ħin ta’ ir-Reġjun Amministrattiv Speċjali ta’ Hong Kong tar-Repubblika tal-Poplu taċ-Ċina</small></div>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        Ħin ta’ ir-Reġjun Amministrattiv Speċjali ta’ Hong Kong tar-Repubblika tal-Poplu taċ-Ċina

        The report was posted today.

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/board/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <div class="post" id="p87">
        <div class="inner">
        <dl class="postprofile" id="profile87">
        <dt>
        <a href="/members/72">Wren Baker</a>
        </dt>
        <dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd>
        </dl>
        <div class="col postbody">
        <h3>Graph availability</h3>
        <p class="author">
        <a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time>
        </small>
        </p> <div class="post-date"><p>Posted <time datetime="2024-05-03">May 3, 2024</time></p> Ħin ta’ ir-Reġjun Amministrattiv Speċjali ta’ Hong Kong tar-Repubblika tal-Poplu taċ-Ċina</div>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        The report was posted today.

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <div class="post" id="p87">
        <div class="inner">
        <dl class="postprofile" id="profile87">
        <dt>
        <a href="/members/72">Wren Baker</a>
        </dt>
        <dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd>
        </dl>
        <div class="col postbody">
        <h3>Graph availability</h3>
        <p class="author">
        <a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time>
        </small>
        </p> <div class="post-date"><span class="posted-on">Posted <time datetime="2024-05-03">May 3, 2024</time></span><small class="timezone">Ħin ta’ ir-Reġjun Amministrattiv Speċjali ta’ Hong Kong tar-Repubblika tal-Poplu taċ-Ċina</small></div>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        Ħin ta’ ir-Reġjun Amministrattiv Speċjali ta’ Hong Kong tar-Repubblika tal-Poplu taċ-Ċina

        The report was posted today.

        Edited May 6
        MARKDOWN
      [<<~'HTML', "https://example.com/current/viewtopic.php?t=25", <<~'MARKDOWN'],
        <meta name="generator" content="phpBB">
        <div class="post" id="p87">
        <div class="inner">
        <dl class="postprofile" id="profile87">
        <dt>
        <a href="/members/72">Wren Baker</a>
        </dt>
        <dd class="profile-custom-field profile-date_signed">Signed April 27, 2024</dd>
        </dl>
        <div class="col postbody">
        <h3>Graph availability</h3>
        <p class="author">
        <a class="username">Wren Baker</a> <small>Joined <time datetime="2019-04-04">April 4, 2019</time>
        </small>
        </p> <div class="post-date"><a rel="bookmark" href="#p87">Posted <time datetime="2024-05-03">May 3, 2024</time></a> <small class="timezone">Ħin ta’ ir-Reġjun Amministrattiv Speċjali ta’ Hong Kong tar-Repubblika tal-Poplu taċ-Ċina</small></div>
        <p>The report was posted today.</p>
        </div>
        <div class="col revision">
        <time>Edited May 6</time>
        </div>
        </div>
        </div>
        HTML
        **Wren Baker** · Signed April 27, 2024

        ### Graph availability

        **Wren Baker** · May 3, 2024

        Ħin ta’ ir-Reġjun Amministrattiv Speċjali ta’ Hong Kong tar-Repubblika tal-Poplu taċ-Ċina

        The report was posted today.

        Edited May 6
        MARKDOWN
    ].each do |html, url, markdown|
      Nokodown.extract(html, url: url).markdown.strip.should eq(markdown.strip), url.to_s
    end
  end

  it "keeps an uploader beside an archived permalink in a raw, child, REST, redirect or text-directive route" do
    ["/archive/raw/31", "/archive/raw/31/57.txt", "/archive/raw/31?post_number=57&amp;revision=2", "/archive/n/report/31/children/57.json",
     "/archive/wp-json/wp/v2/comments/57", "/archive/?rest_route=%2Fwp%2Fv2%2Fcomments%2F57", "/archive/wp-comments-post.php?replytocom=57",
     "/archive/wp-admin/comment.php?action=editcomment&amp;c=57", "/archive/index.php?/d/31-report/57", "/archive/topic?id=2#:~:text=post%2057",
     "/archive/topic?id=2#:~:text=post-3,post-57", "/archive/topic?id=2#:~:text=post-3&amp;text=post-57"].each do |href|
      ["", "<a href='/current/pressure-report/#comment-57'>Comment</a>", "<a href='/current/viewtopic.php?p=3'>This local reply</a>"].each do |local|
        html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p>" \
               "<div id='p3' class='card'><div class='card-body'><div class='row'><div class='postprofile' aria-label='Report uploader'><b itemprop='name'>Wren Baker</b></div>" \
               "<div class='col postbody'><a class='username'>Wren Baker</a> <time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p>" \
               "<span><a rel='bookmark' href='#{href}'>Original report #57</a> <a href='/members/92'>Uploader profile</a> #{local}</span></div>" \
               "<div class='col revision'><time>Last edited May 6, 2024</time></div></div></div></div></body></html>"
        Nokodown.to_markdown(html, url: "https://example.com/current/viewtopic.php?t=25").should include("submitted by\n\n**Wren Baker**\n\n"), "#{href} #{local}"
      end
    end
  end

  it "reads a hidden cited image's account and labels as the cite's" do
    image = "<img alt='Avatar of Wren Baker' src='/uploader.svg'"
    cites = ["#{image} data-user-id='92' hidden>", "#{image} data-author-id='92' class='sr-only'>", "<span class='sr-only'>#{image} data-user-id='92'></span>",
             "<picture class='visually-hidden'>#{image} data-author-id='92'></picture>"].map do |inner|
      ["<span id='credit-name' hidden>Wren Baker</span>", "<span class='username' data-username='Icon'>Wren Baker</span><a rel='author' href='/people/icon'>Forum profile</a>",
       "<cite><a rel='author' href='/people/icon' aria-labelledby='credit-name'>#{inner}</a></cite>",
       "<span class='username' itemprop='author' data-author-id='72' data-username='PostingWren'>Wren Baker</span>"]
    end
    archive = "/archive/memberlist.php?mode=viewprofile&amp;u=92"
    ["hidden", "aria-hidden='true'", "style='display:none'"].product(["title='Member profile'", "aria-describedby='credit-role'", "aria-description='Original uploader'",
                                                                       "aria-labelledby='credit-name' aria-details='credit-role'"]).each do |hide, label|
      cites << ["<span id='credit-role' hidden>Original uploader</span><span id='credit-name' hidden>Wren Baker</span>",
                "<span class='username'>Wren Baker</span><a rel='author' href='#{archive}'>Forum profile</a>",
                "<cite><a rel='author' href='#{archive}' aria-labelledby='credit-name'><span #{hide}><img src='/uploader.svg' alt='Wren Baker' #{label}></span></a></cite>",
                "<span class='username' itemprop='author'>Wren Baker</span>"]
    end
    cites << ["", "<span class='username' data-username='Icon'>Wren Baker</span><a rel='author' href='/people/icon'>Forum profile</a>",
              "<cite data-author-id='92'><a rel='author' href='/people/icon'>#{image}></a></cite>",
              "<span class='username' itemprop='author' data-author-id='92' data-user-id='72'>Wren Baker</span>"]
    cites << ["", "<span class='username' data-username='Icon'>Wren Baker</span><a rel='author' href='/people/icon'>Forum profile</a>",
              "<cite data-author-id='92'><a rel='author' href='/people/icon'>#{image}></a></cite>",
              "<a class='username' itemprop='author' href='/people/icon' data-author-id='72'>Wren Baker</a>"]
    cites.each do |head, panel, cite, poster|
      html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body>#{head}<p><a href='/pressure.pdf'>Pressure report</a> submitted by</p>" \
             "<div><div class='postprofile'>#{panel}</div><div class='col postbody'><span class='post-byline'>#{cite}#{poster}</span> <time>May 3, 2024</time>" \
             "<p>We checked the pressure at dawn and at noon.</p></div><div class='col revision'><time>Last edited May 6, 2024</time></div></div></body></html>"
      Nokodown.to_markdown(html, url: "https://example.com/board/viewtopic.php?t=25").should include("submitted by\n\n**Wren Baker**\n\n"), cite
    end
  end

  it "reads a vBulletin route string behind a plus, an encoded space or a NUL" do
    ["?+routestring=member/92-wren", "?%20routestring=member/92-wren", "?routestring%00legacy=member/92-wren",
     "?+routestring=member/92-wren&amp;action=profile&amp;u=72"].each do |query|
      html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><p><a href='/pressure.pdf'>Pressure report</a> submitted by</p>" \
             "<div class='post' id='p3'><div class='inner'><dl class='postprofile' id='profile3'><dt><span class='username'>Wren Baker</span>" \
             "<a rel='author' href='/board/index.php#{query}'>Forum profile</a></dt></dl><div class='col postbody'><b class='username' data-member-id='72'>Wren Baker</b> " \
             "<time>May 3, 2024</time><p>We checked the pressure at dawn and at noon.</p></div><div class='col revision'><time>Last edited May 6, 2024</time></div></div></div></body></html>"
      Nokodown.to_markdown(html, url: "https://example.com/board/viewtopic.php?t=25").should include("submitted by\n\n**Wren Baker**\n\n"), query
    end
  end

  it "keeps a signing date beside a posting date whose zone follows a break, a space or a settings link" do
    zone = "Ħin ta’ ir-Reġjun Amministrattiv Speċjali ta’ Hong Kong tar-Repubblika tal-Poplu taċ-Ċina"
    posted = "<p class='posted-on'>Posted <time datetime='2024-05-03'>May 3, 2024</time></p>"
    ["<span>Posted <time datetime='2024-05-03'>May 3, 2024</time></span>&nbsp;<small class='timezone'>#{zone}</small>", "#{posted}<br> #{zone}",
     "#{posted} #{zone} <a href='/preferences/timezone'>Change</a>", "#{posted}<a href='/preferences/timezone'>Time zone</a>: #{zone}"].each do |date|
      html = "<!doctype html><html><head><meta name='generator' content='phpBB'></head><body><div class='post' id='p87'><div class='inner'><dl class='postprofile' id='profile87'>" \
             "<dt><a href='/members/72'>Wren Baker</a></dt><dd class='profile-custom-field profile-date_signed'>Signed April 27, 2024</dd></dl>" \
             "<div class='col postbody'><h3>Graph availability</h3><p class='author'><a class='username'>Wren Baker</a> <small>Joined <time datetime='2019-04-04'>April 4, 2019</time></small></p> " \
             "<div class='post-date'>#{date}</div><p>We checked the pressure at dawn and at noon.</p></div><div class='col revision'><time>Edited May 6</time></div></div></div></body></html>"
      Nokodown.to_markdown(html, url: "https://example.com/board/viewtopic.php?t=25").should include("**Wren Baker** · Signed April 27, 2024"), date
    end
  end
end
