#!/usr/bin/env python3
"""Research model: resource capabilities (P2) — дешева fail-closed семантика.

НЕ є частиною Contract 12.0 і НЕ admitted SENS API.
Це виконувана специфікація майбутнього host/runtime шару:

  open  -> capability token
  use   -> лише живий token
  close -> гасить token
  use/close після close -> іменована відмова (не UB)

Без weak/finalizers (узгоджено з GC-контрактом SENS).

  python3 research/safety/resource_capability_model.py
"""
from __future__ import annotations

from dataclasses import dataclass, field
from enum import Enum
from typing import Dict


class CapError(str, Enum):
    STALE = "resource-capability-stale"
    DOUBLE_CLOSE = "resource-capability-double-close"
    UNKNOWN = "resource-capability-unknown"


class CapState(str, Enum):
    LIVE = "live"
    CLOSED = "closed"


@dataclass
class Capability:
    id: int
    label: str
    state: CapState = CapState.LIVE


@dataclass
class CapabilityTable:
    """Унітаблиця capabilities — аналог least-privilege handle table."""

    _next: int = 1
    _caps: Dict[int, Capability] = field(default_factory=dict)

    def open(self, label: str) -> int:
        cid = self._next
        self._next += 1
        self._caps[cid] = Capability(id=cid, label=label, state=CapState.LIVE)
        return cid

    def use(self, cid: int) -> str:
        cap = self._caps.get(cid)
        if cap is None:
            raise RuntimeError(CapError.UNKNOWN.value)
        if cap.state is not CapState.LIVE:
            raise RuntimeError(CapError.STALE.value)
        return cap.label

    def close(self, cid: int) -> None:
        cap = self._caps.get(cid)
        if cap is None:
            raise RuntimeError(CapError.UNKNOWN.value)
        if cap.state is CapState.CLOSED:
            raise RuntimeError(CapError.DOUBLE_CLOSE.value)
        cap.state = CapState.CLOSED


def _expect_error(fn, code: CapError) -> None:
    try:
        fn()
    except RuntimeError as e:
        if str(e) != code.value:
            raise AssertionError(f"expected {code.value}, got {e}") from e
        return
    raise AssertionError(f"expected {code.value}, succeeded")


def self_test() -> None:
    t = CapabilityTable()
    c = t.open("demo")
    assert t.use(c) == "demo"
    t.close(c)
    _expect_error(lambda: t.use(c), CapError.STALE)
    _expect_error(lambda: t.close(c), CapError.DOUBLE_CLOSE)
    _expect_error(lambda: t.use(999), CapError.UNKNOWN)

    # Least privilege: second table does not see first capability id as ambient.
    t2 = CapabilityTable()
    _expect_error(lambda: t2.use(c), CapError.UNKNOWN)

    print("RESOURCE_CAPABILITY_MODEL_OK")


if __name__ == "__main__":
    self_test()
