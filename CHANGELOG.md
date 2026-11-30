# Reso Transport Changelog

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
