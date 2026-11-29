# ২. নিজের কম্পিউটারে Drive-এর চাবি বানানো (একবারই)

**কী হবে:** আপনার নিজের কম্পিউটারে Google-এ login করে একটা ছোট ফাইল বানানো হবে: **`rclone.conf`**।
এটাই Google Drive-এর **চাবি**। পরের ধাপে এই ফাইলটা server-এ পাঠাবেন। একটা চাবিই সব server-এ চলে।

**কেন নিজের কম্পিউটারে:** login-এর জন্য browser লাগে। server-এ browser নেই, তাই সেখানে করতে হলে দুটো
terminal জানালা আর একটা SSH "সুড়ঙ্গ" লাগে। নিজের কম্পিউটারে browser হাতের কাছেই, তাই এক command-এ হয়ে যায়।

**সময়:** ১০ মিনিট। **লাগবে:**
- আগের ধাপের **Client ID** আর **Client secret** ([01](01-google-client-id.md))
- নিজের কম্পিউটারে **Docker** (নিচে ধাপ ১)
- যে Google account-এর Drive-এ ব্যাকআপ যাবে, তার login (ধাপ ১-এ যেটা দিয়ে Client ID বানিয়েছেন)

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

**ক) একটা খালি folder বানিয়ে তার ভেতরে যাওয়া।** চাবির ফাইল এখানে তৈরি হবে।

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
docker run --rm -it -p 127.0.0.1:53682:53683 -v "${PWD}:/config/rclone" ghcr.io/shishirrsiam/gdrive-bridge:v1.5 token
```

প্রথমবার প্রোগ্রাম নামাতে এক-দুই মিনিট লাগতে পারে। তারপর প্রশ্ন আসবে:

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

paste করতে: PowerShell-এ **ডান ক্লিক**, Mac-এ `Cmd+V`, Linux terminal-এ `Ctrl+Shift+V`।

**কিছু ভুল হলে:**

| লেখা | কী করবেন |
|------|-----------|
| `port is already allocated` বা `address already in use` | আগের কোনো চেষ্টা এখনো চলছে। সেই terminal-এ `Ctrl+C` দিন, বা কম্পিউটার restart করে আবার চেষ্টা করুন |
| `this folder already has an rclone.conf` | এই folder-এ আগে থেকে একটা চাবি আছে। সেটা কাজে লাগবে কি না ভেবে নিন, না লাগলে মুছে আবার চালান ([নিচে](#সব-server-বসানো-শেষে-নিজের-কম্পিউটার-থেকে-চাবি-মোছা) মোছার command) |
| `the input device is not a TTY` | Windows-এর "Git Bash"-এ চালিয়েছেন। PowerShell-এ চালান |
| browser-এ `This site can't be reached` | terminal-এ command-টা এখনো চলছে কি না দেখুন। বন্ধ হয়ে গেলে আবার চালিয়ে **নতুন** link খুলুন (প্রতিবার link বদলায়) |
| `invalid_client` | Client ID বা secret ভুল paste হয়েছে। আবার চালিয়ে ঠিকঠাক paste করুন |
| `access_denied` | Google-এ **Allow** চাপা হয়নি, বা ভুল account বেছেছেন। আবার চালান |

মাঝপথে থামাতে `Ctrl+C`। তাতে অর্ধেক বানানো কোনো ফাইল থাকে না।

## ধাপ ৩: চাবির ফাইলটা রেখে দেওয়া

চাবি এখন আছে এখানে:
- **Windows:** `C:\Users\<আপনার নাম>\gdrive-token\rclone.conf`
- **Mac / Linux:** `~/gdrive-token/rclone.conf`

পরের ধাপে প্রতিটা server-এ বসানোর সময় এই ফাইলটা পাঠাবেন। ততক্ষণ এখানেই থাকুক।

🔒 এই ফাইল দিয়ে যে কেউ আপনার ব্যাকআপ পড়তে আর মুছতে পারে। কাউকে পাঠাবেন না, chat-এ বা email-এ দেবেন না,
GitHub-এ তুলবেন না।

✅ এই পাতার কাজ শেষ।

---

## এরপর

→ [03 - server-এ বসানো](03-server-setup.md) (প্রতিটা server-এ একবার, ১৫ মিনিট)

