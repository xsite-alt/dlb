# Deadlock Minigames — Wave 1
Based on the original uploaded archive, not the earlier Alpha (not available in this session). Original six modes and Firebase rooms retained.

## Run
Serve this folder over HTTP, e.g. `python -m http.server 8000`. Open `http://localhost:8000`. CDN access is needed. Run `node --test tests/*.test.cjs` for syntax and draft logic checks.

## GitHub Pages
Push files to main, select Settings → Pages → GitHub Actions. The included pages workflow runs tests before publishing. The existing Firebase cleanup workflow is retained; configure its secrets or disable it if not used.

## Supabase accounts
Create a project, enable email/password and email confirmation, set Site URL and permitted redirect URL to the deployed site URL, then fill `supabase-config.js` with the project URL and public publishable/anon key only. Never put a service role key in frontend files. `supabase/profiles.sql` is an optional initial profile schema with owner-only RLS; run once on a fresh database. Profile editing, social login, password recovery and migration of Firebase games are not implemented. The account page is optional and not connected to legacy game IDs. Auth flow requires live verification after configuration.

## Changes
- Chaos supports mixed tier cards; filter changes no longer clear selected cards. Balance remains fixed-tier. Mixed rounds use tier=0 metadata and display actual item tiers in history. Both players should use the same version.
- Three new themes, responsive styling, reduced motion.
- Local diagnostic checks with JSON export; not a privileged admin panel.
- Browser and live database testing not performed. Existing Firebase security rules not audited; hidden cards are not guaranteed private in existing online rooms. Team play and new mini-games deferred.
