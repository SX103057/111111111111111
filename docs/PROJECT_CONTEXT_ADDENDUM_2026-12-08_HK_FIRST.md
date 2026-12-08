# Project Context Addendum — 2026-12-08 (HK-first CM and continuity)

This addendum records decisions and verified state that should survive a conversation handoff. It supplements, and does not replace, the existing project context.

## Working preferences and research scope

- The user authorizes the assistant to make reasonable independent project-continuity decisions: preserve important findings, decisions, risks, and next steps proactively instead of waiting for the user to explicitly ask each time.
- “Cat Station” / “猫站” means the combined research subject, not only its GitHub repository. It includes the Cat Station APK the user previously supplied for reverse engineering, the GitHub repository `MiaoNest/maozhan-local-updates`, and other implementations only when their relationship can be established.
- Keep APK behavior separate from GitHub script behavior. Never assume the APK uses the same APIs, download path, or descriptor logic as the public repository unless the APK itself or runtime evidence confirms it.
- The user explicitly chose app-internal networking only. Do not propose or implement VPN, proxy, transparent proxy, relay/broker, or a remote token-forwarding service. Steam account sessions and Steam-issued credentials stay in the app; no third party should receive the user's Refresh Token or CDN authorization values.

## Steam CM route selection — HK is now the default first choice

- Device logs supplied on 2026-12-08 show the Tokyo CM endpoint `cmp1-tyo3.steamserver.net:443` timing out at about four seconds, followed by successful WSS handshake/logon and Workshop metadata request through `cmp2-hkg1.steamserver.net:443`.
- The HK endpoint then became the app's sticky successful endpoint and subsequent prerequisite queries were faster (about 1–2.5 seconds in the supplied samples).
- Code changes now move one Hong Kong endpoint to the front of the Steam directory's interleaved WebSocket candidate list. The remaining candidates preserve their original relative order. If the directory has no HK endpoint, original Steam directory order is retained.
- If the CM directory itself is unavailable, fallback order is now `cmp2-hkg1.steamserver.net:443` followed by `cmp2-tyo3.steamserver.net:443`. This is a preference, not a hard lock: alternate endpoints remain available.
- The app-run affinity cache still takes precedence after a successful endpoint is recorded; on failure the matching sticky endpoint is cleared.

## 2026-12-08 code changes and CI diagnosis

Current application-code commit: `611526c643e622a30879f80ef71d1f6ff37ae7f4`.

- `df06a91cd6b461017923b6a170c7dd9546483648`: corrected the Swift argument ordering in the Manifest fetch call; explicitly made `SteamCDNServer` conform to `Sendable`.
- `2f6e3fd18e1e0d8c4efa307780710656feeab4d9`: made Hong Kong the initial CM candidate while preserving automatic fallback.
- `611526c643e622a30879f80ef71d1f6ff37ae7f4`: added smoke tests for HK-first ordering and no-HK fallback behavior.
- Actions Run #568 attempt 2 failed in Xcode compilation with the exact compiler error: `SteamContentDirectoryClient.swift:841:13: error: argument 'cdnAuthTokenProvider' must precede argument 'serverList'`. This was a real source-code argument-order error, not a general GitHub Actions outage. The error is fixed in `df06a91`.
- Run #571 (ID `48101110589`) is the validation run for the current code commit `611526c...`; it was observed in progress at 2026-12-08T16:03:44Z UTC. Do not call it successful until its result and artifact are inspected.
- PR #2 remains Draft/Open/Unmerged. The base branch `main` has not been modified and must not be changed or merged without explicit user approval.

## Outstanding acceptance

- Once Run #571 succeeds, verify the unsigned IPA artifact belongs to the latest tested application-code commit; the older Run #566 artifact does not contain the current changes.
- On the physical iPad, test: (1) prerequisite queries now try HK first and fall back normally; (2) the Pinyin/IME first-character fix; and (3) actual SteamPipe CDN download using the app's own Steam account session where available.
- Maintain the HTTPS-only rule for Manifest Request Codes and CDN Auth Tokens. No global ATS relaxation and no authenticated HTTP CDN fallback.
- CI's anonymous `EResult=15` probe is not proof that a logged-in Steam session is denied; only test the authenticated route using the user's locally stored app session. Respect Steam's authorization decisions if the signed-in account is still denied.
