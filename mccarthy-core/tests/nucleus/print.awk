# Друк ядра -> друк sens.
# Ядро показує знак назви його сімома бітами: `аб` у нього `(1100110 0101100)`.
# sens друкує список знаків одним словом. Значення те саме, тож перед
# порівнянням відповідь ядра переписується на знаки (таблиця Д7 з
# sens-exact-domain-export-v1.tsv, стовпець surface_uk).
#   awk -f print.awk таблиця.tsv відповідь
NR == FNR {
    split($0, f, "\t")
    if (f[1] == "D7" && f[4] != "") glyph[f[2]] = f[4]
    next
}
{
    gsub(/\(/, " ( ")
    gsub(/\)/, " ) ")
    depth = 0
    count[0] = 0
    for (i = 1; i <= NF; i++) {
        t = $i
        if (t == "(") {
            depth++
            count[depth] = 0
            chars[depth] = 1
        } else if (t == ")" && depth > 0) {
            text = ""
            for (k = 1; k <= count[depth]; k++)
                text = text (k > 1 && !chars[depth] ? " " : "") item[depth, k]
            if (!chars[depth] || count[depth] < 2) text = "(" text ")"
            depth--
            item[depth, ++count[depth]] = text
            chars[depth] = 0
        } else if (t in glyph) {
            item[depth, ++count[depth]] = glyph[t]
        } else {
            item[depth, ++count[depth]] = t
            chars[depth] = 0
        }
    }
    line = ""
    for (k = 1; k <= count[0]; k++) line = line (k > 1 ? " " : "") item[0, k]
    print line
}
