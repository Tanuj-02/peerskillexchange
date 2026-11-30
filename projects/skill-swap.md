# PeerSkillExchange and SkillSwap

## Architecture and features

The React/Vite frontend uses JWT-authenticated Spring Boot REST and STOMP
WebSocket endpoints. Accepted exchange partners can enter one learning room,
share an ordered whiteboard, start two-person WebRTC calls, share a screen, and
save call notes. MySQL stores users, exchanges, room events, snapshots, calls,
and AI jobs. Kafka records board operations by room and queues AI jobs. Redis
caches current board projections and short-lived presence. A separate Spring
worker calls Groq and stores summaries and practice questions. The local Docker
demo adds Nginx, MySQL, Kafka, Redis, Mailpit, API, and worker containers.
During a call, a screen share occupies the large board area with a full-screen
control; the whiteboard returns when the share ends.

## Contracts and authentication

Authentication starts at `/api/auth/register`, email verification, and
`/api/auth/login`. Protected REST routes use a JWT bearer header. Room and
board routes live under `/api/rooms`; call routes under
`/api/rooms/{roomId}/calls`; AI jobs under room or call `/ai/jobs`. Room and
board reads require membership in an accepted exchange. Board writes require
an open room. WebSocket room subscriptions and sends check membership. The
browser currently sends its JWT in the WebSocket handshake query, a deployment
limitation documented in the local demo guide.

## Data and decisions

Board operations have stable UUIDs and per-room sequence numbers. Kafka uses
the room ID as its key. A SQL snapshot records the applied Kafka offset and
visible board; a Redis cache entry is accepted only when its sequence and
offset match SQL. On cache loss, the API rebuilds from the SQL snapshot and
tail operations. A room reports recovery while a published operation is not
yet applied. Restarting a closed room preserves its board and past calls.

The local demo uses one instance of each infrastructure service. It is meant
for reproducible assessment, not as a claim of distributed high availability.
The AI input is limited to saved notes or opted-in captions; media is not
recorded by the server.

## Verification and pending work

The 29 Nov 2026 local demo smoke check passed signup, exchange, two-user board
API writes, cache rebuild, container restarts, call notes, and Groq output.
Frontend tests, lint, build, and dependency audit passed. Backend Surefire
reports show 43 fresh tests without failures; the Maven process exit was not
observed after a tool session reset. Browser login and room controls were
checked; a two-browser WebRTC call connected, while the screen-share stage and
full-screen control still need live visual verification. Final report screenshots
remain pending. Hosted deployment, TURN, multi-instance STOMP
fan-out, backups, and short-lived WebSocket credentials remain future work.
