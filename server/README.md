# EZCode level server

A tiny, dependency-free, self-hostable API for sharing levels. One Python
file, file-based storage, no database. Meant to be shared on forums and run
on a VPS, a Raspberry Pi or a home NAS.

## Run

```bash
python3 server/ezcode_server.py
```

Then point EZCode at it: `EZCODE_LEVELS_URL=http://your-host:8080/`
(or `catalog_url` in `user://online_levels.cfg`).

Docker:

```bash
docker build -t ezcode-levels server/
docker run -p 8080:8080 -v ezcode-data:/data ezcode-levels
```

Docker Compose:

```bash
cd server
docker compose up -d
# change the host port with EZCODE_PORT=9090 docker compose up -d
```

Systemd example:

```ini
[Unit]
Description=EZCode level server
After=network.target

[Service]
ExecStart=/usr/bin/python3 /opt/ezcode/server/ezcode_server.py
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
| POST | `/api/levels` | - | publish (JSON with `payload_base64`) |
| POST | `/api/levels/<id>/like` | - | like |

Publish example:

```bash
curl -X POST http://localhost:8080/api/levels \
  -H "Content-Type: application/json" \
  -d "{\"id\":\"my_level\",\"title\":\"My Level\",\"author\":\"me\",
       \"description\":\"Short blurb\",\"payload_base64\":\"$(base64 -w0 my_level.ezp)\"}"
```

## Configuration

| Env | Default | Meaning |
| --- | --- | --- |
| `EZCODE_SERVER_HOST` | `0.0.0.0` | bind address |
| `EZCODE_SERVER_PORT` | `8080` | port |
| `EZCODE_DATA_DIR` | `./data` | storage directory |
| `EZCODE_MAX_LEVEL_MB` | `8` | payload limit |
| `EZCODE_MAX_LEVELS` | `500` | server capacity |
| `EZCODE_WRITE_RATE` | `30` | write requests/minute/IP |

Notes: publishing is open and rate limited (no accounts, no API keys);
likes are unauthenticated counters. There is no moderation UI - operators
remove a level by deleting its folder from the data directory. Back up the
data directory; it is the whole server state.

## Test

```bash
python3 -m unittest discover -s server -p "test_*.py" -v
```
