# Local Docker demo

This demo runs the two repository checkouts together. The backend repository owns
`compose.demo.yml`; the frontend repository supplies its Docker build context.
It is a local, single-host demonstration, not a hosted or production deployment.

## Start

1. Install Docker Desktop and keep both checkouts available.
2. Copy `compose.demo.env.example` to `.env.compose.local` in the backend checkout.
   Set `FRONTEND_BUILD_CONTEXT` to the absolute path of the frontend checkout,
   generate distinct MySQL passwords and a random `JWT_KEY` of at least 32
   characters, and optionally set `GROQ_API_KEY`. The private file is ignored by
   Git. Do not use the existing IntelliJ `.env` as a Compose env file.
3. From the backend checkout, run:

   ```powershell
   docker compose --env-file .env.compose.local -f compose.demo.yml up -d --build
   docker compose --env-file .env.compose.local -f compose.demo.yml ps
   ```

Open the frontend at <http://localhost:5173>, the local email inbox at
<http://localhost:8025>, and the API health endpoint at
<http://localhost:18080/actuator/health>. The frontend serves `/api` and `/ws`
through Nginx to the API, so its production build explicitly uses the same
origin. `DEMO_API_PORT` can change the host API port. Local signup verification
codes arrive in Mailpit; no real email is sent. Groq generation requires a valid
key in the private Compose env file.

## Architecture

```mermaid
flowchart LR
    B[Two browsers] -->|HTTP and WebSocket| N[Nginx frontend]
    N -->|/api and /ws| A[Spring API]
    A --> M[(MySQL: rooms, operations, jobs)]
    A --> R[(Redis: board cache, presence)]
    A -->|board events and AI job IDs| K[(Kafka)]
    K -->|board events| A
    K -->|AI jobs| W[Spring AI worker]
    W --> M
    W --> G[Groq]
    A --> P[Mailpit SMTP]
```

Board media is browser-to-browser WebRTC. The API carries signaling only. The
single-process STOMP broker is suitable for one API container.

```mermaid
sequenceDiagram
    participant U as Browser
    participant A as API
    participant K as Kafka
    participant D as MySQL
    participant R as Redis
    U->>A: POST operation with stable UUID
    A->>A: Check membership and validate payload
    A->>K: Publish with room ID as key
    K-->>A: Broker acknowledgment
    A->>D: Store publication receipt
    K->>A: Deliver operation to consumer
    A->>D: Apply once, advance sequence and offset, snapshot if due
    A-->>U: Broadcast ordered operation
    U->>A: GET board after reconnect
    A->>R: Read versioned projection
    alt Redis missing or stale
      A->>D: Rebuild snapshot plus later operations
      A->>R: Cache current projection
    end
    A-->>U: Current board version and items
```

## Verification and operations

Run `./scripts/demo-smoke.ps1 -TestRecovery` from the backend checkout. It
creates disposable local users, verifies signup through Mailpit, accepts an
exchange, saves items from both members, starts and ends a call, and waits for
an AI summary with three questions. The recovery option removes only that test
room's Redis projection key and restarts MySQL, Kafka, Redis, and API containers;
it checks the saved board again afterward. It does not reset the database.

On 29 Nov 2026, this test passed with two board items and a successful Groq
result after those restarts. The production frontend image built with `npm ci`;
25 frontend tests, lint, and build passed. A fresh `mvn -q test` run exited 0.
Maven Surefire wrote 43 fresh test results with zero failures or errors. A
production dependency audit reported zero frontend
advisories after the compatible dependency updates. These are local results,
not hosted-deployment measurements.

A controlled local board write sample used 12 sequential two-point strokes
after two warmups in one disposable room. After an API restart, two runs had
zero errors: p50/p95/p99 of 44.5/52.9/52.9 ms and 44.5/90.3/90.3 ms,
respectively (22.13 and 19.51 requests/s for the measured samples). An earlier
run after dependency recovery had p50/p95/p99 of 2080.7/2093.3/2093.3 ms
with zero errors. The cause of that transient delay was not established;
repeat the sample after recovery before claiming a performance target. This
small sequential test is not a concurrent-user capacity result.

In the local browser, a signed-in disposable user opened the room, drew a
rectangle, reloaded, and saw the rectangle restored beside an existing stroke.
Two disposable users connected a WebRTC video call in separate browser sessions
after granting camera and microphone access. The screen-share picker and the new
large shared-screen stage were not verified live because browser control stopped
before the picker opened. The share stage and full-screen control passed build
and selector tests, but still need a two-browser visual check.

Useful checks:

```powershell
docker compose --env-file .env.compose.local -f compose.demo.yml ps
docker compose --env-file .env.compose.local -f compose.demo.yml logs --tail=100 api ai-worker
docker compose --env-file .env.compose.local -f compose.demo.yml exec kafka /opt/kafka/bin/kafka-consumer-groups.sh --bootstrap-server kafka:9092 --describe --group pse-board-projection-v1
docker compose --env-file .env.compose.local -f compose.demo.yml exec redis redis-cli INFO stats
```

`/actuator/health` reports dependency health without authentication; other
Actuator endpoints, including Prometheus, remain admin-only. The worker's
container check reports process liveness. Its job outcomes are persisted in
`ai_session_job`; inspect worker logs and Kafka consumer lag when a job stalls.
The demo does not expose a worker metrics HTTP endpoint.

Stop without deleting data:

```powershell
docker compose --env-file .env.compose.local -f compose.demo.yml down
```

The named MySQL, Kafka, Redis, and Mailpit volumes survive `down`. Do not use
`down -v` unless the demo data is deliberately disposable. There is no
automated backup. For a durable deployment, schedule and verify SQL backups,
preserve Kafka data and retention long enough for replay, and practice restore
on an isolated environment.

## Current limits

- This is a single MySQL server, Kafka broker, Redis server, API instance, and
  worker. It does not prove multi-instance fan-out or high availability.
- Hosted calls need HTTPS and TURN for restrictive networks. Browser-built
  TURN credentials are public; use short-lived credentials from a trusted
  service. No hosted WebRTC test has been run.
- The browser's WebSocket handshake currently carries its JWT in a query
  parameter. Keep reverse-proxy query logging disabled for `/ws` and use only
  local demo accounts. A short-lived WebSocket ticket is future hardening.
- The AI worker receives saved notes and optional opt-in captions, not call
  audio. Groq output can be inaccurate. Mailpit is a local test inbox.
- Existing MySQL installations need the reviewed video-call migration before
  rollout. Fresh local demo tables are created by Hibernate `ddl-auto=update`.
  No hosted URL is claimed for this local-only setup.
