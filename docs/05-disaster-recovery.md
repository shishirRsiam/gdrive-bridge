# Disaster recovery: Drive থেকে সব ফিরিয়ে আনা

**কখন দরকার:** server হারিয়ে গেছে, disk নষ্ট হয়েছে, অথবা ভুল করে database মুছে গেছে।
`restore-test.sh` শুধু পরীক্ষা করে। এই ডকুমেন্টটা **আসল** restore-এর জন্য।

> ⚠️ চালু production database-এর ওপর restore করার আগে অবশ্যই সেটার একটা কপি রাখুন
> (ধাপ ৪-এর শুরু)। আর প্রথমে [restore-test](../README.md#১২-restore-test) দিয়ে
> নিশ্চিত হয়ে নিন যে dump ঠিক আছে।

## কী কী ফেরত পাওয়া যায়

| জিনিস | Drive-এ কোথায় | কতদিনের |
|-------|----------------|---------|
| Postgres dump (প্রতিদিন একটা) | `servers/<label>/pg-backups/daily/<db>-YYYYmmdd.sql.gz` | শেষ 60 দিন |
| Odoo filestore (প্রতিদিন একটা) | `servers/<label>/uploads/odoo/odoo-filestore-<db>-YYYYmmdd-HHMM.tar.gz` | শেষ 90 দিন |
| outbox-এর অন্য ফাইল | `servers/<label>/uploads/<project>/` | শেষ 90 দিন |

**শেষ dump-এর পরের ডেটা হারাবে।** `@daily` schedule হলে সর্বোচ্চ প্রায় এক দিনের।

## ০. নতুন server প্রস্তুত করা

1. Docker আর Docker Compose v2 install করুন।
2. `rclone.conf` কপি করুন (README [§৬](../README.md#৬-নতুন-server-যোগ-করা))। সব server-এর
   কপি একই, তাই অন্য যেকোনো চালু server থেকে নিলেই হবে। কোনো server না থাকলে আবার login করুন।
   একই client ID দিয়ে login করতে হবে, নইলে পুরোনো ফাইল দেখা যাবে না (`drive.file`)।
3. gdrive-bridge install করুন। **পুরোনো `HOST_LABEL` দিন**, যদি এই server পুরোনোটার জায়গা নেয়।
   তাহলে নতুন ব্যাকআপ একই folder-এ যাবে, আর retention-ও আগের মতো চলবে:

```sh
sudo install -d -o "$(id -u)" -g "$(id -g)" /opt/gdrive-bridge
docker run --rm -u "$(id -u):$(id -g)" -v /opt/gdrive-bridge:/out ghcr.io/shishirrsiam/gdrive-bridge:v1.0 export
sh /opt/gdrive-bridge/install.sh --host-label server1
```

**uploader এখনো চালু করবেন না** (`--start` দেবেন না)। নইলে restore শেষ হওয়ার আগে retention চলবে।

## ১. কোন ব্যাকআপ নেবেন তা খোঁজা

```sh
cd /opt/gdrive-bridge
sh scripts/drive-ls.sh servers 1                                   # কোন কোন server-এর folder আছে
sh scripts/drive-ls.sh servers/server1/pg-backups/daily         # dump-এর তালিকা, তারিখ সহ
sh scripts/drive-ls.sh servers/server1/uploads/odoo             # filestore-এর তালিকা
```

একই দিনের dump আর filestore বেছে নিন (যেমন `gemten-20261129.sql.gz` আর
`odoo-filestore-gemten-20261129-0030.tar.gz`)।

## ২. নামানো

```sh
install -d -m 700 ~/restore
L=server1
docker compose run --rm --no-deps -v "$HOME/restore:/restore" uploader \
    copy gdrive:servers/$L/pg-backups/daily/gemten-20261129.sql.gz /restore/
docker compose run --rm --no-deps -v "$HOME/restore:/restore" uploader \
    copy gdrive:servers/$L/uploads/odoo/odoo-filestore-gemten-20261129-0030.tar.gz /restore/

ls -la ~/restore
gzip -t ~/restore/gemten-20261129.sql.gz && echo "dump ok"
tar -tzf ~/restore/odoo-filestore-gemten-20261129-0030.tar.gz | head
```

## ৩. Odoo stack চালু করা (শুধু database)

Odoo project-এর compose ফাইল নতুন server-এ রাখুন (তার নিজের repo বা ব্যাকআপ থেকে), `.env` সহ।
`POSTGRES_PASSWORD` আগের মতোই দিন। তারপর **শুধু db** চালু করুন:

```sh
cd /path/to/odoo-project
docker compose up -d db
docker compose exec db pg_isready -U odoo
```

Odoo নিজে এখনো চালু করবেন না। চালু হলে খালি database বানিয়ে ফেলতে পারে।

## ৪. Database restore

**এই server-এ আগে থেকেই DB থাকলে** (যেমন ভুল করে ডেটা মুছে গেছে, server হারায়নি),
আগে Odoo থামান আর DB-র একটা কপি রাখুন:

```sh
docker compose stop odoo
docker compose exec -T db pg_dump -U odoo gemten | gzip > ~/restore/before-restore-$(date +%Y%m%d-%H%M).sql.gz
docker compose exec -T db psql -U odoo -d postgres -c 'ALTER DATABASE gemten RENAME TO gemten_old'
```

তারপর নতুন ফাঁকা DB, একই নামে, owner `odoo`:

```sh
docker compose exec -T db createdb -U odoo -O odoo gemten
gunzip -c ~/restore/gemten-20261129.sql.gz \
  | docker compose exec -T db psql -U odoo -d gemten -q 2> ~/restore/restore-errors.log
grep -c ERROR ~/restore/restore-errors.log; head ~/restore/restore-errors.log
```

- restore চলার সময় screen-এ একটা `set_config` টেবিল দেখাতে পারে। এটা স্বাভাবিক।
- `ERROR` গোনা `0` হওয়াই ভালো। দু-একটা `already exists` (যেমন `plpgsql` extension) সাধারণত সমস্যা না।
  `permission denied` বা `role ... does not exist` এলে থামুন: সেই role আগে বানাতে হবে।
- dump-এ `OWNER TO odoo` থাকে, তাই `odoo` role থাকতেই হবে (Odoo stack-এর `POSTGRES_USER`)।

পরীক্ষা:

```sh
docker compose exec -T db psql -U odoo -d gemten -tAc "select count(*) from res_users"
docker compose exec -T db psql -U odoo -d gemten -tAc "select max(create_date) from account_move"   # শেষ ডেটা কবের
```

## ৫. Filestore restore

Odoo-র data volume-এ (`/var/lib/odoo`) filestore রাখুন। volume-এর নাম Odoo service-এর
`volumes:`-এ পাওয়া যায় (যেমন `odoo-web-data`)। compose project-এর নাম সামনে যোগ হয়:
`docker volume ls | grep odoo-web-data` দিয়ে পুরো নামটা দেখে নিন।

```sh
VOL=odooproject_odoo-web-data          # docker volume ls থেকে পুরো নাম
docker run --rm -v "$VOL":/var/lib/odoo -v "$HOME/restore":/restore:ro alpine:3.20.3 sh -euc '
  mkdir -p /var/lib/odoo/filestore
  if [ -e /var/lib/odoo/filestore/gemten ]; then
    mv /var/lib/odoo/filestore/gemten /var/lib/odoo/filestore/gemten.old
  fi
  tar -xzf /restore/odoo-filestore-gemten-20261129-0030.tar.gz -C /var/lib/odoo/filestore
  chown -R 101:101 /var/lib/odoo
'
```

- archive-এর ভেতরে `gemten/...` আছে, তাই `filestore/gemten/` তৈরি হয়। folder-এর নাম DB-র নামের সাথে **হুবহু**
  মিলতে হবে।
- `101:101` হলো official Odoo image-এর `odoo` user। আপনার image-এ কত, সেটা দেখে নিন:
  `docker compose run --rm --no-deps odoo id`।

## ৬. Odoo চালু ও যাচাই

```sh
docker compose up -d
docker compose logs -f odoo          # error নেই তো?
```

browser-এ login করুন। কয়েকটা পুরোনো attachment (invoice PDF, product image) খুলে দেখুন।
filestore ঠিক না থাকলে ছবি ভাঙা দেখায়, আর log-এ `FileNotFoundError` আসে।

## ৭. ব্যাকআপ আবার চালু করা

```sh
cd /path/to/odoo-project && docker compose up -d pg-backup odoo-filestore-backup
cd /opt/gdrive-bridge && docker compose up -d && sh scripts/status.sh
```

পরের দিন দেখে নিন নতুন dump Drive-এ গেছে কি না ([operations.md](03-operations.md#২-নিয়মিত-check))।

## ৮. পরিষ্কার করা

সব ঠিক থাকলে কয়েক দিন পরে:

```sh
docker compose exec -T db psql -U odoo -d postgres -c 'DROP DATABASE gemten_old'   # যদি বানিয়েছিলেন
rm -rf ~/restore      # dump-এ সব ডেটা আছে, রেখে দেবেন না
```

`filestore/gemten.old` থাকলে সেটাও মুছে দিন।

## Restore drill (অনুশীলন)

বছরে অন্তত একবার পুরো প্রক্রিয়াটা একটা test server বা আলাদা compose project-এ করে দেখুন।
সময় লিখে রাখুন (কত মিনিটে সব ফেরত এলো)। মাসিক `restore-test.sh --into-db --cleanup` শুধু dump
পরীক্ষা করে। filestore আর Odoo চালু হওয়া এই drill-এই কেবল ধরা পড়ে।
