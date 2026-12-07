; Mechanism witness: the SENS-owned читати-файл wrapper reaches its
; installed raw filesystem capability through a physical Text7 call head.
; lib/utf8.lisp and lib/fs.lisp are loaded as REPL prerequisites before this.
;
; A successful read returns a text atom. A rejected or malformed read does not.
(нехай
  ((результат
     (читати-файл "lib/fs.lisp")))
  (атом? результат))
