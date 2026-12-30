# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

Brüschhüsli — Rails 8 reservation system for a family weekend cabin. Solo-maintained, single deployment target, mature/frozen feature set. UI is German; code, commits and comments are English.

## Stack

- Ruby 4.1.0 (`.tool-versions`, managed via mise; the deploy installs it on the servers)
- Rails 8.x, Puma, MySQL via **trilogy**
- Hotwire (turbo-rails + stimulus-rails) via **importmap-rails**, **Propshaft** asset pipeline, plain CSS (no Sass/jQuery/CoffeeScript)
- Testing: Rails Minitest + FactoryBot + Capybara/Selenium
- Linting/security: `brakeman`, `bundler-audit` (binstubs under `bin/`)

## Common commands

```bash
bin/rails server                  # dev server
bin/rails test                    # full suite
bin/rails test test/models/reservation_test.rb     # single file
bin/rails test test/models/reservation_test.rb:42  # single test by line
bin/rake                          # default — runs the test suite
bin/brakeman -q -w2               # static security scan (CI gate on PRs)
bin/bundler-audit --update        # CVE check (CI gate on PRs)
bin/rails db:schema:load          # bring an empty MySQL DB up
bundle exec annotaterb models     # refresh `# == Schema Information` headers
```

DB sync between local and deployed instances:

`STAGE=integration|production bin/rails db:pull` / `db:push` — defined in `lib/tasks/db_sync.rake`, uses `mariadb-dump`/`mariadb` over SSH. Paths come from `DEPLOY_*_HOST/USER` env vars. The target's tables are truncated before the data-only import, so the target ends up an exact copy of the source's rows while keeping its own schema and `schema_migrations`. Both tasks abort before touching anything unless source and target have the same migration versions.

Local env via `.env` (template in `.env.example`); `DATABASE_URL` is read in all environments.

## Deployment

**GitHub Actions** triggers deployment via Capistrano 3. `main` deploys to `integration`, `production` to `production`.

## Domain model (the bits worth knowing before editing)

Three models: `Reservation` (cabin booking), `User` (owner/co-owner/guest) and `LogEntry` (logbook of the cabin). Most non-trivial logic lives in `app/models/reservation.rb`.

- **Reservation types**: only `Reservation::TYPES` can be saved. Old rows still carry the former types "Kurzaufenthalt" and "Ferienaufenthalt"; they are displayed as stored and billed like any stay, but editing such a reservation turns it into an `AUFENTHALT`.
- **Billing rules** (`billed_fee`, constants in `app/services/reservation_billing.rb`). Fees are computed on every read, so rule and role changes apply retroactively:
  - External use (`EXTERNE_NUTZUNG`): 75 CHF per night, at least one night. Only valid when the reservation's user is an owner, who is charged for it.
  - Owners (`user.owner?`) pay nothing for all other types.
  - Everyone else pays 15 CHF per started 8-hour block of the exact duration, big events (`GROSSANLASS`) included.
- 7-day hard cap enforced as a validation.
- **Overlap validation** (`is_timeslot_exclusive?`) hits `find_reservations_in_timeslot`, which uses raw `where("start <= ? AND finish > ?", ...)` string interpolation with `.to_formatted_s(:db)`. Don't pass user-controlled times here without going through the same formatting pipeline.
- `Reservation.find_reservations_beginning_in_*` are used for billing periods — they intentionally exclude reservations that *span* into the period from earlier. This is load-bearing for the year-end report.
- **Reservation times are Swiss wall clock stored as if UTC.** Compare them with `SwissClock.now_as_stored_in_reservations`, never with `Time.current` (see `Reservation.ongoing` / `next_visit`). The app runs in UTC, so the current day is `SwissClock.today`, never `Date.current`.
- **Logbook** (`LogEntry`): actions ("Todo" in the UI) can be checked off, infos cannot. The UI currently neither offers nor shows the kind, so every new entry is an action; the model keeps the distinction for later use. Every login, the house login included, may write, edit, check off and delete every entry.
  - Author names are stored as text, so entries outlive their user. The house login writes under the name of the ongoing reservation (`User#logbook_name`).
  - `LogEntry.current` decides what the calendar sidebar shows: all open actions plus the five newest infos of the last 180 days. Nothing is archived; `/logbuch` lists everything, open actions first, and is the only place to edit and delete.
  - The `logbook_seen` cookie holds the newest entry id at the time the sidebar was closed. It is written by `LogbookVisibility`; `logbook_sidebar_controller.js` only deletes it when the sidebar is opened.
  - Every new entry mails the user of `Reservation.next_visit`, unless that user is logged in as its author. The mail is sent synchronously; a failed delivery is logged and never affects the entry.

## Frontend

- Importmap pins are in `config/importmap.rb`; JS lives under `app/javascript/`.
- Stimulus controllers replaced the old jQuery-driven calendar interactions.
- Styling is hand-written CSS via Propshaft — no Sass, no PostCSS, no bundler. Add new stylesheets directly under `app/assets/stylesheets/`.

## Locale & date handling

The app is German-locale. `config/initializers/date_german_additions.rb` monkey-patches `Date` with `parse_german_string`, `short_german_std`, `long_german_std`, `german_month`, `strftime_german`. Use those instead of reimplementing translation — they handle the date-format quirks (e.g. two-digit year disambiguation around 1950/2050) used by existing views and forms.

## Conventions

- When touching domain rules in `Reservation`, keep the existing German constant strings (`AUFENTHALT`, `GROSSANLASS`, `EXTERNE_NUTZUNG`) — they're persisted in the DB as-is.
