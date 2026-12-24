//! Підготовчий завантажувач самодостатніх доменних таблиць формату
//! `domain-table-2` (підготовка контракту 13, НЕ production default).
//!
//! Таблиця читається власним читачем SENS: корінь містить форму закону,
//! кожен рядок несе точні біти, шість проєкцій і поле виведення
//! `(похідна "батько" суфікс)`. Тіло селекторної похідної виводиться з
//! закону таблиці (`p0(x)=p(перше(x))`, `p1(x)=p(решта(x))`), тому
//! окремий хостовий генератор семантики для похідних не потрібен.
//!
//! Production-каталог (`domain_projection_catalog`, build.rs, REPL)
//! цей модуль не використовує, доки контракт 13 не ратифіковано
//! і паритетні гейти не пройдено.

use crate::parser::parse;
use crate::{Expr, ExprKind};
use std::collections::HashSet;

pub const FIXED_SURFACES: [&str; 6] = ["ук", "укр", "san", "en", "LISP", "sym"];

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct DomainTableV2Row {
    pub bits: String,
    pub names: Vec<(String, Option<String>)>,
    pub parent_bits: String,
    pub suffix: u8,
}

impl DomainTableV2Row {
    pub fn name(&self, surface: &str) -> Option<&str> {
        self.names
            .iter()
            .find(|(slot, _)| slot == surface)
            .and_then(|(_, value)| value.as_deref())
    }

    /// Частини тіла селекторної похідної за законом таблиці:
    /// повертає (біти батька D(w-1), біт суфікса).
    pub fn selector_body(&self) -> (&str, u8) {
        (&self.parent_bits, self.suffix)
    }
}

fn expr_list(expr: &Expr) -> Option<&[Expr]> {
    match &expr.kind {
        ExprKind::List(items) => Some(items),
        _ => None,
    }
}

fn expr_symbol(expr: &Expr) -> Option<&str> {
    match &expr.kind {
        ExprKind::Symbol(value) => Some(value.as_ref()),
        _ => None,
    }
}

fn span_text<'a>(source: &'a str, expr: &Expr) -> Result<&'a str, String> {
    source
        .get(expr.span.start..expr.span.end)
        .ok_or_else(|| "некоректний діапазон токена таблиці".to_string())
}

fn quoted_bits(source: &str, expr: &Expr) -> Result<String, String> {
    let raw = span_text(source, expr)?.trim();
    let bits = raw
        .strip_prefix('"')
        .and_then(|rest| rest.strip_suffix('"'))
        .unwrap_or(raw);
    Ok(bits.to_string())
}

fn projection_value(expr: &Expr) -> Option<String> {
    match &expr.kind {
        ExprKind::Symbol(value) | ExprKind::String(value) => Some(value.to_string()),
        ExprKind::List(items) if items.is_empty() => None,
        _ => None,
    }
}

