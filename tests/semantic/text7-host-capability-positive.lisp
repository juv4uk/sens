; SENS witness: the installed Text7 filesystem capability is reachable,
; and its returned text exactly matches the deterministic file payload.
; lib/utf8.lisp and lib/fs.lisp are loaded as REPL prerequisites before this.
(текст-рівний?
  (читати-файл "tests/fixtures/text7-host-capability.txt")
  "сенс-мова")
