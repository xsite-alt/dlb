# Deadlock Minigames — Wave 3 + 4
Combined update based on the Wave 2 archive. Existing modes and Chaos fix preserved. New team games are local hot-seat games, not online multiplayer.

## Deploy
1. Extract archive and replace repository files at the root of main, including src, tests, supabase and .github. Preserve existing GitHub repository settings. Settings → Pages → GitHub Actions. The deployment workflow runs all Node tests before publishing.
2. In Supabase SQL Editor run the entire updated `supabase/profiles.sql` (repeatable for the existing schema). This creates/updates owner-only profile fields and grants authenticated access. No need to recreate project or delete existing profiles.
3. Authentication → URL Configuration: set Site URL and permitted Redirect URL to `https://xsite-alt.github.io/dlb/`. Enable email/password and confirmation as desired. `supabase-config.js` contains only public connection values from Wave 2; verify actual Project URL against Connect. Never place secret/service_role keys in the repository.
4. After deployment, test signup, confirmation, sign-in, profile editing, logout and password recovery. Admin Tools → Run checks, check Supabase Auth, export JSON.
5. Legacy Firebase rooms still use Firebase; preserve its settings. Disable the cleanup workflow if Firebase cleanup secrets are not set. Existing Firebase access rules are not audited here.

## Changes
- Original six modes plus Wave 2's three arena modes retained.
- Four additional hot-seat games: team draft, team auction, black market and sabotage. 1v1, 2v2, 3v3; 3/5/7 rounds, multiple tiers, configurable common budget for economic games. A small tier pool may not contain enough unique items; select more tiers or fewer rounds. Scoring is item-price based, not Deadlock combat simulation. Sabotage rewards the team with lower received value.
- New team modes save the active match and settings in browser local storage, allow replay, and save up to 100 completed matches. Local storage can be cleared by the browser; it is not account sync or anti-cheat. Hidden items and bids are hidden in UI only, not from browser developer tools.
- Search and filter the home game list; team scoreboard and turn indicator; responsive layout; 16 themes including Ember and Moon.
- Profile adds bio and favorite hero, visible to the owner only. Updated SQL required.
- Diagnostics: 53 logical checks (17 existing + 36 team combinations), separate Supabase Auth reachability check, counts of browser runtime/resource errors and JSON export. No privileged admin access; reachability does not prove RLS or sign-in works.
- Automated tests: `node --test tests/*.test.cjs` (58 passing in development environment; 900 legacy arena + 720 team simulations). Includes real bundled catalog compatibility. Inline JS and modules syntax checked. Browser navigation attempted but local HTTP was blocked by environment policy. No live Supabase or Firebase verification.

## Manual acceptance checklist
- Recheck mixed tiers in Chaos; old online rooms with two browsers.
- Finish each new mode, test 2v2 and 3v3, refresh during a turn, check history and replay, insufficient funds and tier selection.
- Verify all themes and mobile layout; run diagnostics and send exported JSON.
- Check signup and profile after migration, including bio and favorite hero.

## Not implemented
Full Firebase-to-Supabase room migration, online 2v2/3v3, tournaments, friends, global leaderboards, social login, privileged admin panel. Do not treat this release as production-security audited.


## Wave 5 — Hideout
New home layout, profile banner, hero portrait and selection, local team history metrics, redesigned theme-aware UI. No new SQL required beyond Wave 3–4. Profile metrics are device-local, not account statistics. Firebase online modes unchanged.

## Wave 6 — Polished Core
Compact hub and profile, 12 original SVG emblems. Team draft and auction are variants of their original games; legacy hashes remain supported. Team games still run on one device, with their existing rules. No database migration. Run `node --test tests/*.test.cjs` (61 tests). Browser visual and live database checks remain manual.

### Wave 7 — Flexible Lobby
- Local team modes: 1–10 rounds, 2–4 choices (except auction), custom team and player names, budgets from 100 to 100000 in increments of 100. Catalog size limits are validated before start.
- Arena modes: 1–10 rounds. Classic draft and auction settings persist locally.
- Profile: cancel restores last loaded/saved fields, nickname length and hero selection validation.
- Admin Tools: search, failures-only filter, recent event log, correct report version, two extra lobby checks.
- No SQL change. Team modes still share one device; existing Firebase online modes unchanged.

## Wave 8 — The Crossroads
See [WAVE8-RU.md](WAVE8-RU.md) for install, supported online variants, limitations and test instructions. The legacy Firebase modes remain available.
