# ৪. কোন ফাইল আর folder-এর ব্যাকআপ হবে, তা যোগ করা

**কী হবে:** server-এর যে folder বা ফাইলের ঠিকানা (path) আপনি তালিকায় লিখবেন, পিয়ন সেগুলোর কপি
Google Drive-এ রেখে আসবে, **একই ঠিকানা ধরে সাজিয়ে**:

| server-এ | Google Drive-এ |
|----------|----------------|
| `/etc/nginx/nginx.conf` | `servers/<server-এর নাম>/files/etc/nginx/nginx.conf` |
| `/var/backups/mydb/db-20261129.sql.gz` | `servers/<server-এর নাম>/files/var/backups/mydb/db-20261129.sql.gz` |
| `/home/<user>/documents/report.pdf` | `servers/<server-এর নাম>/files/home/<user>/documents/report.pdf` |

- server-এর ফাইল **যেমন আছে তেমনই থাকে**, কিছু মোছে না, কিছু বদলায় না।
- server-এ কোনো ফাইল বদলালে Drive-এর কপিটাও নতুন করে দেওয়া হয়।
- server থেকে কোনো ফাইল মুছে দিলেও Drive-এর কপি থেকে যায়।
- যত খুশি folder বা ফাইল যোগ করতে পারেন।

**সময়:** ৫ মিনিট। **লাগবে:** [03](03-server-setup.md) শেষ হওয়া।

---

## ধাপ ১: কোনগুলোর ব্যাকআপ চান, তার তালিকা বানানো

খাতায় ঠিকানাগুলো লিখুন। কিছু সাধারণ উদাহরণ:

| কী | সাধারণ ঠিকানা |
|----|---------------|
| ওয়েবসাইটের setting (nginx) | `/etc/nginx` |
| কোনো app-এর setting ফাইল | `/opt/<app>/docker-compose.yml`, `/opt/<app>/.env` |
| database-এর ব্যাকআপ (dump) | আপনার database backup container যে folder-এ রাখে, যেমন `/var/backups/mydb` |
| upload করা ছবি বা document | যেমন `/srv/<app>/uploads` |

একটা ঠিকানা আসলে আছে কি না, এভাবে দেখুন:

```sh
ls -la /etc/nginx
```

✅ ভেতরের ফাইলের তালিকা আসবে। ❌ `No such file or directory` এলে ঠিকানাটা ভুল।

**এগুলো দেওয়া যাবে না** (দিলে সেই লাইনটা fail দেখাবে, অন্য কিছুর ক্ষতি হবে না):
`/` (পুরো disk), `/proc`, `/sys`, `/dev`, `/run`, `/var/lib/docker` (চলমান database আর container-এর
নিজের ফাইল। চলার সময় কপি করলে কপিটা নষ্ট হয়), আর Google-এর চাবির folder। `rclone.conf` নামের
ফাইল কোথাও থাকলেও কখনো upload হয় না।

⚠️ `.env` বা password থাকা ফাইলও আপনার Drive-এ যাবে। Drive শুধু আপনার account থেকেই দেখা যায়,
তবু এমন ফাইল দেওয়ার আগে ভেবে নিন।

## ধাপ ২: তালিকাটা setting-এ লেখা

```sh
cd /opt/gdrive-bridge
nano jobs.conf
```

ফাইলের ভেতরে `path` লেখা উদাহরণ আছে। `#` দিয়ে শুরু হওয়া লাইন শুধু ব্যাখ্যা। **একেবারে নিচে**
প্রতিটা ঠিকানার জন্য একটা করে লাইন লিখুন, শুরুতে `path` আর একটা space দিয়ে:

```
path /etc/nginx
path /var/backups/mydb
path /opt/myapp/docker-compose.yml
```

- folder বা একটা ফাইল, দুটোই দেওয়া যায়।
- ঠিকানায় space থাকলেও চলবে: `path /home/<user>/my documents`
- লাইনের শুরুতে `#` দেবেন না, তাহলে লাইনটা বন্ধ থাকবে।

save: `Ctrl+O`, Enter। বের হওয়া: `Ctrl+X`।

restart লাগবে না। পিয়ন প্রতি run-এ তালিকাটা নতুন করে পড়ে।

## ধাপ ৩: এখনই একবার চালিয়ে দেখা

```sh
docker compose exec uploader touch /state/run-now
```

বড় folder হলে প্রথমবার সময় লাগে (অনেক GB হলে কয়েক ঘণ্টাও লাগতে পারে)। এক মিনিট পরে দেখুন:

```sh
sh scripts/status.sh
```

✅ প্রতিটা লাইনের জন্য এরকম দেখাবে:

```
  [OK] path /etc/nginx -> gdrive:servers/server1/files/etc/nginx  files=12 bytes=48211
```

- `files=` = এই বার কতগুলো ফাইল গেল। প্রথম বার অনেক, পরে শুধু যেগুলো বদলেছে।
- `[SKIPPED]` = ঠিকানাটা server-এ নেই (বানানে ভুল?)।
- `[FAIL]` = নিষিদ্ধ ঠিকানা, অথবা অন্য সমস্যা। নিচে `error:` লাইনে কারণ লেখা থাকে।
- run শেষ না হলে `another run is still in progress` দেখাতে পারে। একটু পরে আবার দেখুন।

Google Drive-এ: `servers` → আপনার server → `files` → ...। সেখানে server-এর মতোই folder সাজানো দেখবেন। 🎉

## কত পর পর কপি হয়?

- folder-গুলো **প্রতি ঘণ্টায়** একবার মিলিয়ে দেখা হয়। বদলানো বা নতুন ফাইলগুলো পাঠানো হয়।
- container চালু হওয়ার সময় আর `run-now` দিলে সাথে সাথে।
- সময়টা বদলাতে চাইলে `/opt/gdrive-bridge/.env`-এ `PATHS_INTERVAL=60` (মিনিটে) বদলে
  `docker compose up -d` দিন। যেমন দিনে একবার চাইলে `1440`।
- যে ফাইল এই মুহূর্তে লেখা হচ্ছে (২ মিনিটের চেয়ে নতুন), সেটা পরের বার যায়।

## database-এর ব্যাকআপ

পিয়ন চলমান database নিজে কপি করে না, কারণ চলার সময় কপি করলে সেটা নষ্ট হয়। নিয়মটা হলো:

1. আপনার database backup container প্রতিদিন database-এর একটা **dump** ফাইল বানিয়ে কোনো folder-এ রাখবে,
   যেমন `/var/backups/mydb`। কোন folder-এ রাখে, সেটা ওই container-এর setting-এ দেখুন।
2. সেই folder-টা ধাপ ২-এর মতো `path /var/backups/mydb` দিয়ে যোগ করুন।

ব্যস। নতুন dump তৈরি হলে পরের scan-এ Drive-এ চলে যাবে।

পুরোনো dump server থেকে মুছে গেলেও Drive-এ থেকে যায়। তাই Drive-এ জায়গা ধীরে ধীরে বাড়বে।
[05](05-check-backup.md#গ-প্রতি-মাসে-জায়গা-আছে-কি-না)-এর মাসিক check-এ চোখ রাখুন।

## কোনো ঠিকানা বাদ দেওয়া

`nano jobs.conf`, তারপর লাইনটা মুছুন বা শুরুতে `#` দিন, আর save করুন। এরপর আর কপি হবে না।
Drive-এ আগে যা গেছে, তা থেকে যাবে। মুছতে চাইলে browser-এ Drive খুলে নিজে মুছুন।

## এরপর

→ [05 - ব্যাকআপ ঠিক আছে কি না দেখা](05-check-backup.md)
