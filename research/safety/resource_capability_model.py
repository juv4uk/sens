#!/usr/bin/env python3
"""Research model: resource capabilities (P2) — дешева fail-closed семантика.

НЕ є частиною Contract 12.0 і НЕ admitted SENS API.
Це виконувана специфікація майбутнього host/runtime шару:

  open  -> CapId(slot, generation)
  use   -> лише живий token з правильною generation
  close -> гасить token і bump generation (анти-ABA)
  use/close після close -> іменована відмова (не UB)

Без weak/finalizers (узгоджено з GC-контрактом SENS).

  python3 research/safety/resource_capability_model.py
"""
from __future__ import annotations

from dataclasses import dataclass, field
from enum import Enum
from typing import Dict, Tuple


class CapError(str, Enum):
    STALE = "resource-capability-stale"
    DOUBLE_CLOSE = "resource-capability-double-close"
    UNKNOWN = "resource-capability-unknown"


class CapState(str, Enum):
    LIVE = "live"
    CLOSED = "closed"


# Public token: (slot, generation)
CapId = Tuple[int, int]


@dataclass
class Capability:
    label: str
    state: CapState = CapState.LIVE
    generation: int = 1


@dataclass
class CapabilityTable:
    """Унітаблиця capabilities — аналог least-privilege handle table."""

    _next_slot: int = 1
    _caps: Dict[int, Capability] = field(default_factory=dict)

    def open(self, label: str) -> CapId:
        slot = self._next_slot
        self._next_slot += 1
        generation = 1
        self._caps[slot] = Capability(label=label, state=CapState.LIVE, generation=generation)
        return (slot, generation)

    def use(self, cid: CapId) -> str:
        slot, generation = cid
        cap = self._caps.get(slot)
        if cap is None:
            raise RuntimeError(CapError.UNKNOWN.value)
        if cap.generation != generation:
            raise RuntimeError(CapError.STALE.value)
        if cap.state is not CapState.LIVE:
            raise RuntimeError(CapError.STALE.value)
        return cap.label

    def close(self, cid: CapId) -> None:
        slot, generation = cid
        cap = self._caps.get(slot)
        if cap is None:
            raise RuntimeError(CapError.UNKNOWN.value)
        if cap.generation != generation:
            raise RuntimeError(CapError.STALE.value)
        if cap.state is CapState.CLOSED:
            raise RuntimeError(CapError.DOUBLE_CLOSE.value)
        cap.state = CapState.CLOSED
        cap.generation += 1

    def reopen_slot(self, slot: int, label: str) -> CapId:
        cap = self._caps.get(slot)
        if cap is None:
            raise RuntimeError(CapError.UNKNOWN.value)
        generation = cap.generation + 1
        self._caps[slot] = Capability(label=label, state=CapState.LIVE, generation=generation)
        return (slot, generation)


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
    _expect_error(lambda: t.use((999, 1)), CapError.UNKNOWN)

    t2 = CapabilityTable()
    _expect_error(lambda: t2.use(c), CapError.UNKNOWN)

    # ABA: reopen same slot must not revive old token
    t3 = CapabilityTable()
    old = t3.open("first")
    t3.close(old)
    new = t3.reopen_slot(old[0], "second")
    assert old[1] != new[1]
    _expect_error(lambda: t3.use(old), CapError.STALE)
    assert t3.use(new) == "second"

    print("RESOURCE_CAPABILITY_MODEL_OK")


if __name__ == "__main__":
    self_test()
