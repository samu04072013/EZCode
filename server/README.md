# EZCode level server

A tiny, dependency-free, self-hostable API for sharing levels. One Python
file, file-based storage, no database. Meant to be shared on forums and run
on a VPS, a Raspberry Pi or a home NAS.

## Run

```bash
EZCODE_API_KEY=change-me python3 server/ezcode_server.py
```

Then point EZCode at it: `EZCODE_LEVELS_URL=http://your-host:8080/`
(or `catalog_url` in `user://online_levels.cfg`).

Docker:

```bash
docker build -t ezcode-levels server/
docker run -p 8080:8080 -v ezcode-data:/data -e EZCODE_API_KEY=change-me ezcode-levels
```

Systemd example:

```ini
[Unit]
Description=EZCode level server
After=network.target

[Service]
ExecStart=/usr/bin/python3 /opt/ezcode/server/ezcode_server.py
Environment=EZCODE_API_KEY=change-me
Environment=EZCODE_DATA_DIR=/var/lib/ezcode
Restart=on-failure
User=ezcode

[Install]
WantedBy=multi-user.target
```

## API

| Method | Path | Auth | Purpose |
| --- | --- | --- | --- |
| GET | `/` | - | info |
| GET | `/catalog.json` | - | catalog read by EZCode |
| GET | `/levels/<id>.ezp` | - | payload |
| GET | `/api/levels/<id>` | - | metadata |
| POST | `/api/levels` | API key | publish (JSON with `payload_base64`) |
| POST | `/api/levels/<id>/like` | - | like |
| DELETE | `/api/levels/<id>` | API key | remove |

Publish example:

```bash
curl -X POST http://localhost:8080/api/levels \
  -H "X-API-Key: change-me" -H "Content-Type: application/json" \
  -d "{\"id\":\"my_level\",\"title\":\"My Level\",\"author\":\"me\",
       \"description\":\"Short blurb\",\"payload_base64\":\"$(base64 -w0 my_level.ezp)\"}"
```

## Configuration

| Env | Default | Meaning |
| --- | --- | --- |
| `EZCODE_SERVER_HOST` | `0.0.0.0` | bind address |
| `EZCODE_SERVER_PORT` | `8080` | port |
| `EZCODE_API_KEY` | - | required for publish/delete; unset disables publishing |
| `EZCODE_ALLOW_ANONYMOUS` | - | `1` allows publishing without a key |
| `EZCODE_DATA_DIR` | `./data` | storage directory |
| `EZCODE_MAX_LEVEL_MB` | `8` | payload limit |
| `EZCODE_MAX_LEVELS` | `500` | server capacity |
| `EZCODE_WRITE_RATE` | `30` | write requests/minute/IP |

Notes: anonymous publishing is off by default; likes are unauthenticated
counters (no accounts); there is no moderation UI - delete via the API.
Back up the data directory; it is the whole server state.

## Test

```bash
python3 -m unittest discover -s server -p "test_*.py" -v
```
