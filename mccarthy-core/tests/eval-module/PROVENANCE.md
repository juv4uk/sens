# Походження перевірки окремого обчислювача

Це дві початкові траси, з яких починався `mccarthy-eval.s`:
- `(CONS (QUOTE A) (QUOTE B))` → `(A . B)`;
- `((LAMBDA (X) (CONS X X)) (QUOTE A))` → `(A . A)`.

Тепер вони подаються як звичайний вихідний текст до зібраного ядра.
Ядро й `mccarthy-eval.s` збираються окремими об'єктами та компонуються
разом; окремий файл з обчислювачем не має власного `main`, купи,
читача чи друкаря. Первинні формули й розбір трас наведено в
`../../docs/correspondence/mccarthy-1960-eval-apply-primary-source-2026-08-28.md`
і `../../docs/correspondence/mccarthy-1960-eval-apply-walkthrough-2026-08-28.md`.
