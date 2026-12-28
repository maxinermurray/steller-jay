# Steller Jay

A private, family bird-watching app for iPhone. Post birds, unlock a shared collection, earn badges and fill in the map.

- `docs/` is the app itself, served by GitHub Pages. When it changes, raise the number in `docs/version.txt`, `VERSION` in `docs/app.js` and the `?v=` numbers in `docs/index.html` together, so phones pick up the update.
- `setup/1-database.sql` is run once in Supabase. It creates the tables, the access rules and the invite code.
- `setup/3-likes-update.sql` is run after it. It adds likes on comments and lets only the author delete a post or comment.
- `setup/4-emoji-gif-update.sql` is run after that. It adds emoji reactions and GIFs in comments. The owner saves a GIPHY key in the app.
- `setup/2-helper-function.ts` is a Supabase Edge Function labelled `helper` (its address name is `HELPER` in `docs/config.js`). It identifies birds, sends notifications and lets the owner reset a forgotten password. After changing it, paste it into Supabase again and deploy.

No birds, photos, people or secret keys are stored here.

State outlines come from us-atlas (ISC). The font is Inter Tight (SIL Open Font License). `docs/supabase.js` is supabase-js (MIT).
