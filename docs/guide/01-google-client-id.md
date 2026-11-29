# ১. Google-এ নিজের Client ID বানানো (একবারই, browser-এ)

**কী হবে:** Google-এর কাছ থেকে আপনার নিজের একটা "পরিচয়পত্র" নেওয়া হবে: একটা **Client ID** আর একটা
**Client secret**। পরের ধাপে এই দুটো দিয়ে Drive-এর চাবি বানানো হবে।

**কেন নিজের:** এটা ছাড়াও চলে, তখন rclone-এর "সবার জন্য খোলা" পরিচয়পত্র ব্যবহার হয়। সেটা সারা দুনিয়ার
হাজার হাজার মানুষ একসাথে ব্যবহার করে, তাই Google প্রায়ই "এখন অনেক বেশি অনুরোধ, পরে আসুন" বলে থামিয়ে দেয়।
তখন ব্যাকআপ ধীর হয়, কখনো fail করে। নিজের থাকলে এই সমস্যা হয় না।

**কখন:** **সবার আগে, একবারই।** সব server একই Client ID ব্যবহার করবে। পরে বদলালে Drive-এর পুরোনো
ব্যাকআপ gdrive-bridge আর দেখতে পায় না, তাই শুরুতেই করে নিন।

**সময়:** ২০ মিনিট। **লাগবে:** শুধু browser, আর **যে Google account-এর Drive-এ ব্যাকআপ যাবে** সেটার
login। server লাগবে না।

---

## ক. Google Cloud-এ project বানানো

1. যান: <https://console.cloud.google.com/>। Drive-এর account দিয়ে login করুন।
   প্রথমবার শর্ত (Terms) মেনে নিতে বললে টিক দিয়ে **Agree** দিন।
2. ওপরে বাঁ দিকে project-এর নামের জায়গায় ক্লিক করুন → **New Project**।
3. **Project name:** `gdrive-bridge` → **Create**। কয়েক সেকেন্ড অপেক্ষা করুন।
4. ওপরে নিশ্চিত হোন যে `gdrive-bridge` project-টা বেছে নেওয়া আছে।

## খ. Google Drive চালু করা

1. ওপরের search বাক্সে লিখুন `Google Drive API` → ফলাফলে **Google Drive API**-তে ক্লিক করুন।
2. নীল **Enable** বোতামে ক্লিক করুন।

## গ. "অনুমতির পাতা" বানানো (OAuth consent screen)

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

## ঘ. Client ID আর Client secret নেওয়া

1. বাঁ দিকে **Clients** (বা **Credentials**) → **Create client** (বা **Create credentials → OAuth client ID**)।
2. **Application type:** **Desktop app**। **Name:** `gdrive-bridge` → **Create**।
3. একটা জানালায় **Client ID** আর **Client secret** দেখাবে। দুটোই copy করে একটা নিরাপদ note-এ রাখুন
   (password manager হলে সবচেয়ে ভালো)। চাইলে **Download JSON**-ও করে রাখতে পারেন।

   - Client ID দেখতে এমন: `123456789012-abc...xyz.apps.googleusercontent.com`
   - Client secret দেখতে এমন: `GOCSPX-...`

   🔒 এগুলো কাউকে দেবেন না, chat বা email-এ paste করবেন না। শুধু পরের ধাপে terminal-এ দেবেন।

✅ হয়ে গেল। এই পাতার কাজ আর কখনো করতে হবে না। নতুন server এলেও না।

---

## এরপর

→ [02 - নিজের কম্পিউটারে Drive-এর চাবি বানানো](02-token-on-your-computer.md) (একবারই, ১০ মিনিট)
