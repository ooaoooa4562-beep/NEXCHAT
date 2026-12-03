# NEXCHAT — 50 feature expansion

Status: **code** means implementation was committed, not necessarily verified on a real device. **partial** means a limited working scope or an existing building block. **planned** means no new feature is claimed. Keep existing E2EE mandatory for direct chats; never silently send plaintext. New public/social content must be identified as not E2EE.

| # | Feature | Status | Acceptance criterion / remaining work |
|---|---|---|---|
| 1 | Video calls | planned | Authenticated signaling, TURN, device permissions, encrypted media, two-device test |
| 2 | Voice calls | planned | Same infrastructure, microphone, noise processing |
| 3 | Group calls | planned | SFU and group media encryption design |
| 4 | Screen sharing | planned | OS capture consent, stop control, encrypted stream |
| 5 | Voice transcription | planned | Local model or explicit per-recording consent |
| 6 | Scheduled messages | planned | Encrypted queue, current roster check, cancellation, delivery tests |
| 7 | Silent messages | planned | Push service and authenticated silent delivery metadata |
| 8 | One-time photos | planned | Access and deletion semantics; no screenshot-proof claims |
| 9 | Animated reactions | partial | Story reaction scale animation; chat reactions still missing |
| 10 | Translation | partial | Selected text with explicit consent via configured OpenAI provider; actual provider not connected |
| 11 | Animated avatars | planned | Bounded media, privacy, Android/Windows playback |
| 12 | Avatar history | planned | Opt-in retention, per-item delete and visibility |
| 13 | Birthdays | partial | Optional month/day shown to existing chat peers only when enabled; notifications missing |
| 14 | Emoji status | code | Server-stored selectable status shown in contact profile |
| 15 | Profile levels | planned | Non-manipulative achievements, no spam incentives |
| 16 | Collectible gifts | planned | Non-random gifts, receipts, moderation, billing rules |
| 17 | Verified accounts | planned | Admin-reviewed verification; never user self-granted |
| 18 | Profile channel | code | Owner-managed text posts, self/chats/close audience; no public discovery |
| 19 | Profile music playlists | partial | Existing playlist/player; album art still needed |
| 20 | NEX ID | code | Existing immutable account UUID exposed with copy control |
| 21 | Story music | planned | Local audio composition, licensed/user-owned music |
| 22 | Story editor | partial | Caption, photo and grayscale/saturation filters; drawing and stickers missing |
| 23 | Close friends | code | Server-authorized selected existing chat peers; current selection applies to active stories |
| 24 | Story archive | code | Explicit per-story retention, maximum 20; archive view owner-only |
| 25 | Pinned stories | code | Up to five highlights, original audience enforced beyond expiry |
| 26 | Story polls/questions | partial | Real polls with unique mutable votes; free-text questions and owner-visible answers added |
| 27 | Story mentions | planned | Consent, access restrictions and rate limits |
| 28 | Story replies | partial | Open verified chat with story UUID in editable draft; structured references missing |
| 29 | Double Ratchet | planned | Integrate audited implementation, migration and adversarial tests |
| 30 | Fingerprint login | planned | OS biometric authentication and fallback PIN |
| 31 | Passkeys | planned | WebAuthn registration and challenge verification |
| 32 | Hidden chats | planned | Local protected access, no notification leaks |
| 33 | Suspicious login alerts | partial | Last 50 successful sign-in events; active notification delivery missing |
| 34 | Secure history transfer | planned | Authenticated encrypted device-to-device migration |
| 35 | Security center | code | Read real PIN/cloud password/session/device status; not a security audit |
| 36 | NEX AI | partial | Composer editing modes and local Russian word substitution; provider configuration required, standalone assistant missing |
| 37 | Smart replies | partial | Local manual canned replies, no AI or contextual inference yet |
| 38 | Grammar correction | partial | Explicit consent and provider integration, not yet configured |
| 39 | AI avatars | planned | Image generation service, limits and safety |
| 40 | Chat summaries | planned | Local or explicit opt-in for selected content |
| 41 | Sticker generation | planned | Image tool, sticker format, rights and moderation |
| 42 | Semantic search | planned | Local embeddings and encrypted local index |
| 43 | NEX Studio | partial | Custom HEX colors and outgoing gradient persisted locally; validated color-theme JSON import/export added; no wallpaper export |
| 44 | NEX Games | partial | Playable local two-player tic-tac-toe launched from chat; multiplayer missing |
| 45 | NEX Bots | planned | Scoped bot tokens, webhook verification and opt-in bot conversations |
| 46 | NEX Business | partial | Existing foreground Premium auto-reply; business profile/schedule missing |
| 47 | NEX Live | partial | Experimental camera snapshots over network, no audio or smooth video; full streaming infrastructure missing |
| 48 | NEX Rooms | planned | Voice infrastructure, room permissions and moderation |
| 49 | NEX Extensions | planned | Sandboxed extension runtime; no arbitrary code or token access |
| 50 | NEX Laboratory | code | Existing debug/experimental settings reachable from settings |

## Release gates
- Run full Flutter analyze, unit tests, server tests, Android and Windows builds.
- Fix failing tests rather than weaken auth or E2EE.
- Deploy the tested server revision and validate health, registration and two-device chats.
- Keep Play billing test mode separate. No payment activation without verified Google purchase.
- Real-time media, AI and streaming require infrastructure decisions; do not create paid services without explicit consent.
- Do not claim all 50 features complete until the acceptance criteria are met.
