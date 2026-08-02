# MythicPSA → local sync

Pulls organizations, contacts, device configurations, and agreements out of
the (fictional) MythicPSA API and keeps a local copy of them up to date. Built
for the Hudu integrations-engineer take-home.

## Requirements

* Ruby 3.3 (see `.ruby-version` / `Gemfile`)
* Rails 7.2
* SQLite3 (bundled via the `sqlite3` gem — no separate server needed)

Postgres is the team's usual preference, but this project uses SQLite so the
whole thing runs with zero external services. Everything here is written
against plain ActiveRecord (no SQLite-only SQL), so swapping the adapter in
`config/database.yml` and re-running migrations is the only change needed to
move to Postgres.

## Setup

```bash
bundle install
bin/rails db:setup      # creates + migrates dev and test databases
```

No `.env` file is required to run the sync out of the box: the API base URL
and the test API key from the take-home brief (`mythic_test_key_2026`, a
public fixture for a disposable mock server, not a real secret) are baked in
as defaults. To point at a different account or environment, set:

```bash
export MYTHIC_PSA_BASE_URL=https://mythic-psa-mock.hududocs.com
export MYTHIC_PSA_API_KEY=your_key_here
```

## Running the sync

```bash
bin/rails mythic_psa:sync
```

This will:

1. Call `GET /api/v1/me` to verify the connection. If that fails (bad key,
   unreachable host, etc.), the task aborts immediately and **writes nothing**.
2. Import organizations → companies, then contacts, device configurations,
   and agreements, attaching each child record to its company.
3. Print a summary (created/updated/unchanged/archived/skipped/failed per
   resource, plus any per-record error messages) and exit non-zero if
   anything failed.

Run it again — it's idempotent. Unchanged upstream records are left alone;
changed fields are updated; nothing is duplicated.

### Options (env vars)

| Variable | Effect |
| --- | --- |
| `MYTHIC_PSA_SKIP_INACTIVE_ORGS=true` | Don't sync organizations (or their contacts/devices/agreements) whose `active` flag is `false`. Off by default. |
| `MYTHIC_PSA_SCENARIO=deletions` | Forwarded as `X-Mythic-Scenario` on every request. Used to demo the archive-on-delete behavior — see below. |

### Demoing archive-on-delete

```bash
bin/rails mythic_psa:sync                        # baseline: 250 devices
MYTHIC_PSA_SCENARIO=deletions bin/rails mythic_psa:sync   # one device vanishes upstream -> archived locally
bin/rails mythic_psa:sync                        # device reappears -> un-archived, reported as "updated"
```

## Running the tests

```bash
bundle exec rspec
```

The suite never talks to the real MythicPSA API — all HTTP is stubbed with
WebMock (`WebMock.disable_net_connect!` is set globally in
`spec/support/webmock.rb`), so it's fast and deterministic. It covers:

* **Model specs** — validations and associations for all four models.
* **`MythicPsa::Client` specs** — cursor pagination, the `X-Api-Key` /
  `X-Mythic-Scenario` headers, retry/backoff on 429 and 5xx, giving up after
  `max_attempts`, and the two different ways the live API reports auth
  failures (a proper 401, and — observed only on `/api/v1/me` — a 200 with
  an error envelope in the body).
* **`Sync::Runner` specs** — full pagination end-to-end, idempotency (run
  twice, assert zero duplicates and correct created/updated/unchanged
  counts), a failed connection test aborting before any row is written,
  recovery from a rate limit and from an intermittent 500, an unrecoverable
  error surfacing instead of masking a silent partial sync, archive-on-delete
  + reactivation, skip-inactive-organizations, and per-record failure
  isolation (one bad record doesn't sink the batch).

## Data model

`Company` / `Contact` / `Device` / `Agreement`, one table each, all with:

* `source` (default `"mythic_psa"`) + `external_id`, unique together — the
  brief says external IDs are "unique per source," so uniqueness is scoped
  to `source` rather than global, in case a second PSA is ever synced into
  the same tables.
* `archived_at` — set when a record that used to exist upstream stops
  showing up in a full sync; cleared automatically if it reappears.

`Contact`, `Device`, and `Agreement` all `belong_to :company`; `Company`
`has_many` all three with `dependent: :destroy`.

## How the sync engine is structured

* `MythicPsa::Client` (`app/services/mythic_psa/client.rb`) — all HTTP
  concerns live here and nowhere else: auth header, cursor pagination,
  retrying 429/5xx/timeouts/connection failures with exponential backoff
  (honoring the `Retry-After` header when present), and translating both
  documented and undocumented-but-observed error shapes into
  `MythicPsa::AuthenticationError` or `MythicPsa::ApiError`. It knows
  nothing about ActiveRecord.
* `Sync::BaseSync` (`app/services/sync/base_sync.rb`) — the shared
  upsert/archive loop: walk every page of one endpoint, `find_or_initialize`
  by `(source, external_id)`, rely on ActiveRecord's dirty tracking
  (`record.changed?` after `assign_attributes`) to decide created vs.
  updated vs. unchanged, catch per-record errors so one bad record doesn't
  abort the batch, then archive any previously-synced record that didn't
  show up in this run. `Sync::ChildSync` extends it for the three
  organization-scoped resources so records belonging to an intentionally
  filtered-out organization are reported as "skipped," not "failed."
* `CompanySync` / `ContactSync` / `DeviceSync` / `AgreementSync` — each is
  ~20 lines: which endpoint, which model, how to map one raw record to
  attributes.
* `Sync::Runner` — connection test, then company sync before the three
  child syncs (parents before children), returns a `Sync::Summary`.
* `lib/tasks/mythic_psa.rake` — the CLI entry point; turns a failed
  connection test or an unrecoverable API error into a clear message and a
  non-zero exit code.

## Notable trade-offs / things I'd revisit with more time

* **Per-resource sync order, not one big transaction.** Companies, then
  contacts/devices/agreements each commit independently. If agreements
  fail after companies/contacts/devices succeeded, the earlier work stays
  committed rather than being rolled back — I'd rather have a sync that
  makes partial, visible progress (and a clear failure count) than one that
  discards good work because something unrelated broke later. The trade-off
  is that a sync can leave the local data "ahead" of a fully-consistent
  snapshot for one run if it fails partway through; the next successful run
  reconciles it.
* **The live API doesn't always agree with the published OpenAPI doc.**
  Response fields are `snake_case` in practice (`external_ref`,
  `organization_id`, etc.) rather than the `PascalCase` shown in
  `openapi.yaml`, and `/api/v1/me` returns HTTP 200 with an error envelope
  for a bad key instead of a 401 (every list endpoint does return a proper
  401/400, though). The client trusts the live behavior in both cases, and
  there's a regression test locking in the `/me` quirk specifically so a
  future "fix" doesn't silently stop treating that as an auth failure.
* **SQLite over Postgres.** Kept the whole project runnable with zero
  external services. The code doesn't rely on anything Postgres-specific,
  so switching is a one-line `config/database.yml` change.
* **No web UI / read API.** The brief's core ask is the sync engine and its
  correctness under repeated/messy runs, so I put the time there rather
  than building a JSON API to browse the synced data. Given more time, a
  read-only `/api/v1/companies` etc. (plus the matcher/staging step
  described in the brief) would be the next thing I'd build.
* **Monthly cost as a string upstream.** MythicPSA sends `monthly_cost` as a
  JSON string (`"2978"`); it's stored as a `decimal(10,2)` column and cast
  by ActiveRecord on assignment, so comparisons for change-detection work
  correctly without any manual parsing in the sync code.
