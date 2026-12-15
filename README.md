<p align="center">
  <a href="https://serpapi.com">
    <img src="https://serpapi.com/assets/media_kit/logo-with-wordmark-gradient.svg" alt="SerpApi" width="220">
  </a>
</p>

# nokodown

Any web page to main-content Markdown, at Nokolexbor speed.

Extracts the main content of a web page as clean Markdown, together with the
metadata Readability returns (title, byline, excerpt, site name, publish date,
language). It works on articles and on everything else: home pages, search
results, product and pricing pages, documentation, forums.

Built on [Nokolexbor](https://github.com/serpapi/nokolexbor), for the
`include_markdown` option of SerpApi's [Extract API][extract]. The name is
Nokolexbor's "noko" plus Markdown's "down".

> **Don't want to fetch the pages yourself?** SerpApi's [Extract API][extract]
> takes a URL and returns the page's Markdown as JSON, along with its meta
> tags, structured data, links and images.
> [Try the Extract API][extract].

## Installation

```ruby
gem "nokodown"
```

Ruby 2.7 or newer, nokolexbor 0.6 or a later 0.x release. nokolexbor 0.7 and
later need Ruby 3.1. Bundler picks 0.6.4 on older Rubies, but `gem install`
does not, so install that version first:

```sh
gem install nokolexbor -v 0.6.4
gem install nokodown
```

## Usage

```ruby
require "nokodown"

result = Nokodown.extract(html, url: "https://example.com/post")

result.markdown       # "# Post title\n\nFirst paragraph..."
result.title          # "Post title"
result.byline         # "Jane Doe"
result.excerpt        # "A one-line summary."
result.site_name      # "Example"
result.published_time # "2026-09-30T08:00:00Z"
result.lang           # "en"
result.mode           # :article, :page, :full or :none

Nokodown.to_markdown(html, url: "https://example.com/post") # just the Markdown
```

`html` is a string in any encoding. Binary strings are decoded the way a
browser reads them, by their `<meta charset>` or XML declaration, except that
bytes which read as UTF-8 are UTF-8 whatever the page declares, and a page
that declares none is read in its language's legacy encoding (`<html
lang="cs">` as Windows-1250) or one told from its bytes. In UTF-8 with
stray bytes of another encoding, text once misread as Windows-1252 ("cafÃ©")
is repaired; valid UTF-8 is kept as it is. Invalid bytes are dropped. A body
that is not a page at all, such as a PDF, an image or an archive served as
HTML, or bytes made largely of control characters, gives empty Markdown and
`mode` `:none`.

`Nokodown.extract`, `Nokodown.to_markdown` and `Nokodown::Result` are the
public API. Other classes are internal and can change in any release.

| Option | Default | |
| --- | --- | --- |
| `url` | `nil` | Page URL. Relative links and images are resolved against it (and `<base>`), and links to the page itself are reduced to their text. |
| `main_content` | `true` | Keep only the main content. `false` converts the whole page, or a selection of it, as it is: only scripts, styles, hidden elements, form inputs, closed dialogs and punctuation-only lines are dropped, and repeats, buttons, headings without a section and lines such as "Advertisement" or "Share" stay. |
| `title` | `true` | Start with the page title as a `#` heading when the content has no `<h1>`, or when its first `<h1>` follows the opening paragraphs and so heads a section. A paragraph without links right below that only repeats the title is dropped. A title that only names the site does not head content that has a heading of its own. When no content is found at all (a page rendered by scripts, a bot wall), `markdown` is empty and only `result.title` has the title. |
| `images` | `true` | Include images. Emoji images are always kept as their text. |
| `links` | `true` | Keep links. `false` keeps only their text. |
| `max_length` | `nil` | Return at most this many characters of Markdown: exactly the first `max_length` characters of what `nil` gives, and the same `excerpt`. Rendering stops once the result is known, so a huge page costs less; when the start alone cannot settle it (an `<h1>` or a thumbnail further down can change it), the whole content is rendered once more. |

`mode` says how the content was chosen: `:article` when the page was narrowed
to one body of prose, `:page` when the whole main region was kept, `:full`
with `main_content: false`, `:none` for a document without a body.

## What it removes

- Site navigation, headers, footers, sidebars, breadcrumbs, pagination and
  tables of contents, found through HTML semantics (`nav`, page-level `header`
  and `footer`, ARIA roles, schema.org types) and class/id names.
- Cookie banners, ads, newsletter and sign-in prompts, share bars, modals,
  chat widgets, "related", "recommended" and "most popular" boxes, legal
  disclaimers and disclosures (but not a note continuing the paragraph before
  it, or the footnote to a mark just above), and, next to an article, its
  comment thread.
- On forum threads, the block of the forum's other threads, whatever its
  class names: a run of cards, each with a picture and a title link, all
  leading to a thread at this thread's path but for its last segment, under
  a title that is only "Similar threads", "Related topics", "You may also
  like" or the like. Only the cards and their title go.
- Blocks of cards for other pages, under a heading that names them. On any
  page: "You may also like", "Customers also bought", "Frequently bought
  together", "Similar items", "Recently viewed" and the like, when the cards
  hold two or more links or pictures. At the end of a page that says it is
  an article also "Related articles", "More from …", "Read next" or
  "Trending", when the cards hold links. The heading goes with its cards,
  found in the element that holds both or in the alike elements that follow
  the heading. A block with a paragraph of prose, a data table, a quote or
  code stays, as does one that is more than half of the content. Every
  card must hold a link or a picture: a list with an item that holds
  neither stays, and so does a note without a link beside the cards. On a
  page where the parser had to copy a misnested link, or another misnested
  element with attributes, the blocks stay too.
- On forums, the member panel and signature repeated beside every post. The
  member panel leaves one line naming the poster, with the post's date when
  the panel holds it. A quote that repeats a post already in the output is cut
  to its opening sentence, so the reply still shows what it answers.
- On product pages, customer reviews and Q&A widgets, with their review
  summaries and rating histograms. An inline rating badge ("212 reviews" next
  to the price), testimonials and editorial reviews stay.
- Invisible elements (`hidden`, `aria-hidden`, inline `display: none`,
  screen-reader-only and other hiding classes), keeping collapsed accordions,
  tab panels and FAQ answers. Content that React streams into hidden
  containers at the end of the page is put back where the page shows it,
  unless it is mostly links, as carousels of recommended products are.
- Sections rendered twice, such as a desktop and a mobile copy.
- Tracking pixels, spacers, icons, placeholders, README badges, click-tracking
  URL parameters (`utm_*`, `gclid`, `fbclid`, ...), permalink anchors,
  "Read more" links, code line numbers, and repeated responsive copies of the
  same image.
- In the main content, images marked decorative (`role="presentation"` or
  `role="none"`, and outside an `:article` also `alt=""`) unless they sit in a
  figure, an image link or a text-free paragraph or table cell, or declare a
  width or height of 300 pixels or more; and card thumbnails while the
  Markdown still has a text link to the same page. "Read more" or
  "3 comments" never names the page, and a label without letters ("$40") or
  with only a date ("Oct 1, 2026") names it only for an image without alt
  text. Any other text does, so in `:page` mode a thumbnail beside a
  "Shop now" link goes too; in an `:article`, only one outside a figure whose
  alt is a word or two, or is mostly the link text.
- Later copies of an image that stands alone on its line: always for an
  image without alt text, and for one with alt text only when nothing but
  images came since the last copy, as in a logo strip shown twice. A line
  with several copies of one image, such as a row of rating stars, keeps
  them all.
- Markup escaped into alt text ("Pinot Noir <br /> Presqu'ile"): its text
  is kept.

Every structural rule is guarded: an element that contains the `<main>`
region, or most of the page's text, is never removed because of its class name.

## How it works

1. **Charset**: transcode to UTF-8; Lexbor itself ignores `<meta charset>`.
   The bytes decide when they disagree with the declared charset or when
   there is none.
2. **Metadata**: JSON-LD, Open Graph and other `<meta>` tags, then the
   document, in Readability's order of preference. The title drops the
   site's name, as declared, as its domain spells it or as its logo heading
   shows it.
3. **Preprocessor**: restore lazy-loaded images (`data-src`, `srcset`,
   `<noscript>` copies, preferred over a placeholder or thumbnail `src`) and
   link targets kept in `data-href` and similar attributes, drop scripts,
   invisible elements and form controls, and turn elements nested more than
   64 levels deep into plain text. A button that a sentence runs through
   (`Use code <button>SPRING</button> at checkout`) leaves its text; one
   that follows the end of a sentence, stands in a row or a list of
   buttons or is named for what it does ("Read more", "Add to cart") is
   dropped like any other control.
4. **Boilerplate**: remove page chrome and noise widgets across the whole page.
5. **ContentLocator**: score paragraphs with Readability's algorithm. When one
   candidate holds most of the page's prose the content is narrowed to it
   (`:article`); otherwise the whole main region is kept (`:page`), because a
   listing or a product page spreads its content over many small blocks. The
   share required depends on the page type its metadata declares. A block
   of two or more paragraphs before the article body, such as an
   introduction or a summary in a plain element of its own, opens the
   article, unless its name, role or heading says it is something else: an
   author's note, a notice, an offer. On forum
   threads (schema.org types or the forum software's generator tag) replies
   are content even in comment-named containers, and on forums and Q&A pages
   where no single post holds the page, the whole main region is cleaned as an
   article. There, each post's author and date, read from its header before
   boilerplate removal, become one line above the post's body
   (`**JGD** · April 2, 2024`) in place of the header, the panel around the
   name and repeated copies of the date. A post "by" Advertisement is an ad
   slot and goes. On forum threads, **Teasers** then finds the block of the
   forum's other threads, which is dropped from the content once it is
   cleaned.
6. **Pruner**: in articles, Readability's conditional cleaning plus removal of
   bylines, datelines and inline boxes of links to other stories (an
   element that holds a date and, in a block of its own, a sentence, as a
   short reply does, is not taken for a dateline; the date then goes only
   where it has an element to itself); on other
   pages, removal of leftover link clusters, unless they hold most of the text
   as on an index page. In both modes, short links and boxes styled as
   buttons ("Add to cart", "Book a demo") are removed, except for disclosure
   toggles, buttons inside a sentence and titles or labels styled as buttons.
   If article cleaning removes almost everything, it is undone and light
   cleaning is used instead.
7. **Markdown**: headings, emphasis, links, images, nested and ordered lists,
   task lists, block quotes, fenced code with the language from the
   highlighter's classes, GFM tables (rowspans and colspans filled in) for data
   tables while layout tables are unwrapped, definition lists, details, TeX
   from MathML, superscript and subscript digits as Unicode (10⁶, H₂O) and
   other scripts as 2^(n-1) and a_n, and video embeds and native players as
   links. Text is escaped only where it would otherwise change meaning.
   Email addresses that Cloudflare hides ("[email protected]") are decoded.
   Links to different pages written side by side with nothing else in their
   element get a space between them, unless one of them is a single small
   letter. Items of one class get one when the next item starts with a
   capital or a digit ("2026", "1h 54m", "R"), unless a single letter or a
   group of digits is split off. Inside a sentence nothing is added.

## Quality

### All kinds of pages: WCXB

[WCXB][wcxb] has 2,008 human-reviewed pages: 1,050 articles and 958 product,
collection, listing, forum, documentation and service (SaaS, pricing) pages,
split into a development set (1,497) and a test set (511). The test set was
not held out: some of its pages were studied while tuning nokodown, and 139
of them have the same HTML as a development page. Scores use
its metric: word-level F1 against the reference main content, plus the share
of "must include" snippets found and of boilerplate snippets leaked. All
systems ran on the same pages with links, images and tables on; their Markdown
was converted back to text for scoring, and tokens were counted on the Markdown
an LLM would read (o200k tokenizer). Word F1 is identical to WCXB's
`evaluate.py`. The snippet rates average only the pages that have snippets and
compare text with whitespace collapsed, while `evaluate.py` counts a page
without snippets as 100% and compares raw text, so its rates differ by about a
point.

| System | F1 (dev) | F1 (test) | Boilerplate leaked (test) | Content snippets found (test) | Tokens per page (test) | Tokens on URLs (test) |
| --- | --- | --- | --- | --- | --- | --- |
| nokodown | 0.836 | 0.874 | 8.3% | 83.6% | 2,718 | 21% |
| rs-trafilatura 0.1.1 | 0.838 | 0.873 | 12.7% | 87.7% | 2,664 | 18% |
| Trafilatura 2.3.1 | 0.816 | 0.858 | 8.1% | 81.8% | 2,552 | 17% |
| Readability.js 0.6 + Turndown | 0.770 | 0.830 | 10.0% | 76.5% | 2,899 | 23% |
| Main-region baseline | 0.782 | 0.802 | 43.2% | 90.1% | 4,356 | 35% |

F1 by page type on the test set (257 articles; 28 to 59 pages of each other type):

| System | Article | Product | Collection | Listing | Forum | Documentation | Service |
| --- | --- | --- | --- | --- | --- | --- | --- |
| nokodown | 0.949 | 0.806 | 0.736 | 0.724 | 0.783 | 0.922 | 0.807 |
| rs-trafilatura 0.1.1 | 0.942 | 0.740 | 0.732 | 0.714 | 0.829 | 0.953 | 0.801 |
| Trafilatura 2.3.1 | 0.934 | 0.719 | 0.589 | 0.757 | 0.786 | 0.941 | 0.817 |
| Readability.js 0.6 + Turndown | 0.931 | 0.634 | 0.614 | 0.637 | 0.711 | 0.882 | 0.805 |
| Main-region baseline | 0.874 | 0.666 | 0.647 | 0.727 | 0.679 | 0.906 | 0.727 |

"Main-region baseline" converts the page's `<main>`, else its only
`<article>`, else `<body>`, with nokodown's converter and no main-content
detection. See [benchmark/compare](benchmark/compare/README.md) to reproduce
the table.

```sh
bundle exec ruby benchmark/wcxb.rb tmp/corpora/wcxb test
```

With `--snippets` it also says how many of the snippets it did not find are
in the output with other quotes, dashes, spacing or punctuation than the
label has, and how many of the leaked snippets the reference itself holds.

### Articles

Scored with the [Scrapinghub article extraction benchmark][benchmark]'s metric
(precision and recall over 4-token shingles, averaged per page). The Markdown is
converted back to text and the leading title is removed, since both references
leave the headline out of the body.

| Corpus | Pages | F1 | Precision | Recall |
| --- | --- | --- | --- | --- |
| [Scrapinghub][benchmark], human-labelled article bodies | 181 | 0.945 | 0.915 | 0.978 |
| [Mozilla Readability test pages][mozilla], Readability.js output as reference | 130 | 0.941 | 0.953 | 0.929 |

Published results on the same Scrapinghub corpus, for comparison:
Trafilatura 0.958, newspaper4k 0.949, Readability.js 0.947, go-readability
0.934, readability-lxml 0.922, goose3 0.896, jusText 0.804, html2text 0.662.

```sh
bundle exec rake benchmark:quality   # downloads the corpora at pinned commits into tmp/
```

## Speed

Per page over the Scrapinghub corpus (pages of 20 KB to 1.4 MB, median
111 KB), median of 5 runs, on an Apple Silicon laptop with nokolexbor 0.6.4:

| Ruby | Median | p90 | p99 | Max |
| --- | --- | --- | --- | --- |
| 2.7.8 | 6.4 ms | 11.6 ms | 30.3 ms | 59.8 ms |
| 3.4.5 | 7.0 ms | 12.8 ms | 34.4 ms | 63.1 ms |

```sh
bundle exec rake benchmark:speed
ruby benchmark/speed.rb DIRECTORY --per-page   # any folder of .html or .html.gz files
```

## Development

```sh
bundle install
bundle exec rspec
NOKOLEXBOR_VERSION=0.6.4 bundle exec rspec   # the last nokolexbor for Ruby 2.7
```

Specs use RSpec's `should` syntax.

## License

Apache License 2.0. The scoring and cleaning heuristics are adapted from
[Readability.js][mozilla]; see [NOTICE](NOTICE).

[benchmark]: https://github.com/scrapinghub/article-extraction-benchmark
[extract]: https://serpapi.com/extract-api
[mozilla]: https://github.com/mozilla/readability
[wcxb]: https://github.com/Murrough-Foley/web-content-extraction-benchmark
