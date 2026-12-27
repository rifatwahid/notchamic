# Statistics service

A small [Cloudflare Worker](https://developers.cloudflare.com/workers/) that counts the Macs whose users agreed to share
anonymous statistics. `src/worker.js` says what it accepts and what it keeps, which is only sums.

Set up once, in this folder:

```bash
npx wrangler d1 create notchamic-statistics      # put its id into wrangler.toml
npx wrangler d1 migrations apply notchamic-statistics --remote
npx wrangler deploy
npx wrangler secret put PASSWORD                 # for the statistics page
```

Then put the address, followed by `/count`, into `Resources/Info.plist` as `StatisticsURL`. Without it, Notchamic has no
statistics and no switch for them.

The page is at the address itself. The user name can be anything.
