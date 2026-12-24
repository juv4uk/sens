# REA → Windows FFI bindings для SENS

Ця директорія містить контракт дослідження та формат handoff від REA до SENS.
Вона **не стверджує**, що довільний декомпільований псевдокод уже має коректну ABI-сигнатуру.

## Локальне дослідження

Використовувати офіційний REA: `morluto/rea`, сайт `reverseengineeranything.co`
або пакет `rea-agents`. Поточний офіційний quick start:

```sh
npx rea-agents setup
```

Після setup потрібно перезапустити agent, обрати підтримуваний provider і перевірити
його готовність. Для native PE decompilation потрібен сумісний Hopper, Ghidra або IDA
provider; наявність MCP сама собою не означає, що декомпілятор встановлений або
ліцензований.

## Процедура

1. Зафіксувати **точний PE артефакт**: шлях, SHA-256, версію файла, архітектуру,
   Windows build і джерело отримання. Не аналізувати драйвери, які не дозволено
   досліджувати.
2. Через REA дослідити exports/imports, символи, псевдокод, асемблер, xrefs/callers,
   структури та шляхи обробки помилок. Для undocumented IOCTL додатково зафіксувати
   IOCTL-код, буфери input/output, розміри, alignment, версію драйвера та умови
   доступу. Один знайдений call-site не доводить повну сигнатуру.
3. Кожне поле підкріпити locator-ом: export/symbol, RVA/offset, decompiler listing,
   SDK header, Microsoft documentation або незалежний runtime probe. Якщо точного
   layout/ABI немає — поле лишається `NOT_VERIFIED`.
4. Заповнити маніфест за `binding-manifest.schema.json`. Для status `VERIFIED`
   необхідні evidence для ABI, параметрів, структур/ownership (коли застосовно),
   позитивний та негативний тест і незалежна перевірка на цільовій архітектурі.
5. Лише після перевірки можна запускати майбутній binding generator. Генератор не
   повинен виводити executable binding з маніфесту `NOT_VERIFIED`.

## Межа REA та SDK

Публічні Win32 API насамперед звіряються з Windows SDK/WDK headers та офіційною
Microsoft документацією. REA дає додаткові спостереження для закритих vendor DLL,
драйверів і невідомих протоколів; він не заміняє header, ліцензію чи незалежний
ABI-тест. Декомпіляція не доводить, що caller має право виконувати IOCTL або що
операція безпечна.

## Поточний статус

- `GetActiveProcessorCount` і `GetActiveProcessorGroupCount` — документовані
  Win32 API, заяви про undocumented REA reconstruction немає.
- Жоден сторонній драйвер/DLL у цьому коміті не досліджувався.
- REA evidence manifest/schema підготовлені; фактичний REA report для конкретного
  vendor artifact: `NOT_VERIFIED`.
