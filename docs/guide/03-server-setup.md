# ৩. server-এ বসানো

**কী হবে:** server-এ "পিয়ন" (gdrive-bridge) বসানো হবে, চাবি দেওয়া হবে, আর সে চলতে শুরু করবে।
**কখন:** প্রতিটা server-এ একবার। **সময়:** ১৫ মিনিট।

**লাগবে:**
- আগের ধাপে বানানো চাবির ফাইল `rclone.conf`, আপনার কম্পিউটারে ([02](02-token-on-your-computer.md))
- server-এ SSH ([কীভাবে](00-shuru.md#১-server-এ-ঢোকা))
- [তথ্যের খাতা](00-shuru.md#আপনার-তথ্যের-খাতা-আগে-লিখে-রাখুন): server-এর ঠিকানা আর এই server-এর নাম (HOST_LABEL)

এই পাতায় দুই জায়গায় কাজ হবে: বেশিরভাগ **server-এ**, শুধু ধাপ ৩-এর ক অংশ **নিজের কম্পিউটারে**।
প্রতিটা ধাপের শুরুতে লেখা আছে কোথায়।

---

## ধাপ ১: Docker আছে কি না দেখা (server-এ)

server-এ ঢুকুন ([কীভাবে](00-shuru.md#১-server-এ-ঢোকা)), তারপর:

```sh
docker --version
docker compose version
```

✅ দেখবেন: `Docker version 2x.x...` আর `Docker Compose version v2...` (বা তার বেশি)।
❌ `command not found` এলে: server-এ Docker বসানো নেই। technical কাউকে বলুন Docker বসিয়ে দিতে।

```sh
docker ps
```

✅ একটা তালিকা (খালিও হতে পারে)।
❌ `permission denied` এলে এটা চালান, তারপর `exit` দিয়ে বের হয়ে আবার ঢুকুন:

```sh
sudo usermod -aG docker "$USER"
```

## ধাপ ২: প্রোগ্রামের ফাইলগুলো নামানো (server-এ)

```sh
sudo install -d -o "$(id -u)" -g "$(id -g)" /opt/gdrive-bridge
docker run --rm -u "$(id -u):$(id -g)" -v /opt/gdrive-bridge:/out ghcr.io/shishirrsiam/gdrive-bridge:v1.5 export
```

✅ শেষে দেখবেন: `exported gdrive-bridge v1.5 deploy files to /out`।

❌ `denied` বা `unauthorized` এলে: প্রোগ্রামটা (image) এখনো private। দুটো উপায়:
- repo-র মালিককে বলুন GitHub-এ package-টা **public** করে দিতে, অথবা
- নিজে login করুন: GitHub → Settings → Developer settings → Personal access tokens → **Tokens (classic)** →
  **Generate new token** → শুধু `read:packages`-এ টিক → Generate → token-টা copy করুন। তারপর server-এ:

  ```sh
  docker login ghcr.io
  ```

  `Username`-এ GitHub-এর নাম, `Password`-এ token paste করুন (স্ক্রিনে দেখা যাবে না), Enter।
  `Login Succeeded` দেখালে ধাপ ২ আবার চালান।

## ধাপ ৩: চাবি পাঠানো

**ক) নিজের কম্পিউটার থেকে server-এ পাঠানো.** server-এর জানালা খোলা রেখে **নিজের কম্পিউটারে আরেকটা
terminal** খুলুন (server-এ না ঢুকে), তারপর:

Windows (PowerShell):

```powershell
scp -P <ssh-port> $HOME\gdrive-token\rclone.conf <user>@<server-ip>:/tmp/rclone.conf
```

Mac / Linux:

```sh
scp -P <ssh-port> ~/gdrive-token/rclone.conf <user>@<server-ip>:/tmp/rclone.conf
```

password চাইলে দিন। ✅ শেষে `rclone.conf  100%` দেখাবে। এই জানালা বন্ধ করতে পারেন।

**খ) server-এ চাবি জায়গামতো রাখা.** server-এর জানালায় ফিরে:

```sh
sudo install -d -m 700 /opt/gdrive-bridge/rclone
sudo install -m 600 /tmp/rclone.conf /opt/gdrive-bridge/rclone/rclone.conf
rm /tmp/rclone.conf
```

✅ কোনো লেখা আসবে না। সেটাই ঠিক।

> এই server-এ আগে থেকে gdrive-bridge চলছিল? তাহলে চাবি হয়তো আগেই আছে (`/opt/gdrive-bridge/rclone/rclone.conf`,
> বা পুরোনো জায়গা `/opt/rclone/rclone.conf`, যেটা `install.sh` নিজেই নতুন জায়গায় কপি করে)। চাবি বদলাতে হলে
> [02-এর "চালু server-এ চাবি বদলানো"](02-token-on-your-computer.md#পরে-দরকার-হলে-চালু-server-এ-চাবি-বদলানো) দেখুন।

## ধাপ ৪: বসানো (install, server-এ)

`server1`-এর জায়গায় আপনার খাতার **HOST_LABEL** দিন:

```sh
sh /opt/gdrive-bridge/install.sh --host-label server1
```

এটা নিজে নিজেই সব folder বানায়, আর সব কিছু ঠিক আছে কি না দেখে (চাবি কাজ করছে কি না সহ)।
password চাইলে server-এর password দিন।

✅ প্রতিটা লাইনের শুরুতে সবুজ `ok`, আর শেষে `==> done. Start with: ...`।
- হলুদ `warn` এলে পড়ে দেখুন। `/dev/fuse not found` এলে সমস্যা নেই।
- লাল `error` এলে থামুন। লেখাটা পড়ুন, বেশিরভাগ সময় সেখানেই বলা থাকে কী করতে হবে।
  না বুঝলে [08 - সমস্যা হলে](08-problems.md) দেখুন।
- `rclone.conf not found` এলে ধাপ ৩ হয়নি, বা ঠিক জায়গায় যায়নি। ধাপ ৩ আবার করুন।

## ধাপ ৫: setting একবার দেখে নেওয়া (server-এ)

```sh
cd /opt/gdrive-bridge
nano .env
```

সবার ওপরে দেখুন:

```
HOST_LABEL=server1                                       ← আপনার দেওয়া নাম
GDRIVE_BRIDGE_IMAGE=ghcr.io/shishirrsiam/gdrive-bridge:v1.5
```

এখন আর কিছু বদলাতে হবে না। `Ctrl+X` দিয়ে বের হয়ে যান (কিছু বদলালে `Ctrl+O`, Enter দিয়ে save করে তারপর)।

## ধাপ ৬: চালু করা (server-এ)

```sh
cd /opt/gdrive-bridge
docker compose up -d
```

✅ দেখবেন: `Container gdrive-bridge-uploader-1  Started`।

এক মিনিট অপেক্ষা করুন, তারপর:

```sh
docker compose ps
```

✅ `STATUS`-এ `Up ... (healthy)`। প্রথম এক মিনিট `(health: starting)` দেখাতে পারে, সেটাও ঠিক।

## ধাপ ৭: পরীক্ষা: একটা ফাইল পাঠিয়ে দেখা (server-এ)

```sh
echo "hello" > /srv/gdrive-outbox/misc/hello.txt
touch -d '5 minutes ago' /srv/gdrive-outbox/misc/hello.txt
docker compose exec uploader touch /state/run-now
```

(দ্বিতীয় লাইনটা ফাইলকে "৫ মিনিট পুরোনো" বানায়। পিয়ন একেবারে নতুন ফাইল ধরে না, কারণ সেটা হয়তো এখনো লেখা হচ্ছে।
তৃতীয় লাইন বলে "এখনই একবার যাও"।)

২০ সেকেন্ড অপেক্ষা করে:

```sh
sh scripts/status.sh
```

✅ ওপরে `status:   ok`, আর `[OK] move /outbox -> ...  files=1`।

এখন Google Drive খুলুন (browser-এ, <https://drive.google.com>)। দেখবেন
`servers` → `server1` → `uploads` → `misc` → `hello.txt`। 🎉

> Drive-এর browser-এ folder দেখা যায়। তবে gdrive-bridge শুধু নিজের বানানো ফাইলই দেখে,
> হাতে upload করা ফাইল দেখে না। এটা ইচ্ছে করেই এমন, নিরাপত্তার জন্য।

## এরপর

- এই server-এ কোন folder-এর ব্যাকআপ হবে, তা লিখুন → [04 - ফাইল আর folder যোগ করা](04-add-paths.md)
- ব্যাকআপে সমস্যা হলে Discord-এ খবর পেতে চান? → [05-এর ঘ](05-check-backup.md#ঘ-একবার-সমস্যা-হলে-discord-এ-খবর-পাওয়া)
- আরও server আছে? প্রতিটায় এই পাতা আবার করুন, প্রতিবার **নতুন HOST_LABEL** দিয়ে ([07](07-new-server.md))।
- সব server বসানো শেষ? নিজের কম্পিউটার থেকে চাবি মুছুন ([02-এর শেষে](02-token-on-your-computer.md#সব-server-বসানো-শেষে-নিজের-কম্পিউটার-থেকে-চাবি-মোছা))।
