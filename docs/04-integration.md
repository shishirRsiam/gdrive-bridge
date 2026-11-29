# ERP integration: webhook আর `last_run.json`

এই ডকুমেন্টটা তাদের জন্য, যারা Odoo / Gemten ERP / GIED-এর দিকে ব্যাকআপের অবস্থা গ্রহণ ও
রেকর্ড করবেন। gdrive-bridge ERP-র কোনো code জানে না। এটা শুধু একটা সাধারণ JSON পাঠায়।

## দুটো উপায়

| উপায় | কীভাবে | কখন ভালো |
|-------|--------|----------|
| **Webhook (push)** | প্রতিটা run-এর পরে gdrive-bridge আপনার URL-এ JSON POST করে | ERP অন্য জায়গায় চলে, অথবা তাৎক্ষণিক alert চাই |
| **ফাইল পড়া (pull)** | ERP একই server-এ চলে, `/srv/gdrive-bridge/state/last_run.json` নিজে পড়ে | একই server, network খোলার দরকার নেই |

দুই উপায়েই JSON হুবহু এক।

## Webhook চালু করা

server-এর `/opt/gdrive-bridge/.env`-এ:

```sh
NOTIFY_WEBHOOK_URL=https://erp.example.com/gdrive-bridge/status
NOTIFY_ON=failure                                   # failure | change | always
NOTIFY_AUTH_HEADER="Authorization: Bearer <random-long-token>"
```

তারপর `cd /opt/gdrive-bridge && docker compose up -d`।

| `NOTIFY_ON` | কখন পাঠায় | কাজে লাগে |
|-------------|-----------|-----------|
| `failure` (default) | run-এর `status` = `fail` হলে, প্রতিবার | শুধু alert |
| `change` | `status` আগের run থেকে বদলালে (`ok→fail`, `fail→ok`), আর একেবারে প্রথম run-এ (আগের status সংরক্ষিত না থাকলে) | alert আর "ঠিক হয়ে গেছে" খবর, বেশি message ছাড়া |
| `always` | প্রতিটা run-এ (default-এ প্রতি 5 মিনিটে) | ERP-তে পুরো ইতিহাস আর "শেষ কখন খবর এসেছে" দেখা |

ERP-তে "কোনো খবর আসছে না" ধরতে চাইলে (server বন্ধ, network নেই) `always` দিন, আর ERP-তে নিয়ম
রাখুন: কোনো `host` থেকে 30 মিনিট কিছু না এলে alert।

## HTTP request

```
POST /gdrive-bridge/status HTTP/1.1
Host: erp.example.com
User-Agent: Wget
Content-Type: application/json
Authorization: Bearer <random-long-token>          (NOTIFY_AUTH_HEADER দিলে)
Content-Length: 684

{ ...last_run.json... }
```

- client হলো busybox `wget`। এটা timeout ধরে `NOTIFY_TIMEOUT` (15 সেকেন্ড)।
- **retry নেই।** একটা request হারালে পরের run-এর request আবার আসবে (`always`/`failure`-এ)।
- `2xx` ছাড়া অন্য কোনো উত্তর এলে, বা timeout হলে, uploader-এর log-এ `webhook: POST failed` লেখা হয়।
  তাতে ব্যাকআপের `status` বদলায় না।
- HTTPS-এ বৈধ certificate লাগবে: self-signed বা expired certificate-এ request fail করে।
- redirect (301/302) দেবেন না। সরাসরি শেষ URL দিন।
- URL log-এ লেখা হয় না। তবু token URL-এ না রেখে `NOTIFY_AUTH_HEADER`-এ রাখাই ভালো।

## Endpoint কেমন হওয়া উচিত

1. `Authorization` header মিলিয়ে দেখুন। না মিললে `401`।
2. body JSON হিসেবে parse করুন, `service == "gdrive-bridge"` দেখুন।
3. **দ্রুত `200`** দিন (১৫ সেকেন্ডের অনেক আগে)। ভারী কাজ (email, chatter message) পরে করুন।
4. **একই খবর দুবার এলে যেন সমস্যা না হয়।** unique key হলো `host` + `started_at`। একই key আবার এলে
   আগের record update করুন।
5. অজানা field এলে বাদ দিন, error দেবেন না। ভবিষ্যতের version-এ নতুন field আসতে পারে।

## JSON format

উদাহরণ (একটা job fail, একটা ok):

