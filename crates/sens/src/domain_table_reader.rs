//! Context-aware reader for the human-readable domain tables.
//!
//! A `domain-table-1` value is a complete exact-width catalog: it contains
//! every key of one D1–D10 width exactly once. Ordinary Lisp numbers remain numbers. Only the first cell of each row
//! inside the exact (domain-table-1 ...) envelope is read as a
//! width-preserving domain identity. This is a reader rule, not a semantic
//! registry: it does not grant residency or callability.

use crate::syntax::{Expr, ExprKind, Span};
use crate::domain_ladder::DomainCoordinate;
use crate::{DomainIdentity, ErrorKind, LanguageError};
use std::collections::HashSet;
use std::rc::Rc;

/// Cheaply recognize the one root envelope handled by this contextual reader.
///
/// This avoids running the compatibility parser for every ordinary READ-ALL
/// input. The scanner consumes only leading whitespace and the reader's
/// semicolon-to-newline comments; the ordinary parser remains authoritative
/// for the complete table grammar.
pub(crate) fn is_domain_table_source(source: &str) -> bool {
    let mut offset = 0;
    skip_ignored_prefix(source, &mut offset);
    if source.as_bytes().get(offset) != Some(&b'(') {
        return false;
    }
    offset += 1;
    skip_ignored_prefix(source, &mut offset);
    let start = offset;
    while let Some(character) = source.get(offset..).and_then(|tail| tail.chars().next()) {
        if character.is_whitespace() || matches!(character, '(' | ')' | '"') {
            break;
        }
        offset += character.len_utf8();
    }
    source.get(start..offset) == Some("domain-table-1")
}

fn skip_ignored_prefix(source: &str, offset: &mut usize) {
    loop {
        while let Some(character) = source.get(*offset..).and_then(|tail| tail.chars().next()) {
            if !character.is_whitespace() {
                break;
            }
            *offset += character.len_utf8();
        }
        if source.as_bytes().get(*offset) != Some(&b';') {
            return;
        }
        while let Some(character) = source.get(*offset..).and_then(|tail| tail.chars().next()) {
            *offset += character.len_utf8();
            if character == '\n' {
                break;
            }
        }
    }
}

/// Parse a domain table without routing its numeric-looking payloads through
/// the exact-domain program reader.
///
/// Ok(None) means that the input is ordinary Lisp source. Once the
/// domain-table-1 envelope is recognized, malformed table structure fails
/// closed rather than falling back to ordinary reading.
pub(crate) fn parse_domain_table_source(
    source: &str,
) -> Result<Option<Expr>, LanguageError> {
    if !is_domain_table_source(source) {
        return Ok(None);
    }
    let mut expressions = crate::parser::parse(source)?;
    let Some(first) = expressions.first() else {
        return Ok(None);
    };

    let is_domain_table = match &first.kind {
        ExprKind::List(items) => items
            .first()
            .and_then(|head| source_spelling(source, head))
            == Some("domain-table-1"),
        _ => false,
    };
    if !is_domain_table {
        return Err(table_error(
            "domain-table-1 root must be a proper list",
            first.span,
        ));
    }

    if expressions.len() != 1 {
        return Err(table_error(
            "domain-table-1 must be the only top-level expression",
            first.span,
        ));
    }

    let mut table = expressions.remove(0);
    let ExprKind::List(table_items) = &table.kind else {
        unreachable!("domain-table-1 was recognized as a list");
    };
    if table_items.len() < 2 {
        return Err(table_error(
            "domain-table-1 must contain at least one row",
            table.span,
        ));
    }

    let mut expected_width = None;
    let mut seen = HashSet::with_capacity(table_items.len().saturating_sub(1));
    let mut rebuilt = Vec::with_capacity(table_items.len());
    rebuilt.push(table_items[0].clone());

    for row in table_items.iter().skip(1) {
        let ExprKind::List(cells) = &row.kind else {
            return Err(table_error(
                "domain-table-1 row must be a proper list",
                row.span,
            ));
        };
        const PROJECTIONS: [&str; 6] = ["ук", "укр", "san", "en", "LISP", "sym"];
        if cells.len() != PROJECTIONS.len() + 1 {
            return Err(table_error(
                "domain-table-1 row must contain one key and exactly six projection fields",
                row.span,
            ));
        }
        for (slot, expected_name) in cells.iter().skip(1).zip(PROJECTIONS) {
            let ExprKind::List(parts) = &slot.kind else {
                return Err(table_error(
                    "domain-table-1 projection field must be a two-element list",
                    slot.span,
                ));
            };
            if parts.len() != 2
                || source_spelling(source, &parts[0]) != Some(expected_name)
            {
                return Err(table_error(
                    "domain-table-1 projection fields must follow ук, укр, san, en, LISP, sym order",
                    slot.span,
                ));
            }
        }

        let Some(spelling) = source_spelling(source, &cells[0]) else {
            return Err(table_error("domain-table-1 row key has no source span", cells[0].span));
        };
        let Some(coordinate) = DomainCoordinate::з_видимих_бітів(spelling) else {
            return Err(table_error(
                "domain-table-1 row key must be an exact 1..10-bit binary word",
                cells[0].span,
            ));
        };

        match expected_width {
            None => expected_width = Some(coordinate.width()),
            Some(width) if width != coordinate.width() => {
                return Err(table_error(
                    "domain-table-1 rows must use one exact key width",
                    cells[0].span,
                ));
            }
            Some(_) => {}
        }

        let key = (coordinate.width(), coordinate.bits());
        if !seen.insert(key) {
            return Err(table_error(
                "domain-table-1 contains a duplicate exact-width key",
                cells[0].span,
            ));
        }
        // Rebuild just this row. Projection values are retained byte-for-byte
        // in the AST shape produced by the ordinary Lisp reader.
        let mut rebuilt_cells = cells.to_vec();
        rebuilt_cells[0] = Expr {
            kind: ExprKind::DomainIdentity(DomainIdentity::from_coordinate(coordinate)),
            span: cells[0].span,
        };
        rebuilt.push(Expr {
            kind: ExprKind::List(Rc::from(rebuilt_cells.into_boxed_slice())),
            span: row.span,
        });
    }

    let width = expected_width.expect("domain-table-1 has at least one row");
    let expected_rows = 1usize << usize::from(width);
    if seen.len() != expected_rows {
        return Err(table_error(
            "domain-table-1 must contain every key for its exact width",
            table.span,
        ));
    }

    table.kind = ExprKind::List(Rc::from(rebuilt.into_boxed_slice()));
    Ok(Some(table))
}