/// Розбирає таблицю `domain-table-2` ширини `width`.
/// Помилки називають конкретну причину (біти, поверхня, закон, похідна).
pub fn parse_domain_table_v2(source: &str, width: u8) -> Result<Vec<DomainTableV2Row>, String> {
    if width == 0 {
        return Err("ширина таблиці v2 має бути більшою за нуль".to_string());
    }
    let forms = parse(source).map_err(|error| format!("таблицю не розібрано: {}", error.render(source)))?;
    let root = forms
        .first()
        .and_then(expr_list)
        .ok_or_else(|| "очікувався корінь domain-table-2".to_string())?;
    if root.first().and_then(expr_symbol) != Some("domain-table-2") {
        return Err("невідомий формат таблиці: очікувався корінь domain-table-2".to_string());
    }
    let law = root
        .get(1)
        .and_then(expr_list)
        .ok_or_else(|| "таблиця v2 не має форми закону другим елементом".to_string())?;
    if law.first().and_then(expr_symbol) != Some("закон") {
        return Err("другий елемент таблиці v2 має бути формою (закон …)".to_string());
    }

    let parent_width = usize::from(width) - 1;
    let mut rows = Vec::new();
    let mut seen: HashSet<String> = HashSet::new();
    for row_expr in root.iter().skip(2) {
        let fields = expr_list(row_expr)
            .ok_or_else(|| "рядок таблиці v2 має бути списком".to_string())?;
        if fields.len() != 8 {
            return Err(format!(
                "рядок таблиці v2 має містити біти, 6 проєкцій і похідну; знайдено {} полів",
                fields.len()
            ));
        }
        let bits = quoted_bits(source, &fields[0])?;
        if bits.len() != usize::from(width) || !bits.bytes().all(|b| matches!(b, b'0' | b'1')) {
            return Err(format!("біти {bits:?} не мають точної ширини D{width}"));
        }
        if !seen.insert(bits.clone()) {
            return Err(format!("дубль координати {bits} у таблиці v2"));
        }
        let mut names = Vec::with_capacity(6);
        for (index, surface) in FIXED_SURFACES.iter().enumerate() {
            let parts = expr_list(&fields[1 + index])
                .ok_or_else(|| format!("{bits}: проєкція {surface} має бути списком"))?;
            if parts.len() != 2 || expr_symbol(&parts[0]) != Some(*surface) {
                return Err(format!("{bits}: очікувалася пара ({surface} значення) на позиції {}", index + 1));
            }
            names.push((surface.to_string(), projection_value(&parts[1])));
        }
        let derivation = expr_list(&fields[7])
            .ok_or_else(|| format!("{bits}: поле виведення має бути списком (похідна …)"))?;
        if derivation.len() != 3 || expr_symbol(&derivation[0]) != Some("похідна") {
            return Err(format!("{bits}: очікувалося (похідна \"батько\" суфікс)"));
        }
        let parent_bits = quoted_bits(source, &derivation[1])?;
        if parent_bits.len() != parent_width
            || !parent_bits.bytes().all(|b| matches!(b, b'0' | b'1'))
        {
            return Err(format!("{bits}: біти батька {parent_bits:?} не мають ширини {}", parent_width));
        }
        let suffix_text = span_text(source, &derivation[2])?.trim().trim_matches('"');
        let suffix: u8 = suffix_text
            .parse()
            .map_err(|_| format!("{bits}: суфікс {suffix_text:?} не є бітом"))?;
        if suffix > 1 || !bits.starts_with(&parent_bits) || bits.as_bytes()[parent_width] != b'0' + suffix {
            return Err(format!("{bits}: батько {parent_bits} і суфікс {suffix} не виводять цю координату"));
        }
        rows.push(DomainTableV2Row {
            bits,
            names,
            parent_bits,
            suffix,
        });
    }
    if rows.is_empty() {
        return Err("таблиця v2 не містить жодного рядка".to_string());
    }
    Ok(rows)
}

#[cfg(test)]
mod tests {
    use super::*;

    const MINI: &str = r#"(domain-table-2
      (закон (ім'я . selector-suffix-extension) (батько-домен . D2))
      ("010" (ук але) (укр але) (san eka) (en and) (LISP AND) (sym ()) (похідна "01" 0))
      ("011" (ук або) (укр або) (san vā) (en or) (LISP OR) (sym ()) (похідна "01" 1)))"#;

    #[test]
    fn pilot_d11_v2_table_is_read_by_sens_reader() {
        let source = include_str!("../../../lib/domains/d11-v2.lisp");
        let rows = parse_domain_table_v2(source, 11).expect("пілотна таблиця D11 v2");
        assert_eq!(rows.len(), 512);
        let first = &rows[0];
        assert_eq!(first.bits, "01100000000");
        assert_eq!(first.parent_bits, "0110000000");
        assert_eq!(first.suffix, 0);
        assert_eq!(first.name("en"), Some("cdaaaaaaaar"));
        assert_eq!(first.selector_body(), ("0110000000", 0));
        for row in &rows {
            let (parent, suffix) = row.selector_body();
            assert_eq!(format!("{parent}{suffix}"), row.bits);
        }
    }

    #[test]
    fn mini_table_parses_and_rejects_bad_derivation() {
        let rows = parse_domain_table_v2(MINI, 3).expect("міні-таблиця");
        assert_eq!(rows.len(), 2);
        assert_eq!(rows[1].name("укр"), Some("або"));
        let bad = MINI.replace("(похідна \"01\" 0)", "(похідна \"01\" 1)");
        assert!(parse_domain_table_v2(&bad, 3).is_err());
    }

    #[test]
    fn missing_law_and_v1_root_are_rejected() {
        let no_law = MINI.replace("(закон (ім'я . selector-suffix-extension) (батько-домен . D2))", "()");
        assert!(parse_domain_table_v2(&no_law, 3).is_err());
        let v1 = MINI.replace("domain-table-2", "domain-table-1");
        assert!(parse_domain_table_v2(&v1, 3).is_err());
    }

    #[test]
    fn zero_width_is_rejected_without_panicking() {
        assert!(parse_domain_table_v2(MINI, 0).is_err());
    }
}