```json
{
  "service": "gdrive-bridge",
  "host": "server1",
  "trigger": "schedule",
  "started_at": "2026-11-29T03:00:01+06:00",
  "finished_at": "2026-11-29T03:00:09+06:00",
  "duration_seconds": 8,
  "status": "fail",
  "remote_check": {"target": "gdrive:", "status": "ok", "seconds": 1, "error": ""},
  "paths_scanned": true,
  "jobs_total": 2,
  "jobs_failed": 1,
  "jobs": [
    {"mode": "move", "src": "/outbox", "dst": "gdrive:servers/server1/uploads", "retention_days": 90, "status": "ok", "files": 3, "bytes": 52311, "deleted_remote": 0, "error": ""},
    {"mode": "path", "src": "/var/backups/mydb", "dst": "gdrive:servers/server1/files/var/backups/mydb", "retention_days": null, "status": "fail", "files": 0, "bytes": 0, "deleted_remote": 0, "error": "couldn't list files: googleapi: Error 403: Rate Limit Exceeded"}
  ]
}
```

### Top-level field

| Field | Type | মানে |
|-------|------|------|
| `service` | string | সবসময় `"gdrive-bridge"` |
| `host` | string | server-এর `HOST_LABEL`। এটা দিয়েই বোঝা যায় কোন server |
| `trigger` | string | run কেন হলো: `startup` (container চালু), `schedule` (নিয়মিত), `run-now` (হাতে), `once` (`--once` দিয়ে) |
| `started_at`, `finished_at` | string | ISO 8601, timezone offset সহ (`+06:00`) |
| `duration_seconds` | integer | |
| `status` | string | `ok` বা `fail`। সব job `ok`/`skipped` আর `remote_check` `ok`/`skipped` হলে তবেই `ok` |
| `remote_check` | object | `target` (যেমন `gdrive:`), `status` (`ok`, `fail`, `skipped`), `seconds` (integer, কত সময় লাগল, v1.2 থেকে), `error` (string, ফাঁকা হতে পারে) |
| `paths_scanned` | boolean | এই run-এ `path` লাইনগুলো scan হয়েছে কি না (প্রতি `PATHS_INTERVAL` মিনিটে একবার)। `false` হলে `jobs`-এ path job থাকে না। v1.1 থেকে |
| `jobs_total`, `jobs_failed` | integer | |
| `jobs` | array | `jobs.conf`-এর ক্রমে প্রতিটা job |

### `jobs[]` field

| Field | Type | মানে |
|-------|------|------|
| `mode` | string | `move`, `copy` বা `path` (ভুল লাইন হলে যা লেখা ছিল) |
| `src` | string | `move`/`copy`-এ container-এর ভেতরের path, `path`-এ host-এর path |
| `dst` | string | remote path, `${HOST_LABEL}` বসানোর পরে |
| `retention_days` | integer বা `null` | |
| `status` | string | `ok`, `fail`, অথবা `skipped` (source folder বা path এখনো নেই) |
| `files` | integer | এই run-এ কতগুলো ফাইল upload হলো |
| `bytes` | integer | কত byte upload হলো |
| `deleted_remote` | integer | retention-এ remote থেকে কতগুলো ফাইল মুছল (log level `INFO`/`DEBUG` হলে) |
| `error` | string | ছোট error (৩০০ অক্ষর পর্যন্ত), না থাকলে `""` |

**String-এ কী থাকে:** error text rclone বা Google API থেকে আসে। সেটা HTML হিসেবে না দেখিয়ে
plain text হিসেবে দেখান।

### Field নিয়ে নিশ্চয়তা

- ওপরের field-গুলো `v1.x`-এ থাকবে, মানে বদলাবে না।
- নতুন field যোগ হতে পারে। endpoint যেন অজানা field সহ্য করে।

## ERP-তে কী রেকর্ড রাখা যায় (প্রস্তাব)

এক run = এক record:

| ERP field | JSON থেকে |
|-----------|-----------|
| Server | `host` |
| শুরু / শেষ | `started_at` / `finished_at` |
| ফলাফল | `status` |
| ফাইল / আকার | সব `jobs[].files` / `jobs[].bytes` যোগ করে |
| সমস্যা | যেসব job-এর `status == "fail"`, তাদের `dst` + `error` |
| কাঁচা JSON | পুরো body (পরে খুঁজে দেখার জন্য) |

আর প্রতিটা server-এর জন্য "শেষ সফল ব্যাকআপ কখন" রাখুন। database dump-এর folder-এর জন্য বিশেষভাবে
দেখুন: সেই `path` job-এ (`src` = dump-এর folder) `files > 0` থাকা শেষ run কবে হয়েছে। সেটা ২৬ ঘণ্টার
বেশি পুরোনো হলে নতুন dump তৈরিই হচ্ছে না (database backup container-এর সমস্যা), যদিও uploader `ok` দেখায়।

