; Mechanism witness: the SENS-owned читати-файл wrapper reaches its
; installed raw filesystem capability through a physical Text7 call head.
; lib/utf8.lisp and lib/fs.lisp are loaded as REPL prerequisites before this.
;
; A successful read returns a non-empty SENS text value, not a Lisp atom.
; An invalid/rejected decode is not a non-empty string and fails closed.
(нехай
  ((результат
     (читати-файл "lib/fs.lisp")))
  (хибне? (рядок-порожній? результат)))
