;; S-GC-01 (+)
;; Мета: reachable pair graph; semantic read car/cdr.
;; Повний stress-GC (forced collect) залежить від substrate API — якщо
;; forced collect недоступний, цей файл лишається semantic smoke, не GC witness.
;; Вердикт: NOT_VERIFIED до exact-SHA прогону.

(перше (сполучити так (сполучити ні так)))
