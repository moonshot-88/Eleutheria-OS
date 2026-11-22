"""Scoring + rendering for aegis-audit.

Score model: start at 100. Every non-passing check costs points by
severity (fail costs full weight, warn half, skip nothing). Grade bands:
A >= 90, B >= 75, C >= 60, D >= 40, F below.
"""

from __future__ import annotations

from .checks import FAIL, PASS, SKIP, WARN

SEVERITY_WEIGHT = {"low": 3, "medium": 8, "high": 15, "critical": 25}

GRADE_BANDS = ((90, "A"), (75, "B"), (60, "C"), (40, "D"), (0, "F"))

_ICONS = {PASS: "✓", WARN: "!", FAIL: "✗", SKIP: "–"}
_COLORS = {PASS: "\033[32m", WARN: "\033[33m", FAIL: "\033[31m",
           SKIP: "\033[90m"}
_RESET = "\033[0m"


def score(results: list) -> dict:
    """Fold CheckResults into {score, grade, penalties}."""
    penalties = []
    total = 100
    for r in results:
        if r.status in (PASS, SKIP):
            continue
        weight = SEVERITY_WEIGHT.get(r.severity, 5)
        cost = weight if r.status == FAIL else weight // 2
        total -= cost
        penalties.append({"id": r.id, "cost": cost, "status": r.status})
    total = max(0, total)
    grade = next(g for band, g in GRADE_BANDS if total >= band)
    return {"score": total, "grade": grade, "penalties": penalties}


def render_text(results: list, summary: dict, color: bool = True,
                verbose: bool = False) -> str:
    lines = []
    for r in results:
        icon = _ICONS[r.status]
        if color:
            icon = f"{_COLORS[r.status]}{icon}{_RESET}"
        line = f" {icon} [{r.severity:>8}] {r.title}"
        if verbose or r.status in (WARN, FAIL):
            line += f"\n      {r.detail}"
            if r.fix and r.status in (WARN, FAIL):
                line += f"\n      fix: {r.fix}"
        lines.append(line)
    grade_color = "\033[32m" if summary["score"] >= 90 else (
        "\033[33m" if summary["score"] >= 60 else "\033[31m")
    if not color:
        grade_color = _RESET = ""
    lines.append("")
    lines.append(f" AegisOS privacy score: "
                 f"{grade_color}{summary['score']}/100 "
                 f"(grade {summary['grade']}){_RESET}")
    failing = [r for r in results if r.status == FAIL]
    if failing:
        lines.append(f" {len(failing)} failing check(s) — "
                     "run with --fix for remediation commands")
    return "\n".join(lines)


def as_json(results: list, summary: dict) -> dict:
    return {
        "score": summary["score"],
        "grade": summary["grade"],
        "checks": [r.as_dict() for r in results],
    }
