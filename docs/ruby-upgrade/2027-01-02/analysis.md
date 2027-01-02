# Ruby 4.0.10 → 4.1.0

## TL;DR

Risk: **low**. No application code or gem version changed. The one thing to watch
is that `ffi`, `nokogiri` and `pg` now compile from source on 4.1.

## Current state before the upgrade

| File | Value |
|------|-------|
| `.ruby-version` | 4.0.10 |
| `Dockerfile` | `ARG RUBY_VERSION=4.0.10` |
| `Gemfile` / `Gemfile.lock` `ruby` pin | none |
| `BUNDLED WITH` | 4.0.13 (unchanged) |
| CI workflows, `TargetRubyVersion`, Sorbet | none |

## Native gems

The x86_64-linux precompiled builds of the locked versions require Ruby `< 4.1.dev`,
so Bundler added the source (`ruby` platform) variants to `Gemfile.lock`:

| Gem | Locked | Precompiled for 4.1 |
|-----|--------|---------------------|
| `ffi` | 1.17.4 | none released |
| `pg` | 1.7.1 | none released |
| `nokogiri` | 1.19.8 | 1.20.0 |

All three build from source, so versions were kept. Installs are slower until
newer releases ship precompiled builds.

## Risk matrix

4.1 items from the [4.1 NEWS](https://docs.ruby-lang.org/en/4.1/NEWS_md.html),
plus the skill's 4.0 inventory.

| Change | Exposure in app code | Action |
|--------|----------------------|--------|
| Removed `ObjectSpace._id2ref`, `Socket.gethostby*` and others | none found | none |
| `ruby2_keywords`, `String#crypt`, `Addrinfo#to_s` deprecated | none found | none |
| `net-ftp`, `net-pop` no longer bundled | `net-pop` already locked through `mail` | none |
| `prism`, `tsort` now bundled gems | no direct `require`; both locked | none |
| `net/http` no longer loads `resolv` | no `Resolv` use | none |
| Built-in merge sort may reorder equal elements | tests pass | none |
| `CGI` removals (4.0) | only `CGI.escapeHTML`, still available | none |

## Verification

- `bin/rails test`: 239 runs, 876 assertions, 0 failures (same as on 4.0.10).
- Eager-loaded run with `-W:deprecated`: no Ruby deprecation warnings.
- `bin/brakeman`: no warnings. `bin/bundler-audit`: no vulnerabilities.
- `bin/rubocop`: 4016 offenses, the same count as on 4.0.10.
- YJIT is available in the local 4.1.0 build.
- `db:seed:replant` stops with "No user found", which `db/seeds.rb` raises by design.
- **Not verified:** the Docker image build (no access to the Docker daemon).
  The `ruby:4.1.0-slim` tag exists.

## After merging

- Restart `./serve` so it picks up 4.1.0.
- Watch the error tracker for new fingerprints for about a day.
