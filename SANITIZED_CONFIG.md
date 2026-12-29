# xTop1 External — sanitized source template

This copy removes the original production domains and contains no token or HMAC value.

Replace these placeholders before building:

- `YOUR_API_DOMAIN_HERE` — API host; the existing paths remain `/api/sdk/verify` and `/api/client/session`.
- `YOUR_CONTENT_DOMAIN_HERE` — manifest/settings/download host.
- `YOUR_RELEASE_HOST_HERE` and `YOUR_RELEASE_PATH_HERE.ipa` — release URL.
- `YOUR_*_URL_HERE` — optional social/channel URLs.

The build still requires the values to be supplied externally as `M3SB_PACKAGE_TOKEN` and `M3SB_HMAC_SECRET`. No secret value is stored in this archive. Do not put real values into source files or commit them to Git.

Arabic note: `hna kteb domaine dialk` means “write your domain here”.
