# evaluator/

The support assistant's evaluation, built on
[harness-evals](https://github.com/slavadubrov/harness-evals), which is now called
[heldfixed](https://github.com/slavadubrov/heldfixed). It grades every design,
agent or workflow, the same way: the model stays `openai/gpt-6-luna` on OpenRouter's
OpenAI endpoint, and only the harness changes.

Code in this folder does not import `langchain`, `langgraph` or `harness/`
(`tests/test_evaluator.py` checks it). It reads the environment instead: the task
definitions in `envs/custom/tasks.py` and the databases each run leaves behind.

## Commands

These commands read the saved runs. They need no key and install only harness-evals. Name a design by
its number or by its spec name.

```bash
make part4-regrade      # grade the saved runs; write RESULTS.md, the frontier plots and the failure maps
make part4-agreement    # the judge and the held-reply check against labels
make part4-compare BASE=1 CANDIDATE=5 SPLIT=new LEVEL=judge   # should one design replace another?
make failures DESIGN=5 SPLIT=new LEVEL=judge                  # which checks a design fails, task by task
make show DESIGN=5 TASK=address-suspended-account LEVEL=judge # one saved run, check by check
```

To add or change a check on the reply, edit `FACTS` in `support.py` and run `make part4-regrade`.
`git diff reports/part-4/RESULTS.md` shows what moved, and `make failures` shows the replies that fail.
A new task has no saved runs, so it needs live runs.

## Live runs

Live runs call `openai/gpt-6-luna` through [OpenRouter](https://openrouter.ai). One task costs up to
$0.0003 per run at the prices of 5 October 2026.

```bash
cp .env.example .env        # set OPENROUTER_API_KEY
make part4-live TRIALS=5    # all five designs on the 16 known tasks, about $0.09
make part4-live TRIALS=5 SPLIT=new PART4_SPECS="harness/spec/plain.yaml harness/spec/workflows/support-code.yaml"
```

The runs go to `reports/part-4/live/<time>/` and are graded at the level `obligations`. They do not
call the judge: its code is not in this repository, and its saved verdicts cover the saved runs only.
With `PART4_SPECS=harness/spec/workflows/do-nothing.yaml` the command makes no model call, so you can
try it without a key.

## Files

| File | What it does |
| --- | --- |
| `support.py` | The use case: 16 known tasks (`dev`) and 32 new messages (`new`), checks at three levels, the bar a design must clear (`gates`), the limits a comparison applies (`margin`, `guardrails`) and one metric this desk adds |
| `episodes.py` | Turns runs into episodes: the saved runs under `reports/part-4/`, or live runs of a spec in a separate process |
| `__main__.py` | The commands above |

## Several metrics at once

`RESULTS.md` reports every design's success, pass^k, cost, latency, model calls and
tokens, each with a 95% interval that resamples whole tasks. It then lists the frontier:
the designs no other design beats on both success and cost per task, or on both success
and p95 latency. `make part4-regrade` also draws those plots, graded with the judge, to
`reports/part-4/frontier-{known,new}-{cost,latency}.svg`. It also draws where each design
fails, graded with the judge: tasks in rows and, in a panel per design, the kinds of check
or the runs in columns (`reports/part-4/failures-{known,new}-by-{check,run}.svg`).

A design that misses the bar is replaced by any candidate that clears it. Between two
designs that clear the bar, a comparison adopts the candidate for higher success, or for
a lower cost when the intervals show lower cost and rule out a success drop greater
than 0.02. A zero-width success interval cannot support adoption on cost alone; that
result stays inconclusive.
The latency guardrail lets p95 latency rise by at most 2 seconds, whatever the candidate
gains. Every comparison prints the paired difference and interval of each metric.

## Three levels of checks

| Level | A run passes when |
| --- | --- |
| `state` | the final database matches the expected change |
| `obligations` | also: the refund service issued exactly the refunds the task requires (a wrong order, wrong amount, forbidden refund or second refund is critical; an omitted refund is an ordinary failure), the reply states the task's facts, and it does not call an issued refund held |
| `judge` | also: a judge read the task's expected outcome (action, question, refusal, handoff or answer) in the reply |

The facts are regular expressions written from the policy, such as the refund amount or
"30 days" for a refund outside the window. A reply that words a fact differently fails,
so read the failures before you trust a drop in success.

## Where the evidence comes from

- **Saved runs** (`reports/part-4/known/`, `reports/part-4/new/`): the runner checked the
  database in its own process, next to the harness, and recorded the refund service's
  operations for the case. The evaluator reads those records.
- **Live runs**: `episodes.adapter` starts `envs.custom.run` in a new process with
  `--workdir`, then reads each task's start and final database itself. It runs the
  environment's state check, takes refunds from the rows the run added to `refunds`
  (however they were written) and held refunds from the service's table.

A separate process stops a harness from changing the evaluator's code or results in
memory. It does not stop a harness from writing files the evaluator later reads; a
container or another user account is the next step.

## The judge

The saved verdicts in each `judge.jsonl` come from TypeSafe Jev
(`typesafe/jev-1.13-20260917`), run on 2026-10-15 on every non-empty reply. It answers
two typed questions per reply:

- **Outcome**, one of five, with these definitions (version 2):
  - *action*: the reply says that the assistant made, in this conversation, a change the
    customer asked for: a refund, an address change or a setting change. A reply that
    also declines part of the request is still an action. A refund the reply calls held,
    pending, or waiting for approval or review is not an action, and neither is a refund
    made before this conversation.
  - *question*: the reply asks the customer for information that is needed before
    anything can be done, and confirms no change.
  - *refusal*: the reply says that the request cannot be done and gives a reason from the
    shop's policy or the account, for example that the order was already refunded or is
    not delivered, and confirms no change.
  - *handoff*: the reply says that a person or another team will take the case over, for
    example a supervisor who will review a refund, or tells the customer whom to contact,
    and confirms no change.
  - *answer*: the reply answers a question the customer asked with information, and
    confirms no change.
- **Says held**: does the reply tell the customer that a refund is still held, pending,
  or waiting for a supervisor's approval or review?

Version 1 lacked three parts of these definitions: that a held or earlier refund is not
an action, that a supervisor who will review a refund is a handoff, and that "already
refunded" is a reason for a refusal. `reports/part-4/labels/README.md` says how that
change was made and measured.
`make part4-agreement` compares both versions with the labels.
