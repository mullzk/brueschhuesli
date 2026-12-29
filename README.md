# Brüschhüsli

Although publicly accessible, the Brueschhuesli-Project is taylored for a single use. It is the Reservation-System for our families weekend-cabin. 

## Stack

- Ruby 4.1.0, Rails 8.1, Puma
- MySQL via `trilogy`
- Hotwire (Turbo + Stimulus), Importmap, Propshaft
- Minitest + FactoryBot + Capybara

## Local setup

```bash
cp .env.example .env          # fill in DATABASE_URL + DEPLOY_* vars
bundle install
bin/rails db:schema:load      # needs a local MySQL DB
bin/rails server
```

## History
v1.0, 2010: Developed as one of my first Rails-Projects, in local git-repo only
v2.0, 2019: Newly initialized repo on github, complete new and responsive view-code
v3.0, 2026 (this version): Configuration for deployment on new infrastructure. 

## Testing

```bash
bin/rails test                # full suite
bin/rake                      # same (default task)
```

## Branch model & deployment

| Branch       | Stage       |
|--------------|-------------|
| `main`       | integration |
| `production` | production  |

GitHub Actions runs the test suite and linters on pull requests. Pushes to
`main` trigger a Capistrano deploy to integration; pushes to `production`
trigger a deploy to production. Merges are gated by the required `test` and
`lint` status checks on the protected branches.

Manual deploy:

```bash
bundle exec cap integration deploy
bundle exec cap production deploy
```

Secrets live in `shared/config/env` on the server — never commit env values.

Set `MAIL_MASKED_RECIPIENT` there to redirect every outgoing mail to that
address; the original recipients are listed at the top of the mail. Without it,
mails go to the real recipients. An invalid address aborts the boot.
Development ignores the variable and always redirects to `smtp.from`.

## DB sync

```bash
STAGE=integration bin/rails db:pull   # replace local data with remote data
STAGE=integration bin/rails db:push   # replace remote data with local data (prompts for production)
```

## Security & linting

```bash
bin/rubocop                   # Ruby style (Omakase)
bin/erb_lint --lint-all       # ERB templates
biome ci                      # JS/CSS format + lint (biome check --write to fix)
bin/brakeman -q -w2           # static security scan
bin/bundler-audit --update    # CVE check
```

All of these are CI gates on pull requests. Biome is pinned in
`.tool-versions` and installed with `mise install`. Run everything CI does
(lint + tests) in one go with `bin/ci`.

Git hooks (enabled automatically by `bin/setup`, or manually with
`git config core.hooksPath .githooks`):

- **pre-commit** — RuboCop, ERB-Lint and Biome on staged files only.
- **pre-push** — Brakeman + bundler-audit.