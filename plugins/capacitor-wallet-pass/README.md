# capacitor-wallet-pass

Local Capacitor plugin that presents **Apple Wallet** passes natively
(`PKPass` + `PKAddPassesViewController`) inside the iOS app, instead of
handing the `.pkpass` file to Safari.

## Why

The website's Add to Apple Wallet button mints a short-lived HMAC-signed
pass URL (`POST /api/wallet/pass-link` → `GET /api/wallet/pass`). On the
web that URL is opened as a real navigation and the OS presents the
Wallet sheet. Inside the app's WKWebView neither web route works: a
fetch→blob download is swallowed silently, and a `target=_blank`
navigation leaves the app and Safari shows its own add sheet (owner's
complaint, 2026-12-14). Only native PassKit presents the sheet in-app,
on the first tap — that is all this plugin does.

## JS API (see src/lib/native-wallet-pass.ts)

- `addPass({ url })` — download the signed `.pkpass` URL and present
  the add sheet. Also accepts `{ data }` (base64 `.pkpass` bytes).
  Resolves `{ status: "presented" | "alreadyInWallet" | "presenting" }`;
  rejects with code `WALLET_UNAVAILABLE` (device cannot add passes) or
  `PASS_FAILED` (download/parse/presentation failure), and the web
  layer shows its plain in-app error line.
- `canAddPasses()` — `{ canAdd: boolean }`.

If the pass is already in the Wallet, the plugin opens the existing
pass in Wallet instead of erroring or offering a duplicate.

Availability is a version contract: the web layer checks
`Capacitor.isPluginAvailable('WalletPass')`, so app builds without this
plugin keep the web behavior untouched.