## পরীক্ষা করা

ERP তৈরির আগে request দেখতে চাইলে server-এ, gdrive-bridge-এর compose network-এ একটা ছোট
listener চালান:

```sh
cd /opt/gdrive-bridge
NET=$(docker compose ps -q uploader | xargs docker inspect -f '{{range $k, $v := .NetworkSettings.Networks}}{{$k}}{{end}}')
# একটা terminal-এ (একটা request নিয়ে বন্ধ হয়)
docker run --rm --network "$NET" --name hooktest --entrypoint sh ghcr.io/shishirrsiam/gdrive-bridge:v1.3 \
  -c 'printf "HTTP/1.0 200 OK\r\nContent-Length: 0\r\n\r\n" | nc -l -p 8080'
```

অন্য terminal-এ `.env`-এ `NOTIFY_WEBHOOK_URL=http://hooktest:8080/test` আর `NOTIFY_ON=always`
দিয়ে `docker compose up -d`, তারপর `docker compose exec uploader touch /state/run-now`। প্রথম
terminal-এ পুরো request দেখা যাবে। শেষে `.env` আগের মতো করে `docker compose up -d`।

## Discord

ERP-র webhook ছাড়াও (বা তার বদলে) একটা Discord channel-এ মানুষের পড়ার মতো ছোট মেসেজ পাঠানো যায়।
দুটো একসাথে চালু রাখা যায়।

```sh
# .env
DISCORD_WEBHOOK_URL=https://discord.com/api/webhooks/<id>/<token>
DISCORD_NOTIFY_ON=change          # change | failure | always
```

প্রতিটা মেসেজে থাকে:
1. এক লাইনের সারাংশ (✅ বা ❌, server, trigger, সময়, কত ফাইল)
2. fail হলে কোন job-এ কী error (সর্বোচ্চ ৩টা)
3. 🕐 কখন, `.env`-এর `TZ` অনুযায়ী, UTC offset সহ
4. ওই run-এর log, একটা code block-এ (Discord-এ monospace দেখায়)

````text
❌ **server1**: backup FAILED (schedule, 9s): 1 of 2 jobs failed
• path /var/backups/mydb: couldn't list files: googleapi: Error 403: Rate Limit Exceeded
🕐 2026-11-30 03:00:09 UTC+06:00
```
03:00:01 run started (trigger: schedule)
03:00:02 remote check: ok (1s)
03:00:02 job 1: move /outbox gdrive:servers/server1/uploads 90
03:00:02 + rclone mkdir gdrive:servers/server1/uploads
...
03:00:09 run finished: fail (2 jobs, 1 failed, 9s)
```
````

log block ছোট রাখা হয়, কারণ Discord-এ একটা মেসেজে সর্বোচ্চ ২০০০ অক্ষর ধরে:
- তারিখ বাদ (উপরে আছে), শুধু সময়
- rclone-এর সব call-এ একই থাকা flag (`--log-level ...`, `--exclude ...`) আর
  "Starting transaction limiter" লাইন বাদ
- তারপরও লম্বা হলে প্রথমে rclone-এর `INFO`/`STATS` লাইন বাদ যায় (error আর warning থাকে), তারপর
  পুরোনো লাইন। পুরো log: `docker compose logs uploader`।

| `DISCORD_NOTIFY_ON` | কখন |
|---------------------|-----|
| `change` (default) | container চালু হলে একবার, ok থেকে fail হলে, আবার ok হলে। fail চলতে থাকলে বারবার পাঠায় না |
| `failure` | প্রতিটা fail run (প্রতি `UPLOAD_INTERVAL`-এ একবার, যতক্ষণ fail) |
| `always` | প্রতিটা run। default ৫ মিনিটে দিনে ~২৮৮টা মেসেজ |

- request: `POST`, `Content-Type: application/json`, body `{"username": "gdrive-bridge", "content": "..."}`।
  Discord উত্তর দেয় `204`।
- URL-টাই চাবি: যার কাছে আছে, সে channel-এ লিখতে পারে। git-এ দেবেন না। ফাঁস হলে Discord-এ webhook
  মুছে নতুন বানান।
- পরীক্ষা: `docker compose exec uploader /bin/sh /app/entrypoint.sh notify-test`। `discord: sent` দেখালে
  channel-এ একটা 🔔 test মেসেজ আসবে। `.env` বদলানোর পরে আগে `docker compose up -d`।
