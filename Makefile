# Needs uv. `make help` lists the targets and says which ones need an API key.
SHELL := /bin/bash
UV ?= uv
PY := $(UV) run --locked python
# Saved runs need only the evaluation library, so these commands do not install the project.
EVALS ?= git+https://github.com/slavadubrov/harness-evals@9fa22b61bcff489b1538f49128b785131ea662d9
OFFLINE := $(UV) run --no-project --with "$(EVALS)" python -m

.DEFAULT_GOAL := help
.PHONY: help setup format lint types scan test check show failures part4-compare part4-agreement \
	part4-regrade loop-regrade loop-show loop-report saved-campaign mine part4-live loop-run \
	a1-custom a1-custom-matrix a1-tau3 a1-tau3-matrix tau3-data report a2-custom a2-matrix \
	a2-routes report-a2 part5-regrade part5-report part5-show part5-loop

help: ## List the targets
	@awk 'BEGIN {FS = ":.*## "} /^# ---- / {gsub(/^# -+ | -+$$/, ""); print "\n" $$0} \
		/^[a-z0-9_-]+:.*## / {printf "  %-17s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

# ---- Checks --------------------------------------------------------------------

setup: ## Install the locked dependencies: 157 packages, about 600 MB
	$(UV) sync --locked --group loop

format: ## Sort imports, apply safe fixes, format
	$(UV) run --locked ruff check --fix .
	$(UV) run --locked ruff format .

lint: ## Ruff
	$(UV) run --locked ruff check .
	$(UV) run --locked ruff format --check .

types: ## Pyrefly
	$(UV) run --locked --group loop pyrefly check

scan: ## Skylos: secrets, security findings, vulnerable dependencies
	SKYLOS_NO_TELEMETRY=1 $(UV) run --locked skylos . -a --gate --no-upload --no-clipboard --format concise

test: ## Unit tests; they call no model
	$(UV) run --locked --group loop pytest -q

check: lint types scan test ## lint, types, scan and test; run it before a commit

# ---- Saved runs: no key, one small package. Options: SPLIT=new LEVEL=judge -------

# DESIGN, BASE and CANDIDATE take a number from 0 to 5 or a spec name. SPLIT is dev (the known
# tasks) or new, LEVEL is state, obligations or judge; part4-live takes SPLIT too.
SPLIT ?= dev
LEVEL ?= obligations
RUN ?= 1

show: ## One run, check by check: DESIGN=2 TASK=refund-over-limit-approved [RUN=1]
	$(OFFLINE) evaluator show $(DESIGN) $(TASK) --run $(RUN) --split $(SPLIT) --level $(LEVEL)

failures: ## The checks a design fails, task by task: DESIGN=5
	$(OFFLINE) evaluator failures $(DESIGN) --split $(SPLIT) --level $(LEVEL)

part4-compare: ## Should one design replace another? BASE=3 CANDIDATE=5
	$(OFFLINE) evaluator compare $(BASE) $(CANDIDATE) --split $(SPLIT) --level $(LEVEL)

part4-agreement: ## The judge and the held-reply check against 60 labelled replies
	$(OFFLINE) evaluator agreement

part4-regrade: ## Grade all saved runs again; writes reports/part-4/RESULTS.md and its plots
	$(OFFLINE) evaluator regrade

# CAMPAIGN points the loop targets at another folder.
CAMPAIGN ?= reports/part-5/support

loop-regrade: saved-campaign ## Grade the saved improvement campaign again
	$(OFFLINE) loop.regrade '$(CAMPAIGN)'

saved-campaign:
	@test -f '$(CAMPAIGN)/campaign.json' || { echo "No campaign in $(CAMPAIGN). The saved campaign is in reports/part-5/support"; exit 1; }

# ---- Project environment, no key: installs what `make setup` installs ------------

mine: ## Score the function in examples/your_harness.py on the 16 known tasks
	$(PY) -m examples.your_harness

loop-show: saved-campaign ## The candidates of the campaign, or one with its diff: [CANDIDATE=003]
	$(UV) run --locked --group loop harness-loop show - '$(CAMPAIGN)' $(CANDIDATE)

loop-report: saved-campaign ## Rebuild the campaign's REPORT.md and trajectory.svg
	$(UV) run --locked --group loop harness-loop report loop.target:TARGET '$(CAMPAIGN)'

report: ## Rebuild reports/article-a1/README.md and versions.json
	$(PY) scripts/report_a1.py

report-a2: ## Rebuild reports/article-a2/README.md
	$(PY) scripts/report_a2.py

# ---- Paid: OPENROUTER_API_KEY in .env or in the environment ----------------------

SPEC ?= harness/spec/base.yaml
A1_SPECS := harness/spec/base.yaml harness/spec/plain.yaml harness/spec/glm-5.3-flash.yaml harness/spec/mimo-v2.6-flash.yaml
A2_SPECS := harness/spec/plain.yaml harness/spec/approval-agent.yaml harness/spec/workflows/refund-approval.yaml harness/spec/workflows/support-router.yaml harness/spec/workflows/support-code.yaml
PART4_SPECS ?= $(A2_SPECS)
TRIALS ?= 5

part4-live: ## New runs of designs, graded: [TRIALS=5] [PART4_SPECS="<spec files>"] [SPLIT=new]
	$(PY) -m evaluator live --trials $(TRIALS) --split $(SPLIT) $(PART4_SPECS)

a1-custom: ## The first 12 support tasks with one agent: [SPEC=harness/spec/plain.yaml]
	$(PY) -m envs.custom.run --suite a1 --spec $(SPEC)
	$(PY) scripts/report_a1.py

