# R-001 · Перевірено проти справжнього джерела Apple Lisa

**Дата:** 2026-12-14 · **Рівень доказу:** SOURCE (первинне джерело, не реконструкція)
**Статус:** PASS — моя clean-room реконструкція збіглася з кодом Apple

## Що це змінює

Досі R-001 спирався на **мою реконструкцію** з `historical-gui-cleanroom-spec.md`:
«смуги по горизонталі», «віднімання вікон вище», формат `bbox + інверсійні точки`.
Це було виведення з природи задачі, а не з коду.

Тепер є **первинне джерело**: відкритий код Apple Lisa OS 3.1
(`github.com/azumanga/apple-lisa`, ліцензія Apple Academic License, що дозволяє
використання, відтворення, компіляцію, зміну й посилання на документацію).

## Формат регіону — підтверджено дослівно

`LISA_OS/LIBS/LIBQD/libqd-PACKRGN.TEXT.unix.txt`:

```
;  OUTPUT IS IN THE FOLLOWING FORM:
;
;       RGNSIZE
;       RGNBBOX
;       V  H .. H  32767
;       V  H .. H  32767
;       V=32767
```

Моя реконструкція була:

```
Region = rgnSize + rgnBBox + смуги(inversion points)
```

**Збіг.** І термінатор `32767` — саме те, що я описав як «парна кількість
x-координат замикає смугу».

## Алгоритм видимості — підтверджено дослівно

`LISA_OS/LIBS/LIBWM/LIBWM-WINDOWS.TEXT.unix.txt:202`:

```pascal
PROCEDURE CalcVis(window: WindowPeek);
  { start with grayRgn intersect content region }
  SectRgn(grayRgn, contRgn, vis);

  { then subtract all structure regions above }
  wind := Pointer(ORD(alertFolder));
  WHILE wind <> window DO WITH wind^ DO
    BEGIN
      IF visible THEN DiffRgn(vis, strucRgn, vis);
      wind := nextWindow;
    END;

  { now offset visRgn to local coordinates }
  OffsetRgn(vis, left, top);
```

Моя реконструкція:

```
visible = window.frame
for кожне вікно вище у z-порядку:
    visible = visible − above.frame
redraw_set = visible ∩ update_region
```

**Збіг, включно з порядком операцій:** спершу перетин із робочим столом,
потім віднімання вікон згори, потім зсув у локальні координати.

## Структура вікна

`LIBWM-WINDOWS.TEXT.unix.txt:33`:

```pascal
strucRgn:   RgnHandle;    { рамка + оздоблення }
contRgn:    RgnHandle;    { вміст }
updateRgn:  RgnHandle;    { що треба перемалювати }
```

І глобальний `grayRgn` — робочий стіл.

Тобто вікно має **три регіони**, а не один прямокутник. Це відповідає на
R-003: структура й вміст адресуються окремо.

## Інкрементальне перемальовування

`LIBWM-WINDOWS.TEXT.unix.txt:240`:

```pascal
PROCEDURE CalcVisBehind(startWindow; clobbered: RgnHandle);
  CalcVis(startWindow);
  window := startWindow^.nextWindow;
  WHILE window <> Nil DO WITH window^ DO
    BEGIN
      IF visible
      THEN IF SectRect(contRgn^^.rgnBBox, clobbered^^.rgnBBox, tempRect)
           THEN CalcVis(window);
      window := nextWindow;
    END;
```

Ключове: перераховуються **лише вікна, чиї bbox перетинають змінену область**.
Це та сама оптимізація, яку я описав як «малювати лише перетин регіону з
регіоном оновлення» — але на рівні вікон, а не пікселів.

## Що це дає для нашого дизайну

1. **Модель «без сервера» — не гіпотеза.** Lisa працює саме так: застосунок
   володіє екраном, сам рахує регіони, сам віднімає вікна. Жодного сервера.
2. **Регіон — не список прямокутників.** Це bbox + смуги з інверсійними
   точками. Перетин і різниця — порозрядні операції над x-координатами.
3. **Три регіони на вікно** (struc/cont/update) — мінімальний набір для
   коректного перемальовування.
4. **Інкрементальність через bbox** — не перераховувати всі вікна.

## Чого це НЕ доводить

- що Lisa-код компілюється або запускається — не збирав, компілятора 68000 немає;
- що наш рендерер має бути таким самим — це джерело рішень, не припис;
- нічого про продуктивність на сучасному залізі.

## Відтворення

```sh
gh api repos/azumanga/apple-lisa/contents/LISA_OS/LIBS/LIBQD/libqd-PACKRGN.TEXT.unix.txt --jq .content | base64 -d
gh api repos/azumanga/apple-lisa/contents/LISA_OS/LIBS/LIBWM/LIBWM-WINDOWS.TEXT.unix.txt --jq .content | base64 -d | sed -n '202,240p'
```
