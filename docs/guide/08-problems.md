# ৮. সমস্যা হলে কী করবেন

প্রথমে সবসময় এটা চালান, তারপর নিচের তালিকায় লক্ষণটা খুঁজুন:

```sh
cd /opt/gdrive-bridge
sh scripts/status.sh
```

`[FAIL]` লাইনের নিচে `error:` দিয়ে কারণ লেখা থাকে। সেই লেখার অংশ দিয়ে এই পাতায় খুঁজুন
(browser-এ `Ctrl+F`)।

---

## "Google-এর চাবি বাতিল" (`invalid_grant`, `token expired`, `empty token`)

**মানে:** Google আর ঢুকতে দিচ্ছে না। সাধারণত ঘটে যদি:
- Google account-এর password বদলানো হয়ে থাকে,
- Google account থেকে app-এর অনুমতি সরানো হয়ে থাকে, অথবা
- নিজের Client ID "Testing" অবস্থায় থাকে (৭ দিনে বাতিল হয়: [01-এর গ](01-google-client-id.md#গ-অনুমতির-পাতা-বানানো-oauth-consent-screen) দেখুন)।

**সমাধান: নতুন চাবি বানিয়ে server-এ দেওয়া।**

1. নিজের কম্পিউটারে নতুন চাবি বানান: [02-এর ধাপ ২](02-token-on-your-computer.md#ধাপ-২-login-করে-চাবি-বানানো)।
   **আগের Client ID-ই দিন**, তাহলে Drive-এর পুরোনো ব্যাকআপও দেখা যাবে।
2. প্রতিটা server-এ পাঠান: [02-এর "চালু server-এ চাবি বদলানো"](02-token-on-your-computer.md#পরে-দরকার-হলে-চালু-server-এ-চাবি-বদলানো),
   অংশ গ। সব server-এ একই চাবি চলে, তাই একবার বানালেই হয়।

এক মিনিট পরে প্রতিটা server-এ `sh scripts/status.sh` → ✅ `status: ok`।

<details>
<summary><b>বিকল্প: নিজের কম্পিউটারে Docker না থাকলে, server-এ সরাসরি login</b></summary>

দুটো terminal জানালা লাগবে, দুটোই নিজের কম্পিউটারে খুলবেন।

জানালা ১: একটা "সুড়ঙ্গ" খোলা, আর **খোলা রেখে দেওয়া**। Google login শেষে browser এটা দিয়ে server-এর সাথে কথা বলে:

```sh
ssh -p <ssh-port> -L 53682:127.0.0.1:53682 <user>@<server-ip>
```

জানালা ২: আবার server-এ ঢুকে (`ssh -p <ssh-port> <user>@<server-ip>`):

```sh
cd /opt/gdrive-bridge
docker compose --profile setup run --rm config config reconnect gdrive:
```

- `Use web browser to automatically authenticate?` → `y`
- যে লিংক দেখায় সেটা নিজের browser-এ খুলুন → Google account → Allow → `Success!`
- `Configure this as a Shared Drive?` → `n`

তারপর:

```sh
docker compose restart uploader
docker compose exec uploader touch /state/run-now
```

এক মিনিট পরে `sh scripts/status.sh` → ✅ `status: ok`। একাধিক server থাকলে নতুন চাবির ফাইলটা বাকিগুলোতেও
কপি করুন ([07-এর ধাপ ১](07-new-server.md#ধাপ-১-চাবির-ফাইল-হাতে-রাখা), তারপর
[02-এর অংশ গ](02-token-on-your-computer.md#পরে-দরকার-হলে-চালু-server-এ-চাবি-বদলানো))।
</details>

---

## "অনেক বেশি অনুরোধ" (`rateLimitExceeded`, `403`)

**মানে:** Google কিছুক্ষণের জন্য থামতে বলছে। **সমাধান:** কিছু করতে হবে না, পরের run-এ নিজেই ঠিক হয়ে যায়।
প্রতিদিন হলে নিজের Client ID বানান ([01](01-google-client-id.md))।

log-এ `remote check: ok but slow (40s)` দেখালেও একই কারণ: Google থামতে বলছে, rclone চুপচাপ অপেক্ষা করছে।
rclone-এর সাধারণ Client ID সারা পৃথিবীর অনেকে একসাথে ব্যবহার করে, তাই এটা প্রায়ই হয়। নিজের Client ID
বানালে ঠিক হয় ([01](01-google-client-id.md))।

---

## "Drive ভরে গেছে" (`storageQuotaExceeded`)

**মানে:** Google Drive-এ আর জায়গা নেই। **সমাধান:** [05-এর গ](05-check-backup.md#গ-প্রতি-মাসে-জায়গা-আছে-কি-না) দেখুন।
Drive-এর **Trash**-ও খালি করুন: <https://drive.google.com/drive/trash> → **Empty trash**।

---

## "server-এর নাম নেই" (`HOST_LABEL is empty or invalid`, `required variable HOST_LABEL`)

```sh
cd /opt/gdrive-bridge
nano .env
```

`HOST_LABEL=` লাইনে server-এর নাম দিন (ইংরেজি অক্ষর, সংখ্যা, `-`, space ছাড়া)। save করে:

```sh
docker compose up -d
```

⚠️ চালু থাকা server-এর নাম বদলাবেন না। বদলালে Drive-এ নতুন folder-এ ব্যাকআপ যাবে।

---

## "path ... is not allowed"

**মানে:** [04](04-add-paths.md)-এ এমন ঠিকানা দিয়েছেন যেটা দেওয়া যায় না (`/`, `/proc`, `/sys`, `/dev`, `/run`,
`/var/lib/docker`)। `nano jobs.conf` দিয়ে লাইনটা মুছে দিন বা আরো ভেতরের folder দিন।

## `[SKIPPED] path ...` ("does not exist on the host")

**মানে:** ঠিকানাটা server-এ নেই। `ls -la <ঠিকানা>` দিয়ে দেখুন। বানান, বড়-ছোট হাতের অক্ষর আর `/`
ঠিক আছে কি না মিলিয়ে নিন।

---

## ব্যাকআপ ফাইল Drive-এ আসছে না

একে একে দেখুন:

1. `sh scripts/status.sh`: `status: ok` কি? না হলে ওপরের তালিকা দেখুন।
2. `docker compose ps`: uploader কি `Up` অবস্থায়? না হলে `docker compose up -d`।
3. database-এর dump-এর ক্ষেত্রে: server-এ নতুন dump তৈরিই হচ্ছে কি না দেখুন
   (`ls -la /var/backups/mydb`, যে folder আপনি দিয়েছেন)। নতুন ফাইল না থাকলে সমস্যাটা database backup
   container-এর, gdrive-bridge-এর না।
4. ফাইলটা কি ২ মিনিটের চেয়ে নতুন? নাম কি `.part` বা `.tmp` দিয়ে শেষ? এগুলো ইচ্ছে করেই পরে নেওয়া হয়।
5. `path` লাইন প্রতি ঘণ্টায় একবার চলে। এখনই চালাতে: `docker compose exec uploader touch /state/run-now`

---

## container `unhealthy`

**মানে:** কিছুক্ষণ ধরে কোনো run সফল হয়নি। `sh scripts/status.sh`-এর `error:` লাইন দেখে ওপরের তালিকা মিলিয়ে নিন।
কারণ ঠিক হলে কয়েক মিনিটের মধ্যে আবার `healthy` হয়ে যায়।

## "another run is still in progress"

**মানে:** আগের কাজ এখনো চলছে (বড় ফাইল যাচ্ছে)। এটা ভুল না, অপেক্ষা করুন।

## `permission denied` (outbox-এ লেখার সময়)

`cd /opt/gdrive-bridge && sh install.sh` আবার চালান। folder-এর অনুমতি ঠিক হয়ে যাবে।

## `unauthorized` / `denied` (image নামানোর সময়)

[03-এর ধাপ ২](03-server-setup.md#ধাপ-২-প্রোগ্রামের-ফাইলগুলো-নামানো-server-এ) দেখুন।

---

## কোনোটাই মিলছে না

technical কাউকে এই তিনটা জিনিস দিন:

```sh
cd /opt/gdrive-bridge
sh scripts/status.sh > ~/gdrive-status.txt 2>&1
docker compose logs --tail 200 uploader > ~/gdrive-logs.txt 2>&1
cat VERSION
```

ফাইল দুটো (`~/gdrive-status.txt`, `~/gdrive-logs.txt`) পাঠান। এগুলোয় Google-এর চাবি থাকে না।
তবু পাঠানোর আগে একবার চোখ বুলিয়ে নিন, কোনো password দেখা যাচ্ছে কি না।

**কখনো পাঠাবেন না:** `rclone.conf`, `.env`।
