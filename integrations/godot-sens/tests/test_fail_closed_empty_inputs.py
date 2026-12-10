#!/usr/bin/env python3
"""Regression tests: Godot acceptance checkers must fail closed on empty evidence."""

from __future__ import annotations

import importlib.util
import io
import json
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path

CHECKER_DIR = Path(__file__).resolve().parents[1]


def load_checker(filename: str):
    path = CHECKER_DIR / filename
    spec = importlib.util.spec_from_file_location(filename.replace("-", "_"), path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"cannot load checker: {path}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def run_main(module, **overrides):
    previous = {}
    for key, value in overrides.items():
        previous[key] = getattr(module, key)
        setattr(module, key, value)
    output = io.StringIO()
    try:
        with redirect_stdout(output):
            result = module.main()
    finally:
        for key, value in previous.items():
            setattr(module, key, value)
    return result, output.getvalue()


class FailClosedEmptyInputs(unittest.TestCase):
    def test_empty_ladder_is_rejected(self):
        checker = load_checker("check-sample-surfaces.py")
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            ladder = root / "lib" / "domains"
            ladder.mkdir(parents=True)
            sample = root / "examples" / "godot-sens" / "g1-move-node.sens"
            sample.parent.mkdir(parents=True)
            sample.write_text(
                "(визначити крок (функція (аргумент) аргумент))\n",
                encoding="utf-8",
            )
            result, output = run_main(
                checker, ROOT=root, LADDER=ladder, SAMPLE=sample
            )
        self.assertEqual(result, 1)
        self.assertIn("не завантажено жодної", output)

    def test_empty_abi_export_sets_are_rejected(self):
        checker = load_checker("check-abi-header.py")
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            rust = root / "lib.rs"
            header = root / "sens_embed.h"
            rust.write_text(
                "const SENS_EMBED_ABI_VERSION: u32 = 9;\n"
                "const SENS_EMBED_NIL: u32 = 0;\n"
                "const SENS_EMBED_TRUE: u32 = 1;\n",
                encoding="utf-8",
            )
            header.write_text(
                "#define SENS_EMBED_ABI_VERSION 9\n"
                "#define SENS_EMBED_NIL 0\n"
                "#define SENS_EMBED_TRUE 1\n",
                encoding="utf-8",
            )
            result, output = run_main(
                checker, ROOT=root, RUST=rust, HEADER=header
            )
        self.assertEqual(result, 1)
        self.assertIn("жодної C ABI export-функції", output)

    def test_empty_error_mapping_is_rejected(self):
        checker = load_checker("check-error-mapping.py")
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            source = root / "error.rs"
            table = root / "error-mapping.json"
            source.write_text(
                "pub enum ErrorKind {\n}\n"
                "impl ErrorKind {\n"
                "    pub fn classification(&self) -> Classification {\n"
                "        match self {}\n"
                "    }\n"
                "}\n",
                encoding="utf-8",
            )
            table.write_text(json.dumps({"kinds": {}}), encoding="utf-8")
            result, output = run_main(
                checker, ROOT=root, SOURCE=source, TABLE=table
            )
        self.assertEqual(result, 1)
        self.assertIn("не знайдено жодного ErrorKind", output)

    def test_parity_requires_a_positive_section(self):
        checker = load_checker("check-parity-source.py")
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            parity = root / "parity.c"
            program = root / "node.sens"
            program.write_text("(фікстура)\n", encoding="utf-8")
            parity.write_text(
                'FILE *f = fopen("integrations/godot-sens/project/node.sens", "rb");\n'
                "void *read_program(FILE *stream);\n"
                "// Негативний шлях 1\n"
                "// Негативний шлях 2\n"
                "// Негативний шлях 3\n",
                encoding="utf-8",
            )
            result, output = run_main(
                checker, ROOT=root, PARITY=parity, PROGRAM=program
            )
        self.assertEqual(result, 1)
        self.assertIn("секції «Позитивний шлях»", output)


if __name__ == "__main__":
    unittest.main(verbosity=2)
