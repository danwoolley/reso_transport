# Reso Transport Changelog

## Unreleased

* Requires Ruby 3.3 or newer (was 3.1). Ruby 3.1 and 3.2 have reached end of life and no longer
  get security fixes. CI tests Ruby 3.3, 3.4 and the newest release.

## 2.4.1

* `ResoTransport::AccessDenied` from a failed token request now carries that request (before, it
  was always empty). `client_secret` and `password` in its body show as `[FILTERED]`, since
  errors often end up in logs.
* Internal refactors that clear every RuboCop offense the old todo file allowed, with no change in
  behavior. New offenses now fail CI.
* The gemspec credits Dan Woolley as author of this fork.

## 2.4.0

* `Resource#find(key, select:, expand:)` fetches one record by its key; `nil` if there is none.
* `Query#each_page`, `#each_record` and `#next_page` walk a result set page by page.
* New `default_filters:` client option: OData expressions ANDed into every query, or a callable
  that returns them for a resource.
* `Client#ping` makes one authenticated request to the service root.

## 2.3.0

* Fix the metadata parser adding every field declared after a `ComplexType` to that complex type
  as well, and fields of a `ComplexType` to the entity type before it.
* Single quotes in string and enum filter values are doubled, so `eq(City: "O'Brien")` works.
* `Query#count` no longer changes the query, so the same query can still fetch results.
* Requests are logged only when a logger is given (before, they went to stdout by default), and
  the `Authorization` header is never written to the log. That header was logged for token
  requests, where it holds the client ID and secret.
* A metadata tag or DataSystem response that can't be read is reported to the logger, not
  printed to stdout.
* `Property#MaxLength`-style attribute access works (only `max_length` did), and
  `respond_to?` agrees.
* Field and enum lookups use hashes, which matters on feeds with thousands of fields or enums.

## 2.2.0

* Requests the server answers with 429, 502, 503 or 504 are sent again, up to 3 times, waiting
  as long as `Retry-After` asks or else 1, 2, 4 seconds (never more than 30). Tune it with the
  `retries:` client option, or turn it off with `retries: false`.
* New `open_timeout:` (default 10 seconds) and `timeout:` (default 60) client options, applied
  to the token request as well. Before, Ruby's own defaults applied: 60 seconds for each.

## 2.1.0

* Keep the connection to the server open between requests (`faraday-net_http_persistent`), so
  only the first request pays for the TCP and TLS handshakes. Pass `adapter:` to use another
  Faraday adapter.
* New `token_store:` client option: keep a fetched OAuth token between processes (a file path,
  or your own store), so a new process doesn't sign in again while the token is still valid.
* A token within 30 seconds of expiring is treated as expired.

## 2.0.0 (2023-06-21)

* Upgrade to support ruby 3
* Upgrade to Faraday v2
* Ditch VCR for testing because it's a PITA
