; Mechanism witness: a canonical Text7 source head may reach a host
; capability only when no exact domain identity owns the spelling and the
; capability registry has an installed handler. Session policy is still
; enforced by the common capability dispatcher.
;
; The native trusted REPL installs читати-сирий-текст-файла. Reading this
; source fixture returns (decoded text); the first cell must be an atom.
(нехай
  ((результат
     (читати-сирий-текст-файла "lib/fs.lisp")))
  (атом? (перше результат)))
