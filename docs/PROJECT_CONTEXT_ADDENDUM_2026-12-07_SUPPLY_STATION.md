# Project context addendum — 2026-12-07: Supply Station mainland responsiveness

## User-observed symptoms

The user observed that after Supply Station search results appear, Mod preview images are slow or absent, the “View” detail page is slow to open, and prerequisite checks are slow or ineffective.

## Confirmed request paths and causes

- Catalog/item JSON is served by the Supply Station API at `https://workshop.apricityx.top`.
- Preview image URLs are supplied by the catalog/detail response and may point to separate image/CDN hosts. The previous client only used Steam preview fallback when the Supply Station image URL was missing; it did not try fallback when a present URL was unreachable.
- The previous detail lookup awaited `/api/workshop/item` before presenting the sheet, so a 20-second API timeout could block the whole “View” interaction even though the search result already contained useful summary fields.
- Prerequisite `RequiredItems` are fetched from Steam Community page metadata, not from a Supply Station-specific API. The previous implementation used a 25-second timeout plus a 2-second retry for each item, and recursively fetched dependency pages serially. Mainland access failures on Steam Community could therefore make the check feel stalled.
- The Supply Station status page had reported normal core service status during the initial investigation, but those checks did not represent mainland operator networks. Do not use provider-region health or GitHub CI probes as evidence that mainland direct access works.

## Implementation on feature branch

Repository: `SX103057/111111111111111`  
Branch: `feat/pics-workshop-depot-integrated`  
PR: #2, Draft/Open/Unmerged  
Latest tested application SHA: `ce4936c8c9e59982a692b1083a8dbaf237210403`

1. Preview candidates:
   - Catalog model exposes ordered preview candidates and deduplicates URLs.
   - Preview and image candidates are restricted to HTTPS. Workshop item links retain the existing HTTP/HTTPS handling.
   - Preview loading uses a bounded URLSession loader: 8-second request timeout, 12-second resource timeout, 8 MiB memory cache, 32 MiB disk cache, 12 MiB response ceiling.
   - The UI tries provider image candidates first and appends a Steam preview as final display-only fallback.
   - Steam preview fallback is fetched asynchronously for every catalog item on the page (not only entries with no provider URL) and asynchronously for details. Provider metadata and download source remain Supply Station.
   - Diagnostic output records only preview host, candidate index, HTTP status or URL error code, and byte count. Do not log image URL query values or authorization material.

2. Details:
   - Tapping a Supply Station result immediately opens the sheet using the catalog summary.
   - The full item API request enriches the sheet asynchronously.
   - On enrichment failure, the summary stays visible and the sheet displays an explicit failure message.

3. Prerequisite checks:
   - Source remains Steam Community `RequiredItems`; no unverified Supply Station endpoint was invented.
   - Supply Station root and nested Steam Community requests use an 8-second timeout and no retry, failing promptly while preserving “unavailable/unverified” semantics.
   - Steam-source prerequisite requests retain 25-second timeout and one 2-second retry.
   - Dependency metadata is fetched breadth-first with a maximum of four concurrent sibling requests. A separate depth-first traversal reconstructs deterministic dependency-first post-order.
   - Duplicate/cycle handling, unresolved metadata, depth limit (8), and item limit (100) remain.
   - Tests cover cross-linked siblings and out-of-order request completion.

## CI evidence

Successful Actions run #496:
https://github.com/SX103057/111111111111111/actions/runs/47814317232

- Head SHA: `ce4936c8c9e59982a692b1083a8dbaf237210403`
- iOS Release build: passed.
- All 75 smoke tests: passed.
- Local HTTP progress/cancellation integration: passed.
- Steam content server, PICS, anonymous CM, STS2 manifest authorization, Steam Workshop browsing, Minty RequiredItems, Supply Station catalog/detail/descriptor probes: passed.
- The optional live Supply Station UGC file-transfer step was skipped; it requires manual workflow dispatch. Do not describe this run as a new real UGC file-transfer test.
- Unsigned IPA artifact #16055479844: https://github.com/SX103057/111111111111111/actions/runs/47814317232/artifacts/16055479844
- Artifact expiry: 2026-12-14T11:55:14Z.
- IPA is unsigned and requires signing before installation.

## Acceptance still required

- Install on a physical iPad and validate on mainland direct networks (Wi-Fi and, where possible, another carrier).
- Confirm image fallback behavior and review new preview host/error-code logs.
- Confirm details open immediately even if detail enrichment is unreachable.
- Confirm a genuine empty RequiredItems response differs from timeout/unavailable status.
- Do not claim the mainland connectivity problem is solved until these tests are performed.
