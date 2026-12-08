# S-PR-00 — Concurrency / Send-Sync-like model absent

**Статус:** NOT_VERIFIED

Немає ратифікованої багатопотокової моделі SENS (аналог Send/Sync).
Тести «data race on shared structure» **неможливі чесно**: будь-який PASS/FAIL
був би вигадкою або тестом host threads, не мови.

Не додавати паралельні fixtures до появи окремої concurrency authority.
