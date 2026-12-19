# ARI Newsletter Sync

WordPress plugin for Arab Reform Initiative. Every hour (WP-Cron) it reads the newsletters sent through Mailjet (read-only GET requests) and adds the new ones to the English and Arabic year archive pages (block `ari-v2/newsletter-issues`).

## Repo

`yehiagamalx/ari-newsletter-sync` (private), branch `main`. Latest release: v1.0.0.

## Local path

`workspace/ari-newsletter-sync/` (source of truth). The dev site copy at `Local Sites/ari-dev/app/public/wp-content/plugins/ari-newsletter-sync/` is synced from it with rsync (see the repo's `CLAUDE.md`).

## Stack

- PHP 8.0+, WordPress plugin API, WP-Cron, WP-CLI (`wp ari-newsletter ...`)
- WPML (EN / AR archive pages), Mailjet for WordPress (API keys read from its options), the `ari-v2` theme block
- plugin-update-checker v5 (vendored in `lib/`) for updates from GitHub Releases

## Key features

- Approval queue by default; `ARI_NEWSLETTER_AUTOPUBLISH` adds issues straight away
- Arabic-only campaigns go to the Arabic page only; issues without an Arabic version go to the English page only
- Title filter skips press releases and media / journalist / EPP lists
- Tools > Newsletter Sync: status, queue, recently added (Remove), ignored (Allow again), Run now / Dry-run, activity log, About
- Backup before every page write, revisions, rollback if the second page write fails

## Release flow

Version bump (header + `ARI_NLSYNC_VERSION`), CHANGELOG, PR, merge, tag `vX.Y.Z`, `gh release create` with the zip. Sites need a read-only GitHub token (`ARI_NLSYNC_GITHUB_TOKEN` or Status > Updates) to see updates. Details in the repo's `CLAUDE.md`.
