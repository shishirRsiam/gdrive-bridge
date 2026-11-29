# gdrive-bridge

**English summary.** gdrive-bridge backs up a server to Google Drive with rclone. It is one Docker image
(`ghcr.io/shishirrsiam/gdrive-bridge:<version>`), and each server needs only one folder,
`/opt/gdrive-bridge`, holding `docker-compose.yml`, `.env`, `jobs.conf` and `rclone/rclone.conf`.

You list host files and folders in `jobs.conf` (`path /etc/nginx`). They are copied to
`gdrive:servers/<server-name>/files/<same path>` and never deleted locally. Apps can also drop files
into an outbox, which is moved to Drive. Each server gets its own Drive folder.

Databases are backed up by your own backup container writing dumps to a folder; add that folder as a
`path`. After each run a status file is written, which the healthcheck reads and an optional webhook
receives. Tests run without Google access.

---

## এটা কী করে

server-এর **ফাইল আর folder-এর কপি Google Drive-এ রাখে**, server-এর ঠিকানা ধরে সাজিয়ে:

```
server-এ                               Google Drive-এ
/etc/nginx/nginx.conf         ──►      servers/<server-এর নাম>/files/etc/nginx/nginx.conf
/var/backups/mydb/db.sql.gz   ──►      servers/<server-এর নাম>/files/var/backups/mydb/db.sql.gz
/srv/gdrive-outbox/<app>/x    ──►      servers/<server-এর নাম>/uploads/<app>/x   (পাঠানোর পরে server থেকে মোছে)
```

- কোন কোন folder বা ফাইল, তা একটা তালিকায় লেখেন: `path /etc/nginx`। যত খুশি।
- server-এর ফাইল কখনো বদলায় না, মোছে না। বদলানো ফাইল আবার upload হয়।
- database: আপনার database backup container dump বানাবে, সেই folder তালিকায় দিন।
- অনেক server একই Google Drive-এ, কিন্তু প্রতিটা নিজের folder-এ (`servers/<নাম>/`)। কেউ কারো ফাইল ছোঁয় না।
- সব ঠিক চলছে কি না: `sh scripts/status.sh`। সমস্যা হলে Discord-এ মেসেজ আসে, চাইলে ERP-তেও (webhook)।
- Drive-এর folder নিজে থেকে তৈরি হয়। Google account বা চাবি বদলালেও হাতে কিছু বানাতে হয় না।

```
  server-এর folder (path)  ─┐
                            ├──► uploader (gdrive-bridge, সবসময় চলে) ──► Google Drive: servers/<নাম>/
  app-এর outbox            ─┘        │
                                     └──► last_run.json ──► healthcheck, webhook (ERP)
```

## শুরু করুন

👉 **[docs/guide/00-shuru.md](docs/guide/00-shuru.md)**: সহজ ভাষায়, ধাপে ধাপে। programmer না হলেও চলবে।

পুরো ক্রম আর সব ডকুমেন্টের তালিকা: **[docs/README.md](docs/README.md)**।

সংক্ষেপে:

**১. একবারই, browser-এ:** Google Cloud-এ নিজের Client ID বানান ([guide/01](docs/guide/01-google-client-id.md))।

**২. একবারই, নিজের কম্পিউটারে** (Docker লাগবে): Google login করে চাবি `rclone.conf` বানান
([guide/02](docs/guide/02-token-on-your-computer.md)):

```sh
mkdir -p ~/gdrive-token && cd ~/gdrive-token
docker run --rm -it -p 127.0.0.1:53682:53683 -v "${PWD}:/config/rclone" ghcr.io/shishirrsiam/gdrive-bridge:v1.5 token
```

**৩. প্রতিটা server-এ** ([guide/03](docs/guide/03-server-setup.md)):

```sh
# নিজের কম্পিউটার থেকে: চাবি পাঠানো
scp -P <ssh-port> ~/gdrive-token/rclone.conf <user>@<server-ip>:/tmp/rclone.conf

# server-এ
sudo install -d -o "$(id -u)" -g "$(id -g)" /opt/gdrive-bridge
docker run --rm -u "$(id -u):$(id -g)" -v /opt/gdrive-bridge:/out ghcr.io/shishirrsiam/gdrive-bridge:v1.5 export
sudo install -d -m 700 /opt/gdrive-bridge/rclone
sudo install -m 600 /tmp/rclone.conf /opt/gdrive-bridge/rclone/rclone.conf && rm /tmp/rclone.conf
sh /opt/gdrive-bridge/install.sh --host-label <server-এর-নাম>
cd /opt/gdrive-bridge && nano jobs.conf          # path /etc/nginx ...
docker compose up -d && sh scripts/status.sh
```

একই চাবি সব server-এ চলে। নতুন server-এ শুধু ৩ করতে হয় ([guide/07](docs/guide/07-new-server.md))।

## রোজকার command (`/opt/gdrive-bridge`-এ)

| কাজ | command |
|-----|---------|
| অবস্থা | `sh scripts/status.sh` |
| এখনই একবার চালানো | `docker compose exec uploader touch /state/run-now` |
| log | `docker compose logs -f uploader` |
| Drive-এ কী আছে | `sh scripts/drive-ls.sh servers/<নাম> 2` |
| Discord-এ test মেসেজ | `docker compose exec uploader /bin/sh /app/entrypoint.sh notify-test` |
| নতুন version | `sh scripts/update.sh v1.5` |

## নিরাপত্তা

- `rclone/rclone.conf` হলো Google Drive-এর চাবি। কাউকে দেবেন না, git-এ দেবেন না। folder 700, ফাইল 600।
- uploader server-এর ফাইল **শুধু পড়তে** পারে। কী Drive-এ যাবে, তা ঠিক হয় শুধু `jobs.conf` থেকে।
  `rclone.conf` কখনো upload হয় না। `/`, `/proc`, `/sys`, `/dev`, `/run`, `/var/lib/docker` দেওয়া যায় না।
- scope `drive.file`: rclone শুধু নিজের বানানো ফাইল দেখে, আপনার Drive-এর বাকি কিছু না।
- বিস্তারিত: [docs/03-operations.md §৬](docs/03-operations.md#৬-rcloneconf-আর-নিরাপত্তা)।

## Development

```sh
make lint            # check-secrets + shellcheck + compose config
make test            # image build করে end-to-end test (Google লাগে না)
make release V=v1.5  # tag push → GitHub Actions: test, তারপর ghcr.io-তে image
```

repo-র গঠন, নিয়ম আর test: [docs/07-development.md](docs/07-development.md)।
