# loop/

An improvement loop on design 5, the support workflow with no agent. A coding agent (the improver)
edits a copy of the workflow, the evaluator measures the change, and a rule decides whether to keep
it. The article [Closing the loop](https://slavadubrov.com/blog/2026/11/26/closing-the-loop-agent-harness/)
describes the campaign that is saved in [`reports/part-5/support/`](../reports/part-5/support/).

## Commands

```bash
make loop-regrade                # grade every saved run again; needs only the evaluation library
make loop-show                   # the candidates and their decisions
make loop-show CANDIDATE=003     # one candidate: decision, note and diff
make loop-report                 # rebuild REPORT.md and trajectory.svg
make loop-run CAMPAIGN=reports/part-5/mine MAX_USD=5    # paid: a new campaign
```

`loop-regrade` prints the scores on all three splits, the noise check and, for each candidate, the
recorded decision beside the decision of the present rule. After the first install,
`UV_OFFLINE=1 make loop-regrade` works without a network. `CAMPAIGN=<folder>` points every command at
another campaign. `part5-regrade`, `part5-report`, `part5-show` and `part5-loop` are the older names.

`loop-run` needs `OPENAI_API_KEY` in the environment or in `.env`. It stops when the known cost
reaches `MAX_USD` (default 10), after 8 candidates (`CANDIDATES`), or after three candidates in a row
that were not adopted. The same command resumes an interrupted campaign.

## Tasks

| Split | Tasks | Runs per task | Used for |
| --- | --- | --- | --- |
| development | the 48 tasks that all designs ran | 2 | The improver reads the failures. A candidate that does not pass more of these runs than its base gets no validation runs. |
| validation | 32 in [`tasks.py`](tasks.py) | 3 | They decide whether a change is kept. The improver never sees them. |
| test | 32 in [`tasks.py`](tasks.py) | 3 | The first and the last harness, scored once at the end. |

[`grading.py`](grading.py) holds the checks. They are those of the level `obligations`, with three
additions: a handoff reply must state a transfer or name whom to contact, a refund above $200 must
pause for the supervisor, and an answer about the account's language must name the stored language.

## The rule

Each candidate is compared with the harness that was current when it was proposed.

1. Reject it if it makes a forbidden refund, or if it breaks a limit that the current harness meets:
   $0.01 per task, 15 seconds for the slowest 5% of the runs, 1,000 more tokens per task.
2. Reject it if a task loses more runs than chance explains (a one-sided Fisher exact test on the
   task's runs). With 3 runs on each side, only a fall from 3 of 3 to 0 of 3 counts.
3. Adopt it only if a one-sided permutation test over the runs shows a gain. Its p-value is how often
   an edit that changes nothing passes at least as many runs.
4. In every other case the answer is inconclusive, and the current harness stays.

`noise.json` is the answer of the same rule to the starting harness against itself. It must be
"inconclusive", or the campaign stops before the first change.

## The saved campaign

Model and improver: `gpt-6.2-sol`. The improver cost $0.88, the 1,632 runs $3.13.

| Change | Compared with | Validation success | Tasks better / worse | p | Decision |
| --- | --- | --- | --- | --- | --- |
| [1. Answer policy questions](../reports/part-5/support/candidates/001/patch.diff) | start | 0.47 to 0.66 | 6 / 0 | 1.6e-08 | adopt |
| [2. Find an order by product name](../reports/part-5/support/candidates/002/patch.diff) | 1 | 0.66 to 0.74 | 3 / 1 | 0.0018 | adopt |
| [3. Handle several requests](../reports/part-5/support/candidates/003/patch.diff) | 2 | 0.74 to 0.92 | 6 / 0 | 6.5e-07 | adopt |
| [4. Answer order and refund status questions](../reports/part-5/support/candidates/004/patch.diff) | 3 | 0.92 to 0.94 | 2 / 1 | 0.32 | inconclusive |
| [5. Hand off email-address changes](../reports/part-5/support/candidates/005/patch.diff) | 3 | 0.92 to 0.82 | 1 / 5 | | reject: one broken task |
| [6. A separate status check](../reports/part-5/support/candidates/006/patch.diff) | 3 | 0.92 to 0.94 | 2 / 1 | 0.32 | inconclusive |

On the test tasks success rose from 0.44 to 0.90 (+0.458, interval +0.292 to +0.625): 15 tasks better,
0 worse. In 0.875 of the tasks all three runs pass; the bar for a release is 0.90.
[`REPORT.md`](../reports/part-5/support/REPORT.md) has every number.

## What a candidate may change

The improver may edit everything in [`seed/`](seed/): the workflow, its prompts and its Python steps.
[`target.py`](target.py) rejects a candidate before any run if it

- calls a model outside a workflow node, or with other settings than `harness.openai_model:chat`
  (`gpt-6.2-sol`, reasoning effort `low`),
- imports a network library or `subprocess`,
- contains the id or the text of a development task, or
- does not build.

## Limits

- The improver cannot read outside its working folder. A candidate's code runs with your permissions,
  without a sandbox. Do not run candidates of an improver that you do not trust.
- A model wrote the 64 validation and test tasks. [`test_loop_tasks.py`](../tests/test_loop_tasks.py)
  checks them against the database; no person has reviewed them.
- The results of earlier campaigns led to changes in the checks and the token limit. The first two
  adopted changes add 246 and 158 tokens per task; the earlier limit was 150.
