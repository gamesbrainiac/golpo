# Fixtures

This folder is empty until REF-503 records the answers of the mock store (`tools/mock-store/`) to the requests
the plugin makes: sign-in exchange, refresh, account, search, details, licence, purchase and each fault. Each
recorded fixture keeps the real request and response shape with tokens and keys redacted.

The SDK's harness and conformance suite answer `host.fetch` from these `*.json` files and never touch the network.
