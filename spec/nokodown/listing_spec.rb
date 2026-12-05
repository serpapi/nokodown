# frozen_string_literal: true

RSpec.describe Nokodown::Listing do
  def roots(*htmls)
    doc = Nokolexbor::HTML("<body>#{htmls.map { |html| "<div class='content'>#{html}</div>" }.join}</body>")
    Nokodown::Dom.assign_keys(doc.at_css("body"))
    doc.css("div.content").to_a
  end

  def items(*htmls)
    described_class.items(roots(*htmls)).map { |item| item["class"] || item.name }
  end

  def post(index, heading: "<h2><a href='/posts/#{index}'>Post #{index}</a></h2>", extra: "")
    "<div class='post-item'>#{heading}#{extra}<p>#{'Our gardeners explain the method step by step, with photos. ' * 2}</p></div>"
  end

  def posts(count = 3, **options)
    Array.new(count) { |index| post(index, **options) }.join
  end

  it "finds the run of teasers that holds most of the text" do
    items("<div class='posts'>#{posts}</div><p>Page 1 of 4</p>").should == ["post-item"] * 3
  end

  it "counts every run toward the text, so a shop's products with only prices for text count beside its posts" do
    products = Array.new(4) { |index| "<li class='product'><h4><a href='/p/#{index}'>Bowl #{index}</a></h4><span>$8.99</span></li>" }

    items("<ul class='grid'>#{products.join}</ul><div class='posts'>#{posts}</div>").should include("product")
  end

  it "leaves out menus, whose items have no linked title" do
    menu = Array.new(4) { |index| "<li class='menu-item'><a href='/section/#{index}'>Section #{index}</a></li>" }

    items("<ul class='menu'>#{menu.join}</ul><div class='posts'>#{posts}</div>").should_not include("menu-item")
  end

  it "leaves out a thread's posts, which have no linked title" do
    replies = Array.new(4) { |index| "<article class='message'><a href='/members/#{index}'>member#{index}</a><p>#{'I tried that and it worked. ' * 4}</p></article>" }

    items(replies.join).should == []
  end

  it "leaves out a run that holds little of the text" do
    essay = "<p>#{'The essay goes on for a long while about soil, water and the patience gardens ask for. ' * 20}</p>"

    items(essay + posts).should == []
  end

  it "measures a run against the text of every root" do
    essay = "<p>#{'The essay goes on for a long while about soil, water and the patience gardens ask for. ' * 20}</p>"

    items(posts, essay).should == []
  end

  it "leaves out sections whose headings link to themselves" do
    sections = posts(heading: "<h2><a href='#part'>Part</a></h2>", extra: "<a href='/ref'>ref</a>")

    items(sections).should == []
  end

  it "leaves out items with more headings than a title and a subtitle" do
    items(posts(heading: "<h2><a href='/a'>Title</a></h2><h3>Subtitle</h3><h3>Another section</h3>")).should == []
  end

  it "leaves out reference entries that hold signatures or code" do
    items(posts(extra: "<table><tr><td>int f(int n)</td></tr></table>")).should == []
  end

  it "leaves out runs in a table, so keeping them cannot change how the table is judged" do
    items("<table><tr><td>#{posts}</td><td>x</td></tr></table>").should == []
  end

  it "reads no counts on a page without a run of teasers" do
    Nokodown::Stats.should_not_receive(:new)

    items("<p>#{'Plain prose with no teasers in it. ' * 10}</p>").should == []
  end
end
