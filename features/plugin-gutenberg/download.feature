@plugin-gutenberg @tooling
Feature: Gutenberg text download descriptors
  getTextDownload resolves the ebook from the frozen index without a request
  and returns one HTTPS file on the declared domains with no content key and
  an identifying User-Agent for the host's download.

  @wip @TXT-409
  Scenario: EPUB descriptor
    Given the Gutenberg plugin is loaded on the harness
    When the host requests getTextDownload("345", "epub")
    Then it receives one HTTPS file URL on www.gutenberg.org, format "epub", no size, no checksum and no content key, and no request is made

  @wip @TXT-409
  Scenario: Unknown ebook
    Given the Gutenberg plugin is loaded on the harness
    When the id no longer exists in the Gutenberg catalogue
    Then the Gutenberg plugin rejects with "not-entitled" reason "not-found"

  @wip @TXT-409
  Scenario: Identifying client
    Given the Gutenberg plugin is loaded on the harness
    When the host requests a Gutenberg download descriptor
    Then the descriptor's headers carry a User-Agent of the form "Golpo/<plugin version> (plugin org.golpo.gutenberg; +<contact>)"

  @wip @TXT-409
  Scenario: Only declared endpoints
    Given the Gutenberg plugin is loaded on the harness
    When the Gutenberg entry points are exercised for search and for every format
    Then the Gutenberg plugin itself sends no request and every descriptor URL matches the documented file endpoints and nothing else
