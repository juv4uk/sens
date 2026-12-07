//! Context-aware reader for the human-readable domain tables.
//!
//! Ordinary Lisp numbers remain numbers. Only the first cell of each row
//! inside the exact (domain-table-1 ...) envelope is read as a
//! width-preserving domain identity. This is a reader rule, not a semantic
//! registry: it does not grant residency or callability.

use crate::syntax::{Expr, ExprKind, Span};
use crate::domain_ladder::DomainCoordinate;
use crate::{DomainIdentity, ErrorKind, LanguageError};
use std::collections::HashSet;
use std::rc::Rc;

/// Parse a domain table without routing its numeric-looking payloads through
/// the exact-domain program reader.
///
/// Ok(None) means that the input is ordinary Lisp source. Once the
/// domain-table-1 envelope is recognized, malformed table structure fails
/// closed rather than falling back to ordinary reading.
pub(crate) fn parse_domain_table_source(
    source: &str,
) -> Result<Option<Expr>, LanguageError> {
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
        return Ok(None);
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
        if cells.len() < 2 {
            return Err(table_error(
                "domain-table-1 row must contain a key and at least one field",
                row.span,
            ));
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

    #[test]
    fn all_canonical_domain_tables_preserve_exact_key_width_and_capacity() {
        for (width, source) in TABLES {
            let table = parse_domain_table_source(source)
                .unwrap_or_else(|error| panic!("D{width} failed to parse: {error}"))
                .unwrap_or_else(|| panic!("D{width} was not recognized as a domain table"));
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
            for row in items.iter().skip(1) {
                let ExprKind::List(cells) = &row.kind else {
                    panic!("D{width} row is not a list");
                };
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
        for (width, source) in [
            (1usize, "(domain-table-1 (0 (ук ні)))"),
            (2usize, "(domain-table-1 (00 (ук пропуск)))"),
            (3usize, "(domain-table-1 (000 (ук ())))"),
        ] {
            let table = parse_domain_table_source(source).unwrap().unwrap();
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
    fn projection_payloads_keep_ordinary_lisp_reader_meaning() {
        let table =
            parse_domain_table_source("(domain-table-1 (001 (ук 010)))")
                .unwrap()
                .unwrap();
        let ExprKind::List(table_items) = table.kind else {
            panic!("table");
        };
        let ExprKind::List(row) = &table_items[1].kind else {
            panic!("row");
        };
        let ExprKind::List(projection) = &row[1].kind else {
            panic!("projection");
        };
        assert!(matches!(&projection[1].kind, ExprKind::Number(value, _) if *value == 10.0));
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
            "(domain-table-1 (00 (ук a)) (001 (ук b)))",
            "(domain-table-1 (00 (ук a)) (00 (ук b)))",
            "(domain-table-1 (02 (ук a)))",
        ] {
            assert!(
                parse_domain_table_source(source).is_err(),
                "expected rejection for {source}"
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
