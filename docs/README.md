# gdrive-bridge documentation

মূল [README](../README.md)-তে আছে সংক্ষিপ্ত পরিচয় আর setup-এর ধাপ। এই folder-এ প্রতিটা বিষয়ের
বিস্তারিত। ফাইলের নম্বর সেই ক্রমে দেওয়া, যে ক্রমে সাধারণত দরকার পড়ে।

## কোনটার পর কোনটা করবেন

প্রথম server (server1) থেকে শুরু করে, এই ক্রমে:

| ধাপ | কাজ | কোথায় দেখবেন |
|-----|-----|---------------|
| **১** | পুরোনো client দিয়েই test ফাইল মুছুন, তারপর নিজের Google Client ID বানিয়ে `rclone.conf` update করুন। **আসল ব্যাকআপ জমার আগেই** করবেন, পরে বদলালে পুরোনো ব্যাকআপ দেখা যাবে না | [README §৪](../README.md#৪-আগে-নিজের-google-client-id-আসল-ব্যাকআপের-আগে) |
| **২** | ghcr package public করুন, অথবা server-এ `docker login ghcr.io` | [README §৩](../README.md#৩-নতুন-version-বের-করা-release) |
| **৩** | server-এ install: `export` → `install.sh --host-label server1` → `.env` দেখা → চালু করা | [README §৫](../README.md#৫-প্রথম-server-এ-setup) + [01-configuration](01-configuration.md) |
| **৪** | Odoo project-এর compose-এ Postgres dump (`pg-backup`) যোগ | [02-other-projects §২](02-other-projects.md#২-postgres-database-ব্যাকআপ) |
| **৫** | একই compose-এ Odoo filestore sidecar যোগ | [02-other-projects §৩](02-other-projects.md#৩-odoo-filestore-ব্যাকআপ) |
| **৬** | পরের দিন দেখুন dump আর filestore Drive-এ গেছে কি না, আর একবার `restore-test.sh --into-db --cleanup` চালান | [03-operations §২](03-operations.md#২-নিয়মিত-check) |
| **৭** | অন্য কোনো project থেকে ফাইল পাঠাতে হলে তার compose-এ outbox যোগ | [02-other-projects §১](02-other-projects.md#১-outbox-ফাইল-drive-এ-পাঠানো) |
| **৮** | (ঐচ্ছিক) ERP-তে ব্যাকআপের খবর পেতে webhook চালু | [04-integration](04-integration.md) |
| **৯** | একবার পুরো restore-এর অনুশীলন (test server-এ) | [05-disaster-recovery](05-disaster-recovery.md) |
| **১০** | আরো server থাকলে: `rclone.conf` কপি, তারপর ধাপ ৩-৭ নতুন `HOST_LABEL` দিয়ে | [README §৬](../README.md#৬-নতুন-server-যোগ-করা) |

এরপর নিয়মিত: প্রতি সপ্তাহে `sh scripts/status.sh`, প্রতি মাসে restore-test, নতুন version এলে
`sh scripts/update.sh vX.Y` ([03-operations](03-operations.md))। সমস্যা হলে:
[03-operations §৫](03-operations.md#৫-সমস্যা-হলে)।

## সব ডকুমেন্ট

| # | ডকুমেন্ট | কার জন্য | কী আছে |
|---|----------|----------|--------|
| ১ | [01-configuration.md](01-configuration.md) | server চালান যিনি | `.env`-এর প্রতিটা variable, `jobs.conf`-এর নিয়ম, compose service, volume আর path |
| ২ | [02-other-projects.md](02-other-projects.md) | অন্য compose project যিনি চালান | নিজের project থেকে Drive-এ ফাইল পাঠাতে compose-এ কী যোগ করবেন: outbox, Postgres dump, Odoo filestore, mount, পুরো উদাহরণ, সাধারণ ভুল |
| ৩ | [03-operations.md](03-operations.md) | server চালান যিনি | রোজকার কাজ, নিয়মিত check, নতুন project / job যোগ, upgrade, সমস্যা হলে কী করবেন, server সরানো |
| ৪ | [04-integration.md](04-integration.md) | ERP (Odoo / Gemten ERP / GIED) developer | webhook আর `last_run.json`-এর JSON format, field-এর মানে, endpoint কেমন হওয়া উচিত |
| ৫ | [05-disaster-recovery.md](05-disaster-recovery.md) | server চালান যিনি | server হারালে Drive থেকে Odoo DB আর filestore পুরোটা ফিরিয়ে আনা |
| ৬ | [06-internals.md](06-internals.md) | code পড়বেন / বদলাবেন যিনি | uploader-এর প্রতিটা run-এ কী হয়, lock, retention, state ফাইল, healthcheck, image আর release-এর প্রবাহ |
| ৭ | [07-development.md](07-development.md) | code বদলাবেন যিনি | repo-র গঠন, নিয়ম, test কীভাবে কাজ করে, release |

৬ আর ৭ শুধু code বদলানোর সময় লাগবে। server চালাতে ১-৫ যথেষ্ট।

নাম মনে রাখার সুবিধা: repo `shishirRsiam/gdrive-bridge`, image
`ghcr.io/shishirrsiam/gdrive-bridge:<version>`, server-এ folder `/opt/gdrive-bridge`।
তিন জায়গাতেই নাম একই।
