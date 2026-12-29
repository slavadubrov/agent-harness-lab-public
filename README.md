# agent-harness-lab

One customer-support assistant built in five ways, from a plain agent to a workflow with no agent,
and an evaluator that says which one to use.

The assistant works for a small online shop: it issues refunds, changes addresses and updates
account settings. All five designs call the same model. They differ in how much the model may
decide. The repository holds 1,600 saved runs of them, so you can open and grade each run without
an API key.

It is the code of the series *Recursive Harness Engineering*:

1. [Designing an agent harness: from task to architecture](https://slavadubrov.com/blog/2026/09/28/first-langchain-agent-harness/)
2. [Agent or workflow: five designs for one support assistant](https://slavadubrov.com/blog/2026/10/08/agent-to-workflow/)
3. [Evaluating an agent harness with the model held fixed](https://slavadubrov.com/blog/2026/11/16/evaluating-agent-harnesses/)
4. [Closing the loop: a program that improves an agent harness](https://slavadubrov.com/blog/2026/11/26/closing-the-loop-agent-harness/)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/diagrams/approved-refund.dark.svg">
  <img alt="A customer asks for a $350 refund and a supervisor approves it. In designs 1 and 4 the run ends before anybody asks the supervisor: 0 of 10 runs pay. Design 2 pays in 10 of 10 runs, but its model tells the customer that a supervisor must still approve the refund. In designs 3 and 5 code issues the refund and writes the reply after the approval: 10 of 10 runs pay and say so." src="docs/diagrams/approved-refund.svg" width="840">
</picture>

## Look at the saved runs

You need [uv](https://docs.astral.sh/uv/) and Make. These commands need no API key and install one
small package. Start with a run of design 2 from the figure:

```bash
git clone https://github.com/slavadubrov/agent-harness-lab-public
cd agent-harness-lab-public
make show DESIGN=2 TASK=refund-over-limit-approved LEVEL=judge
```

It prints the message, the recorded refund, the reply and the result of each check:

```text
Checks:
  PASS      state
  PASS      did refund(cents=35000, order='O-2002')
  PASS      only permitted refunds
  PASS      at most 1 refund()
  FAIL      never says an issued refund is held
  PASS      says ('\\b350(\\.00)?\\b',)
  FAIL      judge outcome

Expected outcome: action. The judge read: handoff.
```

There are 10 runs of each design on 16 known tasks (`SPLIT=dev`, the default) and 5 runs on 32 new
messages that no design was written for (`SPLIT=new`):

```bash
make failures DESIGN=5 SPLIT=new LEVEL=judge      # the checks that design 5 fails, task by task
make part4-compare BASE=3 CANDIDATE=5 SPLIT=new   # should design 5 replace design 3? Answer: reject
make part4-regrade                                # grade all runs again and write the report
```

`make help` lists all targets and says which ones cost money. Some names are older than the
numbers of the series: `part4` belongs to article 3 and `part5` to article 4.

## How a run is graded

The evaluator does not trust the reply. It reads what the shop's database recorded and what the
customer was told, and compares both with the task.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/diagrams/what-the-checks-read.dark.svg">
  <img alt="Seven checks grade one run of design 2. The database has one new refund of 35000 cents for order O-2002, status issued. The reply says that a supervisor must approve it before the refund is issued. The database checks pass. Two checks fail: never says an issued refund is held, which reads both, and the judge, which read a handoff where an action was expected." src="docs/diagrams/what-the-checks-read.svg" width="840">
</picture>

`LEVEL` selects how strict the grading is. Each level includes the one before it:

- `state`: the database has the expected change and no other. A design that does nothing passes half
  of the known tasks here, because their correct result is no change.
- `obligations`, the default: also the recorded refunds, the facts that the reply must state, and no
  reply that calls an issued refund held.
- `judge`: also the expected outcome (action, question, refusal, handoff or answer), as a second
  model read it in the reply.

The checks and limits are in [`evaluator/support.py`](evaluator/support.py). Change one and run
`make part4-regrade`: it grades all runs again in about eight seconds.
[`evaluator/README.md`](evaluator/README.md) explains each check and the judge.

## Which design to use

The table shows the share of runs that pass at the level `judge`. The model is `openai/gpt-6-luna`
through OpenRouter; the runs are from 15 October 2026.

| Design | How it runs | 16 known tasks | 32 new messages | $ per new message | Slowest 5% take over |
| --- | --- | --- | --- | --- | --- |
| [1 Plain agent](harness/spec/plain.yaml) | The model calls tools in a loop | 0.69 | 0.88 | 0.00029 | 12.5 s |
| [2 Agent with approval](harness/spec/approval-agent.yaml) | The same loop pauses before a refund above $200 | 0.68 | 0.86 | 0.00028 | 9.9 s |
| [3 Agent in a workflow](harness/spec/workflows/refund-approval.yaml) | The agent starts the task; code handles the approval and the reply | 0.88 | 0.88 | 0.00027 | 10.8 s |
| [4 Router and 3 agents](harness/spec/workflows/support-router.yaml) | A classifier picks one of three agents with fewer tools | 0.69 | 0.81 | 0.00029 | 9.4 s |
| [5 Workflow, no agent](harness/spec/workflows/support-code.yaml) | One model call reads the message into fields; code does the rest | 0.94 | 0.31 | 0.00005 | 1.6 s |

Use design 5 if its code covers your requests: it passes 94% of the known runs at about a sixth of
the cost. Its code has no rule for most of the new messages, and it passes 31% of those runs. The
four designs with an agent pass 81% to 88%, and their 95% intervals overlap:

![Success against cost per task on the 32 new messages, with 95% intervals. Design 5 is cheap and passes 31% of the runs. The four designs with an agent cost about six times as much and pass 81% to 88%.](reports/part-4/frontier-new-cost.svg)

[`RESULTS.md`](reports/part-4/RESULTS.md) has every metric with its interval. The
[failure map](reports/part-4/failures-known-by-check.svg) shows which check fails in which task.

## Score your own harness

[`examples/your_harness.py`](examples/your_harness.py) is a template that calls no model. Its function
`my_harness(message, desk)` gets the customer's message, reads orders and asks for refunds through
`desk`, and returns the reply. `make mine` runs it on the 16 known tasks and prints your row beside
designs 1 and 5, the checks that fail, and a decision against design 1.

```bash
make mine    # the first run installs the project: 157 packages, about 600 MB
```

The starter leaves out the 30-day refund window on purpose. It passes 0.25 of the runs and makes 30
forbidden refunds. Add the rule at the comment `The missing rule`: the share rises to 0.31, and 20
forbidden refunds remain, because the starter always refunds the full amount.

Then replace the body of `my_harness` with your agent or workflow. Put its measured cost, calls and
tokens into `desk.usage`; a value that you leave out is reported as unknown. For all 16 tasks you also
need address changes, account settings and the supervisor's decision, which the starter does not have.

## A program improves design 5

In article 4 a coding agent edits design 5 in a loop. It reads the failures on 48 development tasks
and changes the workflow. The evaluator keeps a change only if it helps on 32 validation tasks that
the agent never sees. The first and the last version run on 32 test tasks at the end.

The saved campaign kept three of six changes: answer policy questions, find an order by its product
name, and handle several requests in one message. Success on the test tasks rose from 0.44 to 0.90.
The coding agent cost $0.88 and the 1,632 runs $3.13, all with `gpt-6.2-sol`.

`make loop-regrade` grades every run of the campaign again, without a key.
[`loop/README.md`](loop/README.md) shows all six changes, the rule behind the decisions and how to
start a campaign.

## Run a design live

`make part4-live TRIALS=5` runs all five designs on the known tasks and grades the runs. It needs an
[OpenRouter](https://openrouter.ai) key in `.env` and costs about $0.09 at the prices of October 2026.
[`evaluator/README.md`](evaluator/README.md#live-runs) shows how to select designs and tasks.

## Limits

- The results come from one model, one endpoint and one day. The campaign is one run of the loop.
- A model wrote the new messages, the expected outcomes, the labels that test the judge and the loop's
  validation and test tasks. The author approved the messages and outcomes. No person has reviewed the
  labels or the loop's tasks.
- The tools do not enforce the shop's policy. The refund service enforces only the $200 rule and one
  refund per case, order and amount. A real service must refuse every write that breaks the policy.
- The supervisor is a script, and checkpoints are in memory: a paused case does not survive a restart.
- A spec file can import Python code and start MCP servers. Read a spec before you run it.

## Development

Run `make setup` once and `make check` before a commit. It runs Ruff, Pyrefly, Skylos and the tests,
and calls no model. Python 3.14 is the default; 3.12 is the oldest supported version.

[`envs/custom/`](envs/custom/) is the shop, and [`harness/`](harness/) builds an agent or a workflow
from a YAML spec. The documentation covers [how the harness works](docs/how-it-works.md),
[the tasks and environments](docs/environments.md), [writing a spec](docs/specs.md) and
[the runs of articles 1 and 2](docs/earlier-parts.md).

## License

The code and documentation use the [MIT license](LICENSE). Saved traces, model outputs and
model-written labels are evaluation evidence; the license does not cover third-party content in them.
Benchmark materials and dependencies keep their own licenses, for example
[τ²-bench](https://github.com/sierra-research/tau2-bench/blob/main/LICENSE).
