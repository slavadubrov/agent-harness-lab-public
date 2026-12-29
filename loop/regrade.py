"""Replay a saved support campaign using only the public evaluation library.

    python -m loop.regrade [reports/part-5/support]

The folder defaults to reports/part-5/support. For each candidate that reached validation
it prints the recorded decision next to the decision under the current rule, with the
evidence the step rule reads: the tasks better and worse, the largest loss of one task's
pass rate, the broken tasks (a loss that a one-sided Fisher exact test on the task's runs
finds at the campaign's level) and the permutation p-value over runs. It
also prints the sign-test and Wilcoxon p-values over tasks, which earlier campaigns used.
"""

import json
import sys
from pathlib import Path
from typing import Any

from harness_evals import (
    Comparison,
    Grade,
    UseCase,
    comparable,
    compare,
    comparison,
    failures,
    load,
    run_permutation_test,
    sign_test,
    summarize,
    table,
    wilcoxon_test,
)
from harness_evals.compare import _fisher_loss
from harness_evals.metrics import by_task, task_rates

from loop.grading import usecase

REPORTS = Path(__file__).resolve().parents[1] / "reports" / "part-5"
Runs = tuple[str, str]  # candidate id, batch


def main(saved: Path = REPORTS / "support") -> None:
    saved = Path(saved)
    uc = usecase()
    config = json.loads((saved / "campaign.json").read_text())
    rows = [json.loads(line) for line in (saved / "ledger.jsonl").read_text().splitlines() if line]
    final = json.loads((saved / "result.json").read_text())["final"]
    print(f"Support campaign {config['usecase_version']} regraded with {uc.version}.")

    groups = load_runs(uc, saved, config, rows, final)
    summaries = {key: summarize(grades, uc.metrics) for key, grades in groups.items()}
    print(table({f"{cid} {split}": summary for (cid, split), summary in summaries.items()}))
    noise = _compare(uc, config, groups["000", "val"], groups["000", "noise"])
    print(f"\nSame starting harness\n{comparison(noise)}")

    for row in rows[1:]:
        print_candidate(uc, config, groups, summaries, row)
    print_test(uc, config, groups, final)


def load_runs(
    uc: UseCase, saved: Path, config: dict[str, Any], rows: list[dict[str, Any]], final: str
) -> dict[Runs, list[Grade]]:
    """Every saved batch, graded again. The key is the candidate and ``dev``, ``val``,
    ``noise`` (the starting harness's second validation run) or ``test``."""
    batches: list[tuple[str, str, Path]] = []
    for row in rows:
        cid = row["id"]
        for split in ("dev", "val"):
            if row.get(split) is not None or row["parent"] is None:
                batches.append((cid, split, saved / "candidates" / cid / split))
    batches.append(("000", "noise", saved / "candidates" / "000" / "val-again"))
    test_ids = ["000"] if final == "000" else ["000", final]
    batches.extend((cid, "test", saved / "test" / cid) for cid in test_ids)

    groups = {}
    for cid, group, folder in batches:
        split = "val" if group == "noise" else group
        manifest = json.loads((folder / "manifest.json").read_text())
        comparable(
            manifest, config | {"split": split, "fingerprint": config["fingerprints"][split]}
        )
        if manifest["trials"] != config["trials"][split] or manifest["harnesses"] != [cid]:
            raise ValueError(f"{folder}: unexpected harness or trial count")
        episodes = load(folder / "episodes.jsonl")
        expected = {(cid, t.id, i) for t in uc.split(split) for i in range(config["trials"][split])}
        observed = {(e.harness, e.task_id, e.trial) for e in episodes}
        if len(episodes) != len(expected) or observed != expected:
            raise ValueError(f"{folder}: missing, duplicate or unexpected episode")
        groups[cid, group] = uc.grade(episodes)
    return groups


def print_candidate(
    uc: UseCase,
    config: dict[str, Any],
    groups: dict[Runs, list[Grade]],
    summaries: dict[Runs, dict[str, Any]],
    row: dict[str, Any],
) -> None:
    """The recorded decision about one candidate next to the decision of the current rule."""
    cid, parent = row["id"], row["parent"]
    label = f"Candidate {int(cid)} against parent {parent}"
    if row["decision"] in ("invalid", "error"):
        print(f"\n{label}\nRecorded {row['decision']}: {'; '.join(row['reasons'])}")
        return
    validated = (cid, "val") in groups
    if config["screen"] or not validated:
        before, after = summaries[parent, "dev"]["success"], summaries[cid, "dev"]["success"]
        if not validated or after <= before:
            print(f"\n{label}\nScreened on development ({before:.3f} to {after:.3f}).")
            return
    base, candidate = groups[parent, "val"], groups[cid, "val"]
    decision = _compare(uc, config, base, candidate)
    print(f"\n{label}\n{comparison(decision)}")

    base_rates, rates = task_rates(base), task_rates(candidate)
    diffs = [rates[t] - base_rates[t] for t in base_rates]
    base_tasks, tasks = by_task(base), by_task(candidate)
    base_runs = [[g.passed for g in base_tasks[t]] for t in base_rates]
    runs = [[g.passed for g in tasks[t]] for t in base_rates]
    broken = sum(
        _fisher_loss(b, c) <= 1 - config["level"] for b, c in zip(base_runs, runs, strict=True)
    )
    better, worse = len(decision.better), len(decision.worse)
    print(
        f"Recorded: {row['decision']}. Current rule: {decision.decision}."
        f" {better} better, {worse} worse; largest task loss {max(0, -min(diffs)):.2f},"
        f" broken tasks {broken}; permutation p = {run_permutation_test(base_runs, runs):.3g};"
        f" sign test p = {sign_test(better, worse):.3f},"
        f" Wilcoxon p = {wilcoxon_test(diffs):.3f}."
    )


def print_test(
    uc: UseCase, config: dict[str, Any], groups: dict[Runs, list[Grade]], final: str
) -> None:
    """The test runs of the starting and the final harness, and what still fails."""
    if final != "000":
        decision = _compare(uc, config, groups["000", "test"], groups[final, "test"])
        print(f"\nTest\n{comparison(decision)}")

    tested = [cid for cid, group in groups if group == "test"]
    print(f"\nTest runs passed by request type (start, {final})")
    for tag in sorted({t.tags[0] for t in uc.split("test")}):
        ids = {t.id for t in uc.split("test") if t.tags[0] == tag}
        counts = []
        for cid in tested:
            selected = [g for g in groups[cid, "test"] if g.episode.task_id in ids]
            counts.append(f"{sum(g.passed for g in selected)}/{len(selected)}")
        print(f"{tag}: {', '.join(counts)}")
    print(f"\nDevelopment tasks still failing in the recorded final harness ({final}):")
    print("\n".join(sorted(failures(groups[final, "dev"]))) or "(none)")


def _compare(
    uc: UseCase, config: dict[str, Any], base: list[Grade], candidate: list[Grade]
) -> Comparison:
    """The step rule of the campaign, at the campaign's level."""
    return compare(uc, base, candidate, step=True, level=config["level"])


if __name__ == "__main__":
    main(*sys.argv[1:2])
