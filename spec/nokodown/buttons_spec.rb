# frozen_string_literal: true

RSpec.describe "Buttons in the main content" do
  let(:opening) { "<p>The kettle boils a litre of water in under three minutes, and the base swivels for left and right handed use.</p>" }
  let(:closing) { "<p>After two months of daily use the steel shows no marks, and the filter still lifts out without a tool.</p>" }

  def page(body)
    html = "<html><head><title>Offer</title></head><body><main><h1>Offer</h1>#{opening}#{body}#{closing}</main></body></html>"
    Nokodown.to_markdown(html, url: "https://example.com/offer")
  end

  it "keeps the text of a button that a sentence runs through" do
    page('<p>Buy more, save more. Use coupon code <button class="copy">SPRING</button> at checkout.</p>')
      .should include("Buy more, save more. Use coupon code SPRING at checkout.")
    page("<form><p>Enter the promo code <button>SPRING</button> to see the new total for your basket.</p></form>")
      .should include("Enter the promo code SPRING to see the new total for your basket.")
  end

  it "keeps it when the main content is cleaned as a fragment" do
    convert_content("#{opening}<p>Use coupon code <button>SPRING</button> at checkout.</p>")
      .should include("Use coupon code SPRING at checkout.")
  end

  it "drops a button that ends a line or stands alone" do
    markdown = page("<p>We are sorry the shirt did not fit. We have ...<button>See more</button></p><p><button>Add to cart</button></p>")

    markdown.should include("We are sorry the shirt did not fit. We have ...")
    markdown.should_not include("See more")
    markdown.should_not include("Add to cart")
  end

  it "sets the text of the button apart from the words it touches" do
    page("<p>The guide was written by professor<button>Thomas W. Malone,</button> the founding director of the centre.</p>")
      .should include("The guide was written by professor Thomas W. Malone, the founding director of the centre.")
    page("<p>Type the word<button>SPRING</button>into the box at checkout.</p>").should include("Type the word SPRING into the box at checkout.")
    page("<p>Type the word<button><!-- label -->SPRING</button>into the box at checkout.</p>")
      .should include("Type the word SPRING into the box at checkout.")
  end

  it "keeps it across the comments and blanks that scripts leave beside it" do
    page("<p>Use coupon code<!-- --> <button>SPRING</button> <!-- -->at checkout.</p>").should include("Use coupon code SPRING at checkout.")
  end

  it "drops a button whose label is a digit or a single letter" do
    markdown = page(
      "<p>Sales doubled in 2019<button>3</button> and again a year later, the report says.</p>" \
      "<p>The total price <button>i</button> includes tax and delivery to your door.</p>"
    )

    markdown.should include("Sales doubled in 2019 and again a year later, the report says.")
    markdown.should include("The total price includes tax and delivery to your door.")
  end

  it "drops both buttons of a choice when the sentence does not go on after it" do
    page("<p>At the till you can pay with your <button>Kettle Card</button> or <button>Gift Voucher</button></p>")
      .should_not include("Kettle Card")
    page("<p>Choose <button>Monthly</button> or <button>Yearly</button> billing to continue with your order.</p>")
      .should include("Choose or billing to continue with your order.")
  end

  it "drops a button that stands between elements or holds one" do
    markdown = page(
      "<p>Use the code <b>now</b><button>SPRING</button><i>at</i> checkout before the offer ends.</p>" \
      "<p>Use coupon code <button><span>WINTER</span></button> at checkout before the offer ends.</p>"
    )

    markdown.should_not include("SPRING")
    markdown.should_not include("WINTER")
  end

  it "keeps it in a heading and when the button has a state" do
    page("<h2>Use code <button>SPRING</button> at checkout</h2>").should include("## Use code SPRING at checkout")
    page('<p>You can tap <button aria-expanded="false">here</button> to expand the details below.</p>')
      .should include("You can tap here to expand the details below.")
  end

  it "drops a button that follows the end of a sentence or comes before a new one" do
    markdown = page(
      "<p>The short version of the story is here. <button>Open it</button> posted in News by the editors.</p>" \
      "<p>The price is $5 for each filter <button>Buy now</button> In stock today.</p>" \
      "<p>Did you find this helpful? <button>Yes</button> <button>No</button> thanks for your feedback!</p>"
    )

    markdown.should include("The short version of the story is here. posted in News by the editors.")
    markdown.should include("The price is $5 for each filter In stock today.")
    markdown.should include("Did you find this helpful? thanks for your feedback!")
  end

  it "drops buttons that stand in a row" do
    markdown = page(
      "<p>Sort the kettles by <button>Lightest</button><button>Heaviest</button><button>Quietest</button> or by price.</p>" \
      "<h2>Sort the list by <button>Lightest</button><button>Heaviest</button> or by price</h2>" \
      '<form action="/sort"><p>Sort the long list by <button>Lightest</button><button>Heaviest</button> or by the price of each kettle.</p></form>'
    )

    markdown.should include("Sort the kettles by or by price.")
    markdown.should include("## Sort the list by or by price")
    markdown.should include("Sort the long list by or by the price of each kettle.")
    markdown.should_not include("Heaviest")
  end

  it "drops buttons in a row that blanks, comments, commas or a short word stand between" do
    markdown = page(
      "<p>Order the kettles by <button>Lightest</button> <button>Heaviest</button>\n <button>Quietest</button> or by price.</p>" \
      "<p>Rank the kettles by <button>Weight</button><!-- --><button>Noise</button> or by the year they came out.</p>" \
      "<p>The lid comes in <button>Steel</button>, <button>Copper</button> and <button>Glass</button> finishes for every model.</p>" \
      "<p>Readers rate this kettle for:<!-- --> <button>pouring</button>,  <button>weight</button>,  <button>noise</button></p>" \
      '<form action="/sort"><p>Sort the long list by <button>Lightest</button> <button>Heaviest</button> or by the price of each kettle.</p></form>'
    )

    markdown.should include("Order the kettles by or by price.")
    markdown.should include("Rank the kettles by or by the year they came out.")
    markdown.should include("The lid comes in , and finishes for every model.")
    markdown.should include("Readers rate this kettle for: , ,")
    markdown.should include("Sort the long list by or by the price of each kettle.")
    convert_content("#{opening}<p>See the results as a <button>Grid</button> <button>List</button> or sort them by price.</p>")
      .should include("See the results as a or sort them by price.")
  end

  it "keeps a button whose text only begins like the name of a control" do
    page("<p>The first hotel on the list is <button>Close to the station</button> and has a pool on the roof.</p>")
      .should include("The first hotel on the list is Close to the station and has a pool on the roof.")
  end

  it "reads a long word beside a button in time linear in its length" do
    token = "eyJhbGciOiJIUzI1NiJ9" * 2000
    started = Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID)
    page("<p>Your access token: <button>Reveal token</button>#{token}</p><p>#{token} <button>Reveal token</button> and then the page reloads.</p>")

    (Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID) - started).should < 2
  end

  it "drops them when the main content is cleaned as a fragment" do
    markdown = convert_content("#{opening}<p>Sort the kettles by <button>Lightest</button><button>Heaviest</button> or by price.</p>")

    markdown.should include("Sort the kettles by or by price.")
  end

  it "drops a control named for what it does, and one in a block of code" do
    markdown = page(
      "<p>The story was posted by the editors <button>Follow</button> on the morning of the launch.</p>" \
      "<p>Posted by John Smith <button>Edit</button> on Monday, and the story goes on <button>Read more</button> after the break.</p>" \
      '<pre><span class="line">first line of the listing <button>SPRING</button> second line of it</span></pre>' \
      '<pre><code><span><span><span>Use code <button>SPRING</button> at checkout.</span></span></span></code></pre>'
    )

    markdown.should include("The story was posted by the editors on the morning of the launch.")
    markdown.should include("Posted by John Smith on Monday, and the story goes on after the break.")
    markdown.should_not include("SPRING")
  end

  it "keeps it before a comma and inside brackets, with no space added" do
    page("<p>Every order comes with our promise of <button>satisfaction</button>, or we take it back.</p>")
      .should include("Every order comes with our promise of satisfaction, or we take it back.")
    page("<p>Use the coupon code (<button>SPRING</button>) at checkout today.</p>").should include("Use the coupon code (SPRING) at checkout today.")
  end

  it "adds no space where the button's own text opens or ends with a sign" do
    page("<p>You accept the shop<button>'s terms</button> when you place an order with us.</p>")
      .should include("You accept the shop's terms when you place an order with us.")
    page("<p>Before you order, read the <button>size guide (</button>opens in a new tab) for the right fit.</p>")
      .should include("Before you order, read the size guide (opens in a new tab) for the right fit.")
  end

  it "drops a button with a name of its own before a new sentence" do
    page("<p>The kettle comes in blue and in <button>Brushed steel</button> Delivery takes two days in the UK.</p>")
      .should include("The kettle comes in blue and in Delivery takes two days in the UK.")
  end

  it "drops a control that only the lists of page furniture and of link labels name" do
    markdown = page(
      "<p>The photo shows the kettle at a full boil <button>Hide caption</button> on the steel base of the newer model.</p>" \
      "<p>The review covers a year of daily use <button>View the full story</button> and the story goes on after the break.</p>"
    )

    markdown.should include("The photo shows the kettle at a full boil on the steel base of the newer model.")
    markdown.should include("The review covers a year of daily use and the story goes on after the break.")
  end

  it "keeps and drops buttons alike inside a link to a place on the page" do
    markdown = page(
      '<p>See <a href="#codes">the list where <button>SPRING</button> is the first code</a> for the others.</p>' \
      '<p>See <a href="#more">how a tap <button aria-expanded="false">here</button> opens the details</a> below the table.</p>' \
      '<p>See <a href="#sort">the kettles sorted by <button>Lightest</button><button>Heaviest</button> or by price</a> in the table.</p>' \
      '<p>See <a href="#rank">the kettles ranked by <button aria-expanded="false">Weight</button><button aria-expanded="false">Noise</button> or by size</a> in the list.</p>'
    )

    markdown.should include("See the list where SPRING is the first code for the others.")
    markdown.should include("See how a tap here opens the details below the table.")
    markdown.should include("See the kettles sorted by or by price in the table.")
    markdown.should include("See the kettles ranked by or by size in the list.")
  end

  it "drops a button without words inside a sentence" do
    page("<p>Open the menu <button>☰</button> to see every section of the guide.</p>")
      .should include("Open the menu to see every section of the guide.")
  end

  it "keeps the text of thousands of such buttons in time linear in their number" do
    lines = Array.new(5000) { |index| "<p>Use the coupon code <button>CODE#{index}</button> at checkout to save on order #{index} today.</p>" }.join
    started = Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID)
    markdown = page(lines)

    (Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID) - started).should < 3
    markdown.should include("Use the coupon code CODE4999 at checkout")
  end

  it "reads thousands of buttons in a row in time linear in their number" do
    seats = Array.new(20_000) { |index| "<button>Seat #{index}</button>" }.join
    started = Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID)
    markdown = page("<div>Pick a seat for the tasting evening: #{seats} then tell us what you would like to drink.</div>")

    (Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID) - started).should < 3
    markdown.should_not include("Seat 19999")
  end

  it "keeps the question of an accordion" do
    page('<h3><button aria-expanded="false">How long is the warranty?</button></h3><div><p>Five years on the element.</p></div>')
      .should include("### How long is the warranty?\n\nFive years on the element.")
  end
end