---

## সব server বসানো শেষে: নিজের কম্পিউটার থেকে চাবি মোছা

সব server-এ বসানো হয়ে গেলে নিজের কম্পিউটারের কপিটা মুছে দিন। পরে নতুন server এলে চাবি নেওয়া যাবে
পুরোনো server থেকে ([07](07-new-server.md)), অথবা এই পাতা আবার করে (একই Client ID দিয়ে) নতুন চাবি বানিয়ে।

Windows (PowerShell):

```powershell
Remove-Item $HOME\gdrive-token\rclone.conf
```

Mac / Linux:

```sh
rm ~/gdrive-token/rclone.conf
```

---

## পরে দরকার হলে: চালু server-এ চাবি বদলানো

কখন লাগে:
- Google চাবি বাতিল করেছে (`invalid_grant`, [08](08-problems.md#google-এর-চাবি-বাতিল-invalid_grant-token-expired-empty-token))
- server আগে rclone-এর "সবার জন্য খোলা" চাবি দিয়ে বসানো হয়েছিল, এখন নিজের Client ID-তে আনতে চান

⚠️ **Client ID বা Google account বদলালে** Drive-এর পুরোনো ব্যাকআপ browser-এ থেকে যায়, কিন্তু
gdrive-bridge সেগুলো আর দেখতে পায় না (`drive.file` নিয়ম)। নতুন ব্যাকআপ নতুন করে শুরু হয়, Drive-এ folder
নিজে থেকে তৈরি হয়। একই Client ID আর একই account দিয়ে আবার login করলে এই সমস্যা নেই।

**ক) পুরোনো test ফাইল মোছা (শুধু "সবার জন্য খোলা" চাবি থেকে বদলালে).** শুরুতে পরীক্ষার জন্য একটা
`test.txt` Drive-এ পাঠানো হয়ে থাকতে পারে। নতুন চাবি সেটা দেখতে পাবে না, মুছতেও পারবে না। তাই আগে server-এ:

```sh
cd /opt/gdrive-bridge
sh scripts/cleanup-test-file.sh
```

✅ `ok deleted gdrive:pg-backups/test.txt` অথবা `does not exist, nothing to do`। দুটোই ঠিক।

**খ) নতুন চাবি বানানো:** এই পাতার ধাপ ২ (নিজের কম্পিউটারে)।

**গ) প্রতিটা server-এ পাঠানো.** নিজের কম্পিউটারের terminal-এ, চাবির folder থেকে:

```sh
scp -P <ssh-port> rclone.conf <user>@<server-ip>:/tmp/rclone.conf
```

তারপর server-এ ঢুকে:

```sh
cd /opt/gdrive-bridge
sudo cp -p rclone/rclone.conf rclone/rclone.conf.old
sudo install -m 600 /tmp/rclone.conf rclone/rclone.conf
rm /tmp/rclone.conf
docker compose run --rm --no-deps uploader lsd gdrive:
```

✅ শেষ command কোনো `ERROR` ছাড়া শেষ হলে চাবি কাজ করছে। তখন:

```sh
docker compose restart uploader
sudo rm -f rclone/rclone.conf.old
sh scripts/status.sh
```

❌ `ERROR` এলে পুরোনো চাবি ফিরিয়ে আনুন, তারপর ধাপ ২ আবার করুন:

```sh
sudo cp -p rclone/rclone.conf.old rclone/rclone.conf
```

---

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
- Client ID ছাড়া (দুটো প্রশ্নেই শুধু Enter) চালালে rclone-এর সবার জন্য খোলা Client ID ব্যবহার হয়।
- একই Client ID দিয়ে বারবার login করলে প্রতিবার নতুন token হয়। পুরোনো token-ও চলতে থাকে, যতক্ষণ না
  Google account-এ app-এর অনুমতি সরানো হয়।
- server-এ সরাসরি login (SSH সুড়ঙ্গ দিয়ে) এখনো করা যায়: `docker compose --profile setup run --rm config`
  ([08](08-problems.md#google-এর-চাবি-বাতিল-invalid_grant-token-expired-empty-token)-এর বিকল্প অংশ)।
</details>
