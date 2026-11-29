# ৯. নিজের কম্পিউটারে Google login করে চাবি বানানো (সহজ উপায়)

**কী হবে:** Google-এ login করে চাবির ফাইল `rclone.conf` বানানো হবে **আপনার নিজের কম্পিউটারে**,
Docker দিয়ে। তারপর ফাইলটা server-এ কপি করবেন।

**কেন এই উপায়:** server-এ browser নেই। তাই server-এ login করতে দুটো terminal জানালা আর একটা SSH
"সুড়ঙ্গ" লাগে ([02-এর চ](02-google-client-id.md#চ-server-কে-নতুন-চাবি-দেওয়া))। নিজের কম্পিউটারে browser
হাতের কাছেই থাকে, তাই login এক command-এ হয়ে যায়।

**কখন লাগে:**
- প্রথমবার, নিজের Client ID বানানোর পরে ([02](02-google-client-id.md)-এর খ থেকে ঙ শেষ করে, চ-এর বদলে এটা)।
- চাবি বাতিল হলে (`invalid_grant`, [07](07-problems.md#google-এর-চাবি-বাতিল-invalid_grant-token-expired-empty-token))।
- অন্য Google account-এ ব্যাকআপ নিতে চাইলে।

**সময়:** ১০ মিনিট। **লাগবে:**
- নিজের কম্পিউটারে Docker (নিচে ধাপ ১)
- Client ID আর Client secret ([02-এর ঙ](02-google-client-id.md#ঙ-চাবি-বানানো-client-id-আর-secret))
- server-এ SSH ([০](00-shuru.md#১-server-এ-ঢোকা))

⚠️ **নতুন চাবি পুরোনো চাবির রাখা ফাইল দেখতে পায় না** (`drive.file` নিয়মের কারণে)। Client ID বা Google
account বদলালে Drive-এর পুরোনো ব্যাকআপ browser-এ থাকে, কিন্তু gdrive-bridge সেগুলো আর দেখবে না।
নতুন ব্যাকআপ নতুন করে শুরু হবে, Drive-এ folder নিজে থেকে তৈরি হবে। একই Client ID আর একই account দিয়ে
আবার login করলে এই সমস্যা নেই।

---

## ধাপ ১: নিজের কম্পিউটারে Docker আছে কি না

terminal খুলুন:
- **Windows:** Start → `PowerShell` লিখে খুলুন
- **Mac:** Spotlight (`Cmd+Space`) → `Terminal`
- **Linux:** Terminal

লিখুন:

```sh
docker --version
```

✅ `Docker version 2x.x.x ...` দেখালে আছে, ধাপ ২-এ যান।

❌ `not recognized` বা `command not found` এলে Docker বসান:
- **Windows / Mac:** <https://www.docker.com/products/docker-desktop/> থেকে **Docker Desktop** নামিয়ে বসান।
  বসানোর পরে Docker Desktop খুলুন, আর নিচের দিকে **Engine running** না দেখানো পর্যন্ত অপেক্ষা করুন।
  Windows-এ restart চাইতে পারে।
- **Linux (Ubuntu):** `sudo apt install docker.io`, তারপর `sudo usermod -aG docker $USER`, তারপর
  log out করে আবার log in।

তারপর আবার `docker --version` দিয়ে দেখে নিন।

## ধাপ ২: login করে চাবি বানানো

**ক) একটা খালি folder বানিয়ে তার ভেতরে যাওয়া।**

Windows (PowerShell):

```powershell
mkdir $HOME\gdrive-token
cd $HOME\gdrive-token
```

Mac / Linux:

```sh
mkdir -p ~/gdrive-token
cd ~/gdrive-token
```

**খ) এই command চালানো** (Windows, Mac, Linux সবখানে একই):

```sh
docker run --rm -it -p 127.0.0.1:53682:53683 -v "${PWD}:/config/rclone" ghcr.io/shishirrsiam/gdrive-bridge:v1.4 token
```

প্রথমবার image নামাতে এক-দুই মিনিট লাগতে পারে। তারপর প্রশ্ন আসবে:

| স্ক্রিনে যা দেখবেন | আপনি যা করবেন |
|--------------------|----------------|
| `client_id:` | Client ID paste করুন → Enter |
| `client_secret (not shown while typing):` | Client secret paste করুন → Enter। লেখাটা দেখা যাবে না, এটাই নিয়ম |
| একটা link: `http://127.0.0.1:53682/auth?state=...` | পুরো link-টা copy করে **নিজের browser-এ** খুলুন |
| browser-এ Google account বেছে নিতে বলবে | **যে account-এর Drive-এ ব্যাকআপ যাবে**, সেটা বেছে নিন |
| `Google hasn't verified this app` | **Advanced** → **Go to gdrive-bridge (unsafe)** → **Continue**। এটা আপনার নিজের বানানো app, তাই নিরাপদ |
| অনুমতি চাইবে | **Continue** বা **Allow** |
| browser-এ `Success!` | browser বন্ধ করে terminal-এ ফিরে আসুন |
| terminal-এ `ok: login works, rclone.conf saved in this folder.` | হয়ে গেছে ✅ |

copy-paste: PowerShell-এ paste করতে **ডান ক্লিক**। Mac-এ `Cmd+V`। Linux terminal-এ `Ctrl+Shift+V`।

Client ID ছাড়া শুধু Enter চাপলে rclone-এর সবার জন্য খোলা চাবি দিয়ে হবে। এটা প্রায়ই ধীর হয়, তাই
না করাই ভালো ([02](02-google-client-id.md)-এর শুরুতে কারণ আছে)।

**কিছু ভুল হলে:**

| লেখা | কী করবেন |
|------|-----------|
| `port is already allocated` বা `address already in use` | আগের কোনো চেষ্টা এখনো চলছে। সেই terminal-এ `Ctrl+C` দিন, বা কম্পিউটার restart করে আবার চেষ্টা করুন |
| `this folder already has an rclone.conf` | এই folder-এ আগে থেকে একটা চাবি আছে। আগে সেটা server-এ পাঠানো হয়েছে কি না দেখুন, তারপর মুছে আবার চালান (ধাপ ৪-এর command) |
| `the input device is not a TTY` | Windows-এর "Git Bash"-এ চালিয়েছেন। PowerShell-এ চালান |
| browser-এ `This site can't be reached` | terminal-এ command-টা এখনো চলছে কি না দেখুন। বন্ধ হয়ে গেলে আবার চালিয়ে **নতুন** link খুলুন (প্রতিবার link বদলায়) |
| `invalid_client` | Client ID বা secret ভুল paste হয়েছে। আবার চালিয়ে ঠিকঠাক paste করুন |
| `access_denied` | Google-এ **Allow** চাপা হয়নি, বা ভুল account বেছেছেন। আবার চালান |

মাঝপথে থামাতে `Ctrl+C`। তাতে অর্ধেক বানানো কোনো ফাইল থাকে না।

## ধাপ ৩: চাবি server-এ পাঠানো

যতগুলো server-এ gdrive-bridge আছে, **প্রতিটার জন্য** নিচের দুটো কাজ করুন।

**ক) নিজের কম্পিউটার থেকে server-এ পাঠানো.** একই terminal-এ, একই folder থেকে:

```sh
scp -P <ssh-port> rclone.conf <user>@<server-ip>:/tmp/rclone.conf
```

password চাইলে দিন। ✅ শেষে `rclone.conf 100%` দেখাবে।

**খ) server-এ ঢুকে চাবি জায়গামতো রাখা আর পরীক্ষা করা:**

```sh
ssh -p <ssh-port> <user>@<server-ip>
```

তারপর server-এ:

```sh
cd /opt/gdrive-bridge
sudo install -d -m 700 rclone
sudo cp -p rclone/rclone.conf rclone/rclone.conf.old
sudo install -m 600 /tmp/rclone.conf rclone/rclone.conf
rm /tmp/rclone.conf
docker compose run --rm --no-deps uploader lsd gdrive:
```

দ্বিতীয় লাইনটা পুরোনো চাবির একটা কপি রাখে। এই server-এ প্রথমবার হলে সেখানে `No such file or directory`
দেখাবে, সেটা ঠিক আছে।

✅ শেষ command কোনো `ERROR` ছাড়া শেষ হলে চাবি কাজ করছে (folder-এর তালিকা আসতে পারে, নাও পারে)।
❌ `ERROR` এলে পুরোনো চাবি ফিরিয়ে আনুন, তারপর ধাপ ২ আবার করুন:

```sh
sudo cp -p rclone/rclone.conf.old rclone/rclone.conf
```

ঠিক থাকলে uploader-কে নতুন চাবি দিয়ে চালু করুন আর পুরোনো চাবির কপি মুছুন:

```sh
docker compose restart uploader
sudo rm -f rclone/rclone.conf.old
sh scripts/status.sh
```

✅ এক মিনিটের মধ্যে `status: ok`। Discord চালু থাকলে ✅ `backup ok` মেসেজও আসবে।

## ধাপ ৪: নিজের কম্পিউটার থেকে চাবি মোছা

সব server-এ পাঠানো হয়ে গেলে নিজের কম্পিউটারের কপিটা মুছে দিন। এটা Drive-এর চাবি, পড়ে থাকা ঠিক না।
দরকার হলে ধাপ ২ আবার করে যেকোনো সময় নতুন চাবি বানানো যায়।

Windows (PowerShell):

```powershell
Remove-Item $HOME\gdrive-token\rclone.conf
```

Mac / Linux:

```sh
rm ~/gdrive-token/rclone.conf
```

---

## এরপর

- প্রথমবার করছেন? → [03 - কোন ফাইল আর folder-এর ব্যাকআপ হবে, তা যোগ করা](03-add-paths.md)
- নতুন server যোগ করছেন? → [06-এর ধাপ ২](06-new-server.md#ধাপ-২-প্রোগ্রাম-বসানো)

<details>
<summary><b>ভেতরে কী হয় (technical)</b></summary>

- `token` command image-এর `/app/get-token.sh` চালায়। সেটা `rclone config create gdrive drive
  scope drive.file config_change_team_drive false [client_id .. client_secret ..]` চালায়। ফাইল লেখা হয়
  mount করা folder-এ (`/config/rclone/rclone.conf`), mode 600।
- rclone-এর login পাতা container-এর ভেতরে শুধু `127.0.0.1:53682`-এ শোনে, তাই সাধারণ `-p` দিয়ে সেখানে
  পৌঁছানো যায় না। container-এর ভেতরে busybox `nc` একটা ছোট forwarder চালায়
  (`0.0.0.0:53683 → 127.0.0.1:53682`), আর `-p 127.0.0.1:53682:53683` সেটাকে কম্পিউটারের
  `127.0.0.1:53682`-এ আনে। Google login শেষে browser-কে ঠিক এই ঠিকানাতেই ফেরত পাঠায়।
- token কখনো screen-এ দেখানো হয় না: rclone-এর output ফেলে দেওয়া হয়, শুধু link-এর notice দেখায়।
- login শেষ না হলে (ভুল, `Ctrl+C`) rclone-এর অর্ধেক লেখা `rclone.conf` মুছে দেওয়া হয়।
- একই Client ID দিয়ে বারবার login করলে প্রতিবার নতুন token হয়। পুরোনো token-ও চলতে থাকে, যতক্ষণ না
  Google account-এ app-এর অনুমতি সরানো হয়।
</details>
