# gdrive-bridge documentation

দুই ধরনের ডকুমেন্ট আছে:

- **[guide/](guide/00-shuru.md)**: সহজ ভাষায়, ধাপে ধাপে। programmer না হলেও পড়ে কাজ করা যায়।
  **নতুন হলে এখান থেকে শুরু করুন।**
- **রেফারেন্স (01-07)**: প্রতিটা setting আর ভেতরের কাজের বিস্তারিত, technical মানুষের জন্য।

## কোনটার পর কোনটা করবেন

| ধাপ | কোথায় | কাজ | গাইড |
|-----|-------|-----|------|
| **০** | | আগে পড়ুন: এটা কী, পুরো কাজ এক নজরে, শব্দের মানে, command কীভাবে চালাবেন, তথ্যের খাতা | [guide/00-shuru](guide/00-shuru.md) |
| **১** | browser, **একবারই** | Google-এ নিজের Client ID বানানো | [guide/01-google-client-id](guide/01-google-client-id.md) |
| **২** | নিজের কম্পিউটার, **একবারই** | Docker দিয়ে Google login করে Drive-এর চাবি (`rclone.conf`) বানানো | [guide/02-token-on-your-computer](guide/02-token-on-your-computer.md) |
| **৩** | প্রতিটা server | server-এ বসানো আর চালু করা: চাবি পাঠানো, server-এর নাম দেওয়া | [guide/03-server-setup](guide/03-server-setup.md) |
| **৪** | প্রতিটা server | কোন ফাইল আর folder-এর ব্যাকআপ হবে, তার তালিকা (`path` লাইন) | [guide/04-add-paths](guide/04-add-paths.md) |
| **৫** | নিয়মিত | ব্যাকআপ ঠিক আছে কি না দেখা, আর Discord-এ খবর পাওয়া | [guide/05-check-backup](guide/05-check-backup.md) |
| **৬** | দরকার হলে | অন্য app থেকে ফাইল পাঠানো (outbox) | [guide/06-other-app](guide/06-other-app.md) |
| **৭** | দরকার হলে | নতুন server যোগ করা (একই চাবি) | [guide/07-new-server](guide/07-new-server.md) |
| **৮** | দরকার হলে | সমস্যা হলে কী করবেন, চাবি বাতিল হলে নতুন চাবি | [guide/08-problems](guide/08-problems.md) |
| **৯** | দরকার হলে | Drive থেকে ফাইল ফেরত আনা | [guide/09-restore](guide/09-restore.md) |

## রেফারেন্স

| # | ডকুমেন্ট | কার জন্য | কী আছে |
|---|----------|----------|--------|
| ১ | [01-configuration.md](01-configuration.md) | server চালান যিনি | `.env`-এর প্রতিটা variable, `jobs.conf`-এর নিয়ম (`path`, `move`, `copy`), compose service, volume, image command |
| ২ | [02-other-projects.md](02-other-projects.md) | অন্য compose project-এর developer | outbox-এ কীভাবে লিখবেন, permission, mount, উদাহরণ, সাধারণ ভুল |
| ৩ | [03-operations.md](03-operations.md) | server চালান যিনি | রোজকার command, নিয়মিত check, upgrade, সমস্যা, `rclone.conf` আর নিরাপত্তা, server সরানো |
| ৪ | [04-integration.md](04-integration.md) | ERP developer | webhook আর `last_run.json`-এর JSON format |
| ৫ | [05-disaster-recovery.md](05-disaster-recovery.md) | server চালান যিনি | Drive থেকে ফাইল, folder, পুরো server ফেরত আনা (command সহ) |
| ৬ | [06-internals.md](06-internals.md) | code পড়বেন যিনি | প্রতিটা run-এ কী হয়, lock, retention, `path` job, state, healthcheck, release |
| ৭ | [07-development.md](07-development.md) | code বদলাবেন যিনি | repo-র গঠন, নিয়ম, test, release |

নাম মনে রাখার সুবিধা: repo `shishirRsiam/gdrive-bridge`, image
`ghcr.io/shishirrsiam/gdrive-bridge:<version>`, server-এ সব কিছু থাকে `/opt/gdrive-bridge`-এ
(Google-এর চাবি `/opt/gdrive-bridge/rclone/rclone.conf`-এ)।
