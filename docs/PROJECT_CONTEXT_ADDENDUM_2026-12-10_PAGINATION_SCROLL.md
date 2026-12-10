# 2026-12-10 — Pagination scroll anchor lifetime correction

## Device report

The user tested the previous async pagination change and reports that pagination still does not visibly return to the top. Their 2026-12-10 09:20–09:21 UTC logs show Steam CM page requests for pages 2, 3 and 4 completing successfully (30 items each, roughly 1.0–1.2 seconds), followed by the old diagnostic line claiming that the list had scrolled. That log only proved the call site ran; it did not prove the visible scroll offset changed.

The same log excerpt shows the image path succeeding: Steam previews downloaded from `images.steamusercontent.com`, and Supply Station fallback enrichment through Steam CM resolved 30/30 preview URLs on the sampled pages. These are separate from the scroll defect. `NSURLError -999` on parallel CM candidates is consistent with cancellation of losing candidates after a winner returned; it is not a page-request failure.

## Source-level diagnosis

The results-header scroll ID was attached to a Text inside the inner results `LazyVStack`. The entire discovery page was also hosted in an outer `LazyVStack`. When the user is near the page controls, SwiftUI can recycle off-screen lazy children. The scroll proxy can therefore be called while the target header is no longer mounted. `Task.yield()` cannot fix a target that has been recycled.

## Code change

- Change the outer discovery section container to a regular `VStack`, keeping the few section headers and their identity anchors alive.
- Change the Steam results section container to a regular `VStack`.
- Keep the 30 result rows inside their own nested `LazyVStack` so preview rows are still created on demand.
- Attach `steam-workshop-results-top` to the stable result-header HStack, not to its Text child.
- Change the log message to say that a scroll request was issued; the code has no direct measurement of the user's actual rendered scroll offset.

The async pagination helper remains: await a successful replacement page, verify that the requested page became active, yield to SwiftUI, then call `scrollTo`. Search-button and keyboard submission remain non-scrolling.

## Validation boundary

This change needs a fresh iOS Release build and all smoke tests in CI, followed by physical iPad acceptance. On device, scroll well down to the page controls, tap Next, verify the first result/header is visible at the top after the response, then tap Previous and repeat. A log line alone is not acceptance evidence. PR #2 remains Draft/Open/Unmerged; `main` must remain unchanged.
