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
| 9 | Animated reactions | planned | Verified message reactions, opt-out animations |
| 10 | Translation | planned | Local processing or consent to send selected text |
| 11 | Animated avatars | planned | Bounded media, privacy, Android/Windows playback |
| 12 | Avatar history | planned | Opt-in retention, per-item delete and visibility |
| 13 | Birthdays | planned | Optional month/day, restricted visibility, no mandatory birth year |
| 14 | Emoji status | code | Server-stored selectable status shown in contact profile |
| 15 | Profile levels | planned | Non-manipulative achievements, no spam incentives |
| 16 | Collectible gifts | planned | Non-random gifts, receipts, moderation, billing rules |
| 17 | Verified accounts | planned | Admin-reviewed verification; never user self-granted |
| 18 | Profile channel | planned | Channel ownership and post visibility |
| 19 | Profile music playlists | partial | Existing playlist/player; album art still needed |
| 20 | NEX ID | code | Existing immutable account UUID exposed with copy control |
| 21 | Story music | planned | Local audio composition, licensed/user-owned music |
| 22 | Story editor | partial | Existing caption/photo composer; drawing, filters and stickers missing |
| 23 | Close friends | code | Server-authorized selected existing chat peers; current selection applies to active stories |
| 24 | Story archive | planned | Explicit opt-in retention and owner-only access |
| 25 | Pinned stories | planned | Separate opt-in retention and audience |
| 26 | Story polls/questions | partial | Real polls with unique mutable votes; free-text questions missing |
| 27 | Story mentions | planned | Consent, access restrictions and rate limits |
| 28 | Story replies | planned | Route through verified E2EE chat, bind context |
| 29 | Double Ratchet | planned | Integrate audited implementation, migration and adversarial tests |
| 30 | Fingerprint login | planned | OS biometric authentication and fallback PIN |
| 31 | Passkeys | planned | WebAuthn registration and challenge verification |
| 32 | Hidden chats | planned | Local protected access, no notification leaks |
| 33 | Suspicious login alerts | planned | Server session events and verified alert delivery |
| 34 | Secure history transfer | planned | Authenticated encrypted device-to-device migration |
| 35 | Security center | code | Read real PIN/cloud password/session/device status; not a security audit |
| 36 | NEX AI | planned | Provider or local model, separate assistant conversation |
| 37 | Smart replies | planned | User-selected local context or consent, never automatic AI send |
| 38 | Grammar correction | planned | Local model or explicit consent |
| 39 | AI avatars | planned | Image generation service, limits and safety |
| 40 | Chat summaries | planned | Local or explicit opt-in for selected content |
| 41 | Sticker generation | planned | Image tool, sticker format, rights and moderation |
| 42 | Semantic search | planned | Local embeddings and encrypted local index |
| 43 | NEX Studio | partial | Custom HEX colors and outgoing gradient persisted locally; full theme export/import missing |
| 44 | NEX Games | partial | Playable local two-player tic-tac-toe launched from chat; multiplayer missing |
| 45 | NEX Bots | planned | Scoped bot tokens, webhook verification and opt-in bot conversations |
| 46 | NEX Business | partial | Existing foreground Premium auto-reply; business profile/schedule missing |
| 47 | NEX Live | planned | Streaming service, consent, moderation, budget |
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