a1-custom-matrix: ## The same tasks with the four specs of the first article
	@for s in $(A1_SPECS); do $(PY) -m envs.custom.run --suite a1 --spec $$s || exit 1; done
	$(PY) scripts/report_a1.py

a2-custom: ## All 16 known tasks with one design: SPEC=harness/spec/workflows/support-code.yaml
	$(PY) -m envs.custom.run --suite a2 --spec $(SPEC)
	$(PY) scripts/report_a2.py

a2-matrix: ## The same tasks with all five designs
	@for s in $(A2_SPECS); do $(PY) -m envs.custom.run --suite a2 --spec $$s || exit 1; done
	$(PY) scripts/report_a2.py

a2-routes: ## Score both routers on 25 labelled requests
	$(PY) -m envs.custom.route_eval --spec harness/spec/workflows/support-router.yaml
	$(PY) -m envs.custom.route_eval --spec harness/spec/workflows/support-router-clarify.yaml
	$(PY) scripts/report_a2.py

# The spec path goes in through sys.argv, never into the Python source.
SPEC_PY = $(UV) run --quiet python -c "import sys; from harness.spec import load_spec; s = load_spec(sys.argv[1]); print($(1))" '$(SPEC)'
SPEC_NAME = $(shell $(call SPEC_PY,s.name))
TAU2_COMMIT := b7ea9074c1cba482b30687fecdb5c8425fd6f619
TAU2_DIR := .cache/tau2-bench
export TAU2_DATA_DIR := $(CURDIR)/$(TAU2_DIR)/data
# User simulator: a small model through OpenRouter (litellm), pinned to the OpenAI endpoint.
USER_LLM ?= openrouter/openai/gpt-6-luna
USER_LLM_ARGS ?= {"extra_body":{"provider":{"order":["openai"],"allow_fallbacks":false}}}
TAU3_CONCURRENCY ?= 4

a1-tau3: tau3-data ## Eight τ³-bench retail tasks with one agent: [SPEC=harness/spec/plain.yaml]
	$(eval NAME := $(SPEC_NAME))
	$(if $(NAME),,$(error could not read the spec name from $(SPEC)))
	$(eval IDS := $(shell $(UV) run --quiet python -m envs.tau3.subset))
	$(eval SAVE := a1-retail-$(NAME))
	$(eval TRACES := build/tau3/$(NAME)/traces.jsonl)
	rm -rf "$(TAU2_DATA_DIR)/simulations/$(SAVE)" "build/tau3/$(NAME)"
	$(UV) run python -m envs.tau3.cli run --domain retail --agent langchain_harness \
	  --agent-llm "$$($(call SPEC_PY,s.model.id))" \
	  --agent-llm-args '{"spec":"$(SPEC)","trace_path":"$(TRACES)"}' \
	  --user-llm $(USER_LLM) --user-llm-args '$(USER_LLM_ARGS)' \
	  --task-split-name test --task-ids $(IDS) --num-trials 1 \
	  --max-concurrency $(TAU3_CONCURRENCY) --max-steps 100 --save-to $(SAVE) --log-level ERROR
	$(UV) run python -m envs.tau3.collect --save-to $(SAVE) --traces $(TRACES) --spec $(SPEC) \
	  --out reports/article-a1/tau3/$(NAME) --user-llm $(USER_LLM) \
	  --command "tau2 run --domain retail --agent langchain_harness --task-split-name test --task-ids $(IDS) --num-trials 1 --user-llm $(USER_LLM)"
	$(UV) run python scripts/report_a1.py

a1-tau3-matrix: ## The same tasks with base.yaml and plain.yaml
	$(MAKE) a1-tau3 SPEC=harness/spec/base.yaml
	$(MAKE) a1-tau3 SPEC=harness/spec/plain.yaml

# Sparse checkout of the tau2 data the retail runs need, at the pinned commit.
tau3-data:
	@if [ "$$(git -C $(TAU2_DIR) rev-parse HEAD 2>/dev/null)" != "$(TAU2_COMMIT)" ]; then \
	  rm -rf $(TAU2_DIR) && git init -q $(TAU2_DIR) && \
	  git -C $(TAU2_DIR) remote add origin https://github.com/sierra-research/tau2-bench.git && \
	  git -C $(TAU2_DIR) sparse-checkout set --no-cone data/tau2/domains/retail data/tau2/user_simulator && \
	  git -C $(TAU2_DIR) fetch -q --depth 1 --filter=blob:none origin $(TAU2_COMMIT) && \
	  git -C $(TAU2_DIR) checkout -q FETCH_HEAD; \
	fi
	@echo "tau2 data at $(TAU2_DIR) ($$(git -C $(TAU2_DIR) rev-parse --short HEAD))"

# ---- Paid: OPENAI_API_KEY in .env or in the environment --------------------------

CANDIDATES ?= 8
IMPROVER ?= gpt-6.2-sol
LOOP_TRIALS ?= dev=2,val=3,test=3
MAX_USD ?= 10

loop-run: ## Run or resume a campaign: CAMPAIGN=<folder> [CANDIDATES=8] [MAX_USD=10]
	$(UV) run --locked --group loop harness-loop run loop.target:TARGET $(CAMPAIGN) --max-candidates $(CANDIDATES) \
		--backend openai --max-usd $(MAX_USD) --model $(IMPROVER) --trials $(LOOP_TRIALS)

# Earlier names of the loop targets.
part5-regrade part5-report part5-show: part5-%: loop-%
part5-loop: loop-run
