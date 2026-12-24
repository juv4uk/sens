# Rattle: зовнішній компілятор

Це чужий твір: Rattle, Copyright 2026 Anthropic PBC, під Apache License 2.0
([LICENSE](LICENSE), [NOTICE](NOTICE), [NOTICE.rattle](NOTICE.rattle), [NOTICE.antt.md](NOTICE.antt.md)).
ВОЛЬНОСТІ кореневого `LICENSE` на нього не поширюються.

- Походження коду: https://github.com/anthropics/rattle.
- **Цей артефакт зібрав AHAPXICT** власним конвеєром у форку https://github.com/juv4uk/rattle: поетапний запуск bootstrap (`.github/scripts/bootstrap_half.py`) і робочий процес на GitHub-hosted runners (`.github/workflows/rattle-bootstrap.yml`), коміти `eac89a80d3`, `1daadff6cd`, `c735baaf80`. Стадії 4 і 5 збігаються побайтово. Конвеєр і зібраний артефакт — його робота; код компілятора лишається під Apache 2.0 свого правовласника.
- Ревізія: `c735baaf8030a3118e87fad207e5935c9be24013`.
- Збірка: https://github.com/juv4uk/rattle/actions/runs/51244830539 ([BUILD-INFO.txt](BUILD-INFO.txt)).
- Ціль: `x86_64-unknown-linux-musl` (Linux; на Windows запускається через WSL).
- Сам компілятор формально не верифікований; upstream позначає його як research preview без аудиту безпеки.

Двійковий файл `rattle` лежить тут лише локально. Щоб отримати його знову (артефакт живе 30 днів):

```sh
gh run download 51244830539 -R juv4uk/rattle -n rattle-c735baaf8030a3118e87fad207e5935c9be24013 -D .
sha256sum -c SHA256SUMS
```

Компілятор SENS цей файл поки що не викликає.
