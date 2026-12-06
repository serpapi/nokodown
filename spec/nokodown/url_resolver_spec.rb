# frozen_string_literal: true

RSpec.describe Nokodown::UrlResolver do
  let(:urls) { described_class.new("https://example.com/dir/page?utm_source=x") }

  it "gives the same answer when asked again for a link, an image or an anchor" do
    2.times do
      urls.resolve("/a?utm_source=feed&id=1").should == "https://example.com/a?id=1"
      urls.resolve_image("/img.jpg?w=300").should == "https://example.com/img.jpg"
      urls.same_page?("https://example.com/dir/page#top").should == true
      urls.same_page?("https://example.com/dir/other#top").should == false
      urls.resolve("  ").should be_nil
    end
  end

  it "reads a URL as a browser does, in linear time" do
    described_class.normalize(" \x01 java\tscript:x\n \x7F").should == "javascript:x \x7F"
    described_class.normalize(" \x05\t").should == ""

    url = "/a#{' ' * 50_000}b"
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    described_class.normalize(" #{url} ").should == url
    (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).should < 0.5
  end

  it "reads a URL with visible ends without searching it" do
    searches = 0
    trace = TracePoint.new(:c_call) { |point| searches += 1 if %i[index rindex].include?(point.method_id) }

    trace.enable { described_class.normalize("/a\tb?c=d\n#e").should == "/ab?c=d#e" }

    searches.should == 0
    described_class.normalize("é/ü").should == "é/ü"
    described_class.normalize("/a ").should == "/a"
    -> { described_class.normalize("/a\xFF".dup.force_encoding("UTF-8")) }.should raise_error(ArgumentError)
  end

  it "gives a plain link back as it is, or after the page's origin, without parsing it" do
    urls.resolve("/first").should == "https://example.com/first"
    URI::Generic.any_instance.should_not_receive(:merge)

    urls.resolve("https://Example.org/a/b-c_d~e%41").should == "https://Example.org/a/b-c_d~e%41"
    urls.resolve(" /a/b:c@d,e;f=g\n").should == "https://example.com/a/b:c@d,e;f=g"
    urls.resolve("/").should == "https://example.com/"
  end

  it "parses and cleans a link that is not plain" do
    {
      "/a/./b" => "https://example.com/a/b",
      "/a/../b" => "https://example.com/b",
      "//cdn.example.net/x" => "https://cdn.example.net/x",
      "HTTPS://example.org/x" => "https://example.org/x",
      "https://example.org:443/x" => "https://example.org/x",
      "/a b" => "https://example.com/a%20b",
      "/a?utm_source=x" => "https://example.com/a",
      "https://www.amazon.com/Kettle/dp/B000000000/ref=sr_1" => "https://www.amazon.com/Kettle/dp/B000000000"
    }.each { |href, url| urls.resolve(href).should == url }

    shop = described_class.new("https://www.amazon.com/s?k=kettle")
    shop.resolve("/Kettle/dp/B000000000/ref=sr_1").should == "https://www.amazon.com/Kettle/dp/B000000000"
    described_class.new(nil).resolve("/a").should == "/a"
  end

  it "is not changed by changes to a string it was given or returned" do
    href = +"/a"
    first = urls.resolve(href)
    href << "b"

    first.should be_frozen
    urls.resolve("/a").should == "https://example.com/a"
    urls.resolve(href).should == "https://example.com/ab"
  end

  it "anchors the redirector pattern at the start of the host, and matches Outlook safelinks apart" do
    host = "eur01.safelinks.protection.outlook.com/"

    described_class::REDIRECTOR.source.gsub(/\s+/, "").should match(/\A\\A\(\?:.*\)\z/)
    described_class::REDIRECTOR.match?(host).should == false
    described_class::SAFELINKS.match?(host).should == true
  end

  it "unwraps each known click redirector, and the same paths on other hosts are kept" do
    target = "https%3A%2F%2Fexample.org%2Fdoc"
    redirectors = %w[
      https://www.google.co.uk/url?q= https://youtube.com/redirect?q= https://lm.facebook.com/l.php?u= https://l.facebook.com/l.php?u=
      https://eur01.safelinks.protection.outlook.com/?url= https://go.redirectingat.com?url=
      https://redirect.viglink.com/?u= https://click.linksynergy.com/deeplink?murl=
      https://www.avantlink.com/click.php?url= https://shop.pxf.io/c/1/2/3?u= https://www.kqzyfj.com/click-1-2?url=
      https://steamcommunity.com/linkfilter/?url=
    ]
    redirectors.each { |href| urls.resolve("#{href}#{target}").should == "https://example.org/doc" }

    kept = %w[
      https://example.com/www.google.com/url?q= https://mygoogle.com/url?q= https://youtube.com/redirect/x?q=
      https://safelinks.protection.outlook.com.example/?url= https://xgo.skimresources.com/?url=
      https://www.avantlink.com/click.php/x?url= https://kqzyfj.com/click?url=
    ]
    kept.each { |href| urls.resolve("#{href}#{target}").should == "#{href}#{target}" }
  end

  it "finds anchors to the page only in URLs with a fragment" do
    urls.same_page?("https://example.com/dir/page").should == false
    urls.same_page?("https://example.com/dir/page#").should == true
    urls.same_page?("mailto:a@example.com#x").should == false
  end

  it "encodes only the characters a URL cannot hold" do
    urls.resolve("/a b/é?x=<1>&y=[2]#|").should == "https://example.com/a%20b/%C3%A9?x=%3C1%3E&y=%5B2%5D#%7C"
    urls.resolve("/é|").should == "https://example.com/%C3%A9%7C"
    urls.resolve("/a-b._~:@!$&'()*+,;=%41").should == "https://example.com/a-b._~:@!$&'()*+,;=%41"
  end

  describe "#current_page?" do
    let(:urls) { described_class.new("https://example.com/category/%E3%83%A1/?sort=new") }

    it "matches links to the page whatever the case of its host or escapes" do
      urls.current_page?("https://EXAMPLE.com/category/%e3%83%a1/?sort=new").should == true
      urls.current_page?("?sort=new").should == true
      urls.current_page?("/category/メ/?sort=new").should == true
      urls.current_page?("/category/ア/?sort=new").should == false
      urls.current_page?("/category/アメ/?sort=new").should == false
      urls.current_page?("").should == false
    end

    it "does not match the same path with another scheme, host or trailing slash, as a redirect links" do
      urls.current_page?("http://example.com/category/%E3%83%A1/?sort=new").should == false
      urls.current_page?("https://www.example.com/category/%E3%83%A1/?sort=new").should == false
      urls.current_page?("/category/%E3%83%A1?sort=new").should == false
      described_class.new("https://example.com/docs").current_page?("https://example.com/docs/").should == false
      described_class.new("https://example.com").current_page?("https://example.com/").should == true
    end

    it "does not match other pages or a part of the page" do
      urls.current_page?("/category/%E3%83%A1/?sort=old").should == false
      urls.current_page?("https://example.com:8080/category/%E3%83%A1/?sort=new").should == false
      urls.current_page?("#comments").should == false
      urls.current_page?("javascript:void(0)").should == false
    end

    it "does not take a redirector page for the page it sends to" do
      described_class.new("https://steamcommunity.com/linkfilter/?u=https%3A%2F%2Fexample.org%2F")
        .current_page?("https://example.org/").should == false
    end

    it "compares links as written, before cleaning drops what tells pages apart" do
      amazon = described_class.new("https://www.amazon.com/dp/B074C444BT")
      amazon.current_page?("/dp/B074C444BT?binding=hardcover&ref_=saga_sdp").should == false
      amazon.current_page?("/dp/B074C444BT?ref_=saga_sdp").should == true
    end

    it "matches nothing on a page addressed with a fragment, which an app may route by" do
      described_class.new("https://example.github.io/course/#/lesson-1/").current_page?("/course/").should == false
      wiki = described_class.new("https://tiddlywiki.com/#TiddlerLinks")
      wiki.current_page?("https://tiddlywiki.com/").should == false
    end

    it "matches a directory page's own links, not the directories it lists" do
      debian = described_class.new("https://sources.debian.org/prefix/a/")
      debian.current_page?("/src/a-el/").should == false
      ["/prefix/a/", "../a/", "./"].each { |href| debian.current_page?(href).should == true }
      docs = described_class.new("https://docs.rs/aws-sdk-ec2/latest/aws_sdk_ec2/operation/index.html")
      docs.current_page?("accept_address_transfer/index.html").should == false
      docs.current_page?("./ec2").should == false
      ["index.html", "../operation/index.html", "../../aws_sdk_ec2/operation/index.html"].each do |href|
        docs.current_page?(href).should == true
      end
      deep = described_class.new("https://example.org/#{'a/' * 5000}page")
      Thread.new { deep.current_page?("../a/page") }.value.should == true
      root = described_class.new("https://pypi.nvidia.com/")
      root.current_page?("agentiq-agno/").should == false
      root.current_page?("https://gabebw.com").should == false
      root.current_page?("https://pypi.nvidia.com/شعر").should == false
      root.current_page?("https://PYPI.nvidia.com/").should == true
      ["/", ".", "//pypi.nvidia.com", "https://pypi.nvidia.com/?"].each do |href|
        root.current_page?(href).should == true
      end
    end
  end
end
