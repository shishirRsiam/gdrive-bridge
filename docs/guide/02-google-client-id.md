# ২. Google-এর নিজস্ব চাবি (Client ID) বানানো

**কেন:** এখন gdrive-bridge একটা "সবার জন্য খোলা" চাবি দিয়ে Google Drive-এ ঢোকে, যেটা সারা দুনিয়ার
হাজার হাজার মানুষ একসাথে ব্যবহার করে। তাই Google মাঝে মাঝে "এখন অনেক বেশি অনুরোধ, পরে আসুন"
বলে আটকে দেয়। নিজের চাবি থাকলে এই সমস্যা হয় না।

**কখন:** **আসল ব্যাকআপ শুরুর আগেই।** নতুন চাবি পুরোনো চাবি দিয়ে রাখা ফাইল দেখতে পায় না।
তাই এখন, যখন Drive-এ প্রায় কিছুই নেই, তখনই বদলানো সবচেয়ে নিরাপদ।

**সময়:** ২০-৩০ মিনিট, একবারই। **লাগবে:** যে Google account-এর Drive-এ ব্যাকআপ যাবে, সেটা
দিয়ে browser-এ login, আর server-এ SSH ([০](00-shuru.md#১-server-এ-ঢোকা))।

> আগে [01 - প্রথম server-এ বসানো](01-server-setup.md) শেষ করে আসুন, কারণ এখানকার কয়েকটা ধাপ
> server-এ বসানো gdrive-bridge দিয়ে চলে। এই কাজটা শুধু প্রথম server-এ একবার করতে হয়।
> অন্য server পরে এখান থেকেই চাবির ফাইল কপি করে নেবে।

---

## ক. পুরোনো test ফাইল মুছে ফেলা (আগে এটা)

শুরুতে পরীক্ষার জন্য একটা `test.txt` Drive-এ পাঠানো হয়েছিল। নতুন চাবি এলে সেটা আর দেখা যাবে না,
মোছাও যাবে না। তাই আগেই মুছে দিন। server-এ:

```sh
cd /opt/gdrive-bridge
sh scripts/cleanup-test-file.sh
```

✅ দেখবেন: `ok deleted gdrive:pg-backups/test.txt` অথবা `does not exist, nothing to do`। দুটোই ঠিক আছে।

---

## খ. Google Cloud-এ project বানানো (browser-এ)

1. যান: <https://console.cloud.google.com/>। Drive-এর account দিয়ে login করুন।
   প্রথমবার শর্ত (Terms) মেনে নিতে বললে টিক দিয়ে **Agree** দিন।
2. ওপরে বাঁ দিকে project-এর নামের জায়গায় ক্লিক করুন → **New Project**।
3. **Project name:** `gdrive-bridge` → **Create**। কয়েক সেকেন্ড অপেক্ষা করুন।
4. ওপরে নিশ্চিত হোন যে `gdrive-bridge` project-টা বেছে নেওয়া আছে।

## গ. Google Drive চালু করা

1. ওপরের search বাক্সে লিখুন `Google Drive API` → ফলাফলে **Google Drive API**-তে ক্লিক করুন।
2. নীল **Enable** বোতামে ক্লিক করুন।

## ঘ. "অনুমতির পাতা" বানানো (OAuth consent screen)

1. search বাক্সে লিখুন `OAuth consent screen`, অথবা বাঁ দিকের menu থেকে **Google Auth Platform**-এ যান।
2. **Get started** (বা **Configure**) চাপুন:
   - **App name:** `gdrive-bridge`
   - **User support email:** আপনার email
   - **Audience:** **External**
   - **Contact email:** আপনার email
   - শর্তে টিক দিয়ে **Create**
3. বাঁ দিকে **Data Access** → **Add or remove scopes** → তালিকায় খুঁজুন
   `.../auth/drive.file` (নামের পাশে লেখা থাকে "See, edit, create, and delete only the specific Google Drive
   files you use with this app") → টিক দিন → **Update** → নিচে **Save**।
4. বাঁ দিকে **Audience** → **Publish app** → **Confirm**। Status হবে **In production**।

   ⚠️ এটা খুব জরুরি। "Testing" অবস্থায় থাকলে প্রতি ৭ দিনে চাবি নষ্ট হয়ে যায়, আর ব্যাকআপ বন্ধ হয়ে যায়।
   `drive.file` সাধারণ অনুমতি, তাই publish করতে Google-এর কোনো যাচাই লাগে না।

## ঙ. চাবি বানানো (Client ID আর Secret)

1. বাঁ দিকে **Clients** (বা **Credentials**) → **Create client** (বা **Create credentials → OAuth client ID**)।
2. **Application type:** **Desktop app**। **Name:** `gdrive-bridge` → **Create**।
3. একটা জানালায় **Client ID** আর **Client secret** দেখাবে। দুটোই copy করে একটা নিরাপদ note-এ রাখুন।
   (পরে **Download JSON**-ও করে রাখতে পারেন।)

   🔒 এগুলো কাউকে দেবেন না, কোথাও paste করবেন না, শুধু নিচের ধাপে server-এ দেবেন।

---

## চ. server-কে নতুন চাবি দেওয়া

> 💡 **সহজ উপায়:** server-এ login না করে নিজের কম্পিউটারে Docker দিয়ে এক command-এ করা যায়, সুড়ঙ্গ
> বা দুটো জানালা লাগে না: [09 - নিজের কম্পিউটারে চাবি বানানো](09-token-on-your-computer.md)। সেটা করলে
> এই চ অংশ বাদ দিয়ে ছ-তে চলে আসুন।

এই অংশে **দুটো terminal জানালা** লাগবে। দুটোই আপনার নিজের কম্পিউটারে খুলবেন।

**জানালা ১: একটা "সুড়ঙ্গ" খোলা।** Google login শেষে browser server-এর সাথে কথা বলে, এই সুড়ঙ্গ দিয়ে।

```sh
ssh -p <ssh-port> -L 53682:127.0.0.1:53682 <user>@<server-ip>
```

ঢুকে গেলে এই জানালাটা **খোলা রেখে দিন**, এখানে আর কিছু করবেন না।

**জানালা ২: আরেকটা terminal খুলে আবার server-এ ঢুকুন** (সাধারণ `ssh -p <ssh-port> <user>@<server-ip>`), তারপর:

```sh
cd /opt/gdrive-bridge
docker compose --profile setup run --rm config
```

এখন কয়েকটা প্রশ্ন আসবে। প্রতিটার উত্তর:

| স্ক্রিনে যা দেখবেন (মোটামুটি) | আপনি লিখবেন |
|------------------------------|-------------|
| `e) Edit existing remote ... e/n/d/r/c/s/q>` | `e` → Enter |
| `Choose a number from below, or type in an existing value` (তালিকায় `gdrive`) | `gdrive` → Enter |
| `client_id` চাইছে | Client ID paste → Enter |
| `client_secret` চাইছে | Client secret paste → Enter |
| `scope` চাইছে (`drive.file` আছে) | কিছু না লিখে শুধু Enter (আগেরটাই থাকবে) |
| `service_account_file` | শুধু Enter |
| `Edit advanced config?` | `n` → Enter |
| `Already have a token - refresh?` | `y` → Enter |
| `Use web browser to automatically authenticate rclone with remote?` | `y` → Enter |
| একটা লিংক দেখাবে: `http://127.0.0.1:53682/auth?state=...` | লিংকটা copy করে **নিজের কম্পিউটারের browser-এ** খুলুন। Google account বেছে নিন। "Google hasn't verified this app" এলে **Advanced → Go to gdrive-bridge** → **Continue / Allow**। browser-এ `Success!` দেখাবে |
| `Configure this as a Shared Drive (Team Drive)?` | `n` → Enter |
| `Keep this "gdrive" remote?` | `y` → Enter |
| আবার প্রথম menu (`e/n/d/r/c/s/q>`) | `q` → Enter |

**নিয়ম:** কোনো প্রশ্ন ওপরের তালিকায় না থাকলে, বা বুঝতে না পারলে, কিছু না লিখে শুধু Enter দিন।
তাতে আগের মানই থেকে যায়।

শেষ হলে **জানালা ১** বন্ধ করতে পারেন (`exit`)।

## ছ. পরীক্ষা

জানালা ২-এ:

```sh
docker compose run --rm --no-deps uploader lsd gdrive:
```

✅ ঠিক হলে: কোনো লাল লেখা বা `ERROR` ছাড়াই শেষ হয় (folder-এর তালিকা আসতে পারে, নাও পারে)।
❌ `ERROR` বা `invalid_client` এলে: চ ধাপটা আবার করুন, Client ID আর Secret ঠিকঠাক paste হয়েছে কি না দেখে।

তারপর uploader আবার চালু করুন, যাতে নতুন চাবি নেয়:

```sh
docker compose restart uploader
```

## এরপর

- পরের ধাপ → [03 - কোন ফাইল আর folder-এর ব্যাকআপ হবে, তা যোগ করা](03-add-paths.md)
