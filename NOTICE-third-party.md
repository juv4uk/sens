# Чужі твори в SENS

Тут названо чужу працю, що лежить у цьому сховищі: хто її створив, звідки взято й на яких умовах. Вона лишається за своїми авторами. Усе інше — авторська робота AHAPXICT під [ВОЛЬНОСТЯМИ](LICENSE).

*Third-party works kept in this repository, with their authors, sources and terms. Everything else is the original work of AHAPXICT.*

## Бібліотеки Rust у `vendor/`

У `vendor/` лежать 122 бібліотеки. Умови кожної названо в її `Cargo.toml`, а тексти лежать у її ж теці.

| Умови | Бібліотек |
|---|---:|
| MIT або Apache-2.0, на вибір | 83 |
| MIT | 27 |
| Unlicense або MIT | 4 |
| Apache-2.0 з винятком LLVM, Apache-2.0 або MIT | 2 |
| BSL-1.0 | 2 |
| Apache-2.0 або BSL-1.0 | 1 |
| Apache-2.0 | 1 |
| Zlib | 1 |
| (MIT або Apache-2.0) та Unicode-3.0 | 1 |

У `vendor/clipboard-win` текст умов автор не вклав: це [Boost Software License 1.0](https://www.boost.org/LICENSE_1_0.txt).

## Описи команд процесора Intel XED

- **Де:** [`lib/machine/xed/vendor`](lib/machine/xed/vendor); похідне від них — у [`lib/machine/xed/generated`](lib/machine/xed/generated).
- **Джерело:** <https://github.com/intelxed/xed>, коміт `0bcb6237345c5066726dcc08b3d87928df3b5b26` ([запис](lib/machine/xed/provenance.lisp)).
- **Права:** Copyright (c) 2026 Intel Corporation. **Умови:** [Apache-2.0](http://www.apache.org/licenses/LICENSE-2.0), рядки прав збережено у файлах.

## Приклади CLIPS у `data/`

| Тека | Автор | Умови |
|---|---|---|
| [`ariosolzq-expert-system`](data/ariosolzq-expert-system) | Ziqi Lin, 2024 | [MIT](data/ariosolzq-expert-system/LICENSE) |
| [`wcyn-horticulture`](data/wcyn-horticulture) | Cynthia Wasonga, 2016 | [MIT](data/wcyn-horticulture/LICENSE) |
| [`gitonga123-career-advisor`](data/gitonga123-career-advisor) | gitonga123 | Не встановлено; ВОЛЬНОСТІ на це не поширюються |

Джерела: [data/README.md](data/README.md). Залежності перекладача: [compiler/docs/THIRD-PARTY-NOTICES.md](compiler/docs/THIRD-PARTY-NOTICES.md).
