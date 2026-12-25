# Website

Last updated: 2026-12-26

`mode.teamofsilicons.com`: the landing page, the Mac download, a live dashboard and the pages that finish sign-in for the native apps. It is a Next.js static export on Vercel, so there is no server code.

**The dashboard and sign-in do not work now**, because the backend is off. See [`TODO.md`](../TODO.md). The landing page, the download and the demo at `/app?demo` work.

## How it works

1. `npm run build` copies the shared font, renders every page into `out/`, adds a security policy for each page's own scripts, and checks the result.
2. The landing page (`app/page.tsx`) and download page need nothing else.
3. The dashboard (`app/app/page.tsx`) runs in the browser. `lib/cell.ts` holds the session, `lib/api.ts` loads the data, `lib/realtime.ts` listens for changes, and `lib/store.ts` combines them.
4. After sign-in the backend returns the browser to `/auth/callback`. For the native apps it returns to `/auth/mac`, `/auth/ios` or `/auth/android`, which pass the session on to the app.

| Path | What it is |
| --- | --- |
| `app/` | The pages. |
| `components/` | The landing page, dashboard and face drawings. |
| `lib/` | Backend access, dashboard state and settings. |
| `public/auth/` | The plain pages that return a sign-in to the native apps. |
| `scripts/` | Build steps, checks, and domain tools. |
| `test/` | Tests for the logic in `lib/`. |

## Run and test

Use Node.js 24 or newer.

```sh
cd web
npm ci
npm run dev       # http://localhost:3000
npm test
npm run check     # types
npm run build && npm run serve    # the finished site on http://localhost:5173
```

`web/deploy.sh` publishes a preview, and `web/deploy.sh --prod` publishes the real site. Pushing or merging to `main` publishes nothing.

## Settings and addresses

- `lib/config.ts` holds the backend address, its public key and the site's own address.
- `vercel.json` holds the security headers, which also name the backend address.
- `lib/mac-release.ts` holds the Mac version, file, size and checksum on the download page.

## Where data is kept

The site stores nothing itself. On `teamofsilicons.com` the session is in cookies that scripts cannot read. On other addresses, such as localhost, it is in the browser's local storage.

## Things that surprise people

- The Mac download is not in git. Put the `.dmg` in `public/downloads/` before you publish, or the download link breaks.
- The version offered here can be older than the Mac code on `main`. Update `lib/mac-release.ts` only with a finished, notarized release.
- The pages in `public/auth/` handle sign-in tokens. Never add outside scripts or analytics there. The build checks for this.
- If you change the backend address, change it in `lib/config.ts` and `vercel.json` together.
- `scripts/namecheap-zone.py` changes DNS for the whole of `teamofsilicons.com`. Read [`docs/WEB.md`](../docs/WEB.md) first.
