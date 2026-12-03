# NEX AI, personal channels, NEX Live

## NEX AI
The client can locally replace a small Russian profanity dictionary without an internet request. All other editing modes and translations require a configured OpenAI Responses API integration. The application asks before sending selected plaintext to the NEXCHAT backend and OpenAI; never send the whole chat or encryption keys. The request uses store=false, but this is not a promise of zero provider retention. Results are previewed, never automatically sent. For production use, configure a restricted provider key, budget limits, an appropriate model, and age-appropriate content safeguards.

Render environment variables: NEX_AI_API_KEY and NEX_AI_MODEL. Set them privately, never in the client or repository. The API integration is disabled until both are set; usage is limited per process to 10 requests per user per hour and 60 globally per hour. API usage is separately billed. No credentials or paid resources were created. See https://developers.openai.com/api/docs/guides/text.

## Personal channels
One channel per owner with title, description, up to 100 text posts, and self/chats/close audience. Only the owner can edit or delete. Audience changes apply to existing posts. No public discovery, subscription notifications or group channels. Posts are not E2EE.

## NEX Live
Experimental real network camera preview, not a smooth video/audio streaming engine. Android host, authenticated Android/Windows viewers. One JPEG approximately every three seconds, no audio, ten-minute maximum, one room per user, at most ten rooms on one server process. Only existing chat participants or explicitly selected close friends; default close friends. Blocking and friend changes apply to subsequent frame requests. The most recent frame is held in RAM; no recordings are stored by the service, but viewers may save copies. Rooms expire after 25 seconds without frames or 10 minutes total. No public broadcasting. Camera stops on backgrounding or exiting. No guarantee of support on every device. A proper WebRTC/SFU/TURN implementation and moderation are still required for full streaming.

## Verification
Run the full CI workflow; test with separate devices and the current deployed backend. Mock provider tests do not prove real AI availability or real camera playback. Keep existing E2EE and billing unchanged.