fn source_spelling<'a>(source: &'a str, expression: &Expr) -> Option<&'a str> {
    source.get(expression.span.start..expression.span.end)
}

fn table_error(message: &'static str, span: Span) -> LanguageError {
    LanguageError::new(ErrorKind::Parse, message, span)
}

#[cfg(test)]
mod tests {
    use super::*;

    const TABLES: [(u8, &str); 10] = [
        (1, include_str!("../../../lib/domains/d1.lisp")),
        (2, include_str!("../../../lib/domains/d2.lisp")),
        (3, include_str!("../../../lib/domains/d3.lisp")),
        (4, include_str!("../../../lib/domains/d4.lisp")),
        (5, include_str!("../../../lib/domains/d5.lisp")),
        (6, include_str!("../../../lib/domains/d6.lisp")),
        (7, include_str!("../../../lib/domains/d7.lisp")),
        (8, include_str!("../../../lib/domains/d8.lisp")),
        (9, include_str!("../../../lib/domains/d9.lisp")),
        (10, include_str!("../../../lib/domains/d10.lisp")),
    ];

    fn canonical_source(width: u8) -> &'static str {
        TABLES
            .iter()
            .find_map(|(candidate, source)| (*candidate == width).then_some(*source))
            .expect("canonical D1–D10 source")
    }

    fn parsed_table(source: &str) -> Expr {
        parse_domain_table_source(source)
            .expect("table parsing must succeed")
            .expect("domain-table-1 envelope must be recognized")
    }

    fn exact_key(source: &str, width: usize, packed_bits: u16) -> DomainIdentity {
        let table = parsed_table(source);
        let ExprKind::List(items) = table.kind else {
            panic!("table root must be a list");
        };
        for row in items.iter().skip(1) {
            let ExprKind::List(cells) = &row.kind else {
                panic!("table row must be a list");
            };
            let ExprKind::DomainIdentity(identity) = &cells[0].kind else {
                panic!("table key must remain an exact identity");
            };
            if identity.width() == width && identity.packed_bits() == packed_bits {
                return *identity;
            }
        }
        panic!("D{width} key {packed_bits} not found");
    }

    fn complete_table_source(width: usize, special_bits: &str, special_fields: &str) -> String {
        let order = (0..(1usize << width)).collect::<Vec<_>>();
        complete_table_source_in_order(width, special_bits, special_fields, &order)
    }

    fn complete_table_source_in_order(
        width: usize,
        special_bits: &str,
        special_fields: &str,
        order: &[usize],
    ) -> String {
        let special_value =
            usize::from_str_radix(special_bits, 2).expect("special key must be binary");
        assert!(width > 0 && width <= 10);
        assert_eq!(special_bits.len(), width);
        assert_eq!(order.len(), 1usize << width);
        assert!(order.iter().all(|bits| *bits < (1usize << width)));

        let rows = order
            .iter()
            .map(|&bits| {
                let key = format!("{bits:0width$b}");
                let fields = if bits == special_value {
                    special_fields
                } else {
                    "(ук a) (укр a) (san a) (en a) (LISP A) (sym a)"
                };
                format!("({key} {fields})")
            })
            .collect::<Vec<_>>()
            .join(" ");
        format!("(domain-table-1 {rows})")
    }

    #[test]
    fn all_canonical_domain_tables_preserve_exact_key_width_and_capacity() {
        for (width, source) in TABLES {
            let table = parsed_table(source);
            let ExprKind::List(items) = table.kind else {
                panic!("D{width} root is not a list");
            };
            assert_eq!(
                source_spelling(source, &items[0]),
                Some("domain-table-1"),
                "D{width} envelope"
            );
            assert_eq!(items.len() - 1, 1usize << width, "D{width} capacity");

            let mut keys = HashSet::new();
            for (ordinal, row) in items.iter().skip(1).enumerate() {
                let ExprKind::List(cells) = &row.kind else {
                    panic!("D{width} row is not a list");
                };
                assert_eq!(cells.len(), 7, "D{width} projection count");
                for (slot, expected_name) in cells
                    .iter()
                    .skip(1)
                    .zip(["ук", "укр", "san", "en", "LISP", "sym"])
                {
                    let ExprKind::List(parts) = &slot.kind else {
                        panic!("D{width} projection is not a list");
                    };
                    assert_eq!(parts.len(), 2, "D{width} projection pair");
                    assert_eq!(source_spelling(source, &parts[0]), Some(expected_name));
                }
                let ExprKind::DomainIdentity(identity) = &cells[0].kind else {
                    panic!("D{width} key was not preserved as DomainIdentity");
                };
                assert_eq!(identity.width(), usize::from(width));
                assert!(keys.insert(identity.packed_bits()), "duplicate D{width} key");
            }
            assert_eq!(keys.len(), 1usize << width, "D{width} unique keys");
        }
    }

    #[test]
    fn zero_keys_remain_distinct_across_d1_d2_and_d3() {
        for (width, key, fields) in [
            (1usize, "0", "(ук ні) (укр ні) (san na) (en no) (LISP NIL) (sym ())"),
            (2usize, "00", "(ук пропуск) (укр пропуск) (san antarāla) (en separator) (LISP ()) (sym ())"),
            (3usize, "000", "(ук ()) (укр ()) (san ()) (en ()) (LISP ()) (sym ())"),
        ] {
            let source = complete_table_source(width, key, fields);
            let table = parse_domain_table_source(&source).unwrap().unwrap();
            let ExprKind::List(table_items) = table.kind else {
                panic!("table root");
            };
            let ExprKind::List(row) = &table_items[1].kind else {
                panic!("row");
            };
            let ExprKind::DomainIdentity(identity) = &row[0].kind else {
                panic!("key identity");
            };
            assert_eq!(identity.width(), width);
            assert_eq!(identity.packed_bits(), 0);
        }
    }

    #[test]
    fn equal_payloads_in_d3_and_d4_remain_distinct_exact_identities() {
        fn table_key(source: &str) -> DomainIdentity {
            let table = parse_domain_table_source(source)
                .expect("table parsing must succeed")
                .expect("domain-table-1 envelope must be recognized");
            let ExprKind::List(items) = table.kind else {
                panic!("table root");
            };
            let ExprKind::List(row) = &items[2].kind else {
                panic!("target row");
            };
            let ExprKind::DomainIdentity(identity) = &row[0].kind else {
                panic!("table key must remain an exact identity");
            };
            *identity
        }

        let d3_source = complete_table_source(
            3,
            "001",
            "(ук a) (укр a) (san a) (en a) (LISP A) (sym a)",
        );
        let d4_source = complete_table_source(
            4,
            "0001",
            "(ук a) (укр a) (san a) (en a) (LISP A) (sym a)",
        );
        let d3 = table_key(&d3_source);
        let d4 = table_key(&d4_source);

        assert_eq!(d3.packed_bits(), d4.packed_bits());
        assert_eq!(d3.width(), 3);
        assert_eq!(d4.width(), 4);
        assert_ne!(d3, d4);
    }

    #[test]
    fn projection_payloads_keep_ordinary_lisp_reader_meaning() {
        let source = complete_table_source(
            3,
            "001",
            "(ук 010) (укр як-є) (san svarūpa) (en quote) (LISP QUOTE) (sym \"'\")",
        );
        let table = parse_domain_table_source(&source).unwrap().unwrap();
        let ExprKind::List(table_items) = table.kind else {
            panic!("table");
        };
        let ExprKind::List(row) = &table_items[2].kind else {
            panic!("target row");
        };
        let ExprKind::List(projection) = &row[1].kind else {
            panic!("projection");
        };
        assert!(matches!(&projection[1].kind, ExprKind::Number(value, _) if *value == 10.0));
    }

    #[test]
    fn complete_domain_tables_preserve_supplied_row_order() {
        let reordered = [1usize, 0, 2, 3, 4, 5, 6, 7];
        let source = complete_table_source_in_order(
            3,
            "001",
            "(ук a) (укр a) (san a) (en a) (LISP A) (sym a)",
            &reordered,
        );
        let table = parsed_table(&source);
        let ExprKind::List(items) = table.kind else {
            panic!("table root must be a list");
        };
        let first_row = match &items[1].kind {
            ExprKind::List(cells) => &cells[0],
            _ => panic!("first row must be a list"),
        };
        let second_row = match &items[2].kind {
            ExprKind::List(cells) => &cells[0],
            _ => panic!("second row must be a list"),
        };
        let (ExprKind::DomainIdentity(first), ExprKind::DomainIdentity(second)) =
            (&first_row.kind, &second_row.kind)
        else {
            panic!("reordered table keys must remain exact identities");
        };
        assert_eq!(first.width(), 3);
        assert_eq!(first.packed_bits(), 1);
        assert_eq!(second.width(), 3);
        assert_eq!(second.packed_bits(), 0);
    }

    #[test]
    fn root_probe_skips_the_same_whitespace_and_line_comments_as_the_reader() {
        assert!(is_domain_table_source(
            "; comment before the table\n  ( ; comment after the opening list\n domain-table-1 (000 (ук ()) (укр ()) (san ()) (en ()) (LISP ()) (sym ())) )"
        ));
        assert!(!is_domain_table_source("(domain-table-1-other (000))"));
        assert!(!is_domain_table_source("(сполучити 1 2)"));
        assert!(!is_domain_table_source("'(domain-table-1 (000))"));
    }

    #[test]
    fn ordinary_lisp_source_is_not_reinterpreted_as_a_domain_table() {
        assert!(parse_domain_table_source("(сполучити 1 2)")
            .unwrap()
            .is_none());
    }

    #[test]
    fn malformed_mixed_width_duplicate_and_nonbinary_keys_fail_closed() {
        for source in [
            "(domain-table-1 (00 (ук a) (укр a) (san a) (en a) (LISP A) (sym a)) (001 (ук b) (укр b) (san b) (en b) (LISP B) (sym b)))",
            "(domain-table-1 (00 (ук a) (укр a) (san a) (en a) (LISP A) (sym a)) (00 (ук b) (укр b) (san b) (en b) (LISP B) (sym b)))",
            "(domain-table-1 (02 (ук a) (укр a) (san a) (en a) (LISP A) (sym a)))",
            "(domain-table-1 (00 (ук a)))",
            "(domain-table-1 (00 (ук a) (укр a) (san a) (en a) (LISP A) (sym a) (extra a)))",
            "(domain-table-1 (00 (ук a) (укр a) (san a) (en a) (LISP A) (sym a)) (00 (ук b) (укр b) (san b) (en b) (sym b) (LISP B)))",
            "(domain-table-1 (00000000000 (ук a) (укр a) (san a) (en a) (LISP A) (sym a)))",
            "(domain-table-1 . ((001 (ук a) (укр a) (san a) (en a) (LISP A) (sym a))))",
        ] {
            assert!(
                parse_domain_table_source(source).is_err(),
                "expected rejection for {source}"
            );
        }
    }

    #[test]
    fn sparse_domain_tables_fail_closed_even_when_every_row_is_well_formed() {
        for source in [
            "(domain-table-1 (001 (ук a) (укр a) (san a) (en a) (LISP A) (sym a)))",
            "(domain-table-1 (000 (ук a) (укр a) (san a) (en a) (LISP A) (sym a)) (001 (ук b) (укр b) (san b) (en b) (LISP B) (sym b)))",
            "(domain-table-1 (0000000000 (ук a) (укр a) (san a) (en a) (LISP A) (sym a)))",
        ] {
            assert!(
                parse_domain_table_source(source).is_err(),
                "incomplete exact-width table must be rejected: {source}"
            );
        }
    }

    #[test]
    fn recognized_table_with_an_extra_top_level_form_fails_closed() {
        assert!(parse_domain_table_source(
            "(domain-table-1 (0 (ук ні))) (сполучити 1 2)"
        )
        .is_err());
    }
}
