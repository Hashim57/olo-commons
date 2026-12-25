# The Zeus lab: experiments on a Mac, releases in the cloud

Two places train Zeus, with different jobs.

| | Cloud (`zeus/cloud/`) | Lab (`zeus/lab/`) |
|---|---|---|
| Runs on | a rented A100 on Modal | an Apple Silicon Mac's own GPU (MLX) |
| When | Monday, Wednesday, Friday | at most once a night, only when the Mac is idle and plugged in |
| Trains | the released model: Mistral 7B at full precision | small models (0.5B and 1.5B, 4 bit) and recipe changes |
| Writes | `STATUS.md`, `BEST.json`, the scorecard, Cloudflare | one result file on the `lab` branch, nothing else |
| Cost | about 3 US dollars a run | electricity |

The lab exists to answer questions cheaply before a cloud run is spent on them: does a higher learning rate help, how much accuracy does a model a third of the size keep, how much do two runs of the same recipe differ. A lab result is never a release. When an experiment looks better, the recipe is run again in the cloud and measured there before anything changes.

**Status: written on 25 December 2026 and not yet run on a Mac.** The choosing, recording and clean-up logic is tested (`zeus/tests/test_lab.py`); the shell script, and pausing a training run while the Mac is in use, still need their first real night.

## What stays on the Mac, and what does not

Everything the lab writes is inside `~/zeus-lab`. After every run, whatever happened to it, the lab deletes the adapters and checkpoints, the dataset files (rebuilt from the live Commons each run) and every cached base model except the one just used, and it trims its logs. What remains is the repo clone, the Python environment and one base model: about 1 to 2 GB with the models in the current plan. A run does not start with less than 20 GB free.

The training examples are not stored anywhere new: they are built from the Commons (Supabase) and the gold files in this repo at the start of each run. Results go to GitHub (the `lab` branch).

## Why the Mac stays usable

The older Mac set-up (`zeus/mac/`) was retired because training slowed the laptop down. The lab is built around that:

- it starts only between the hours in the config (default midnight to 07:00), on mains power, after 15 minutes without a key press or pointer move, and at most once a day;
- if someone starts using the Mac, or it goes onto battery, training pauses and resumes after five quiet minutes;
- a run stops after 150 minutes of training, and is recorded as stopped, not as a result.

The Mac has to be switched on, awake and online for a run to happen. With the lid closed a laptop sleeps, and no run starts.

## Install, settings, removal

```
bash zeus/lab/install.sh        # once; prints the chip, memory and free space it found
bash zeus/lab/uninstall.sh      # stops it; add --delete-data to remove ~/zeus-lab too
```

Results are pushed with the GitHub sign-in stored in the Mac's keychain; the installer prints the one command that stores it. No secret is written by the lab.

To run one now, whatever the hour and even if a run already happened today, first bring the lab's clone up to date and then start it by hand (it still needs mains power and free disk, and it does not pause while you use the Mac, because you started it):

```
cd ~/zeus-lab/olo-commons && git fetch -q --depth 1 origin main && git reset -q --hard FETCH_HEAD && bash zeus/lab/zeus-lab.sh --now
```

On a Mac with less than 12 GB of memory every experiment runs with batch size 1 and at most 1,536 tokens, and rows longer than that are left out rather than cut (the trainer's `--skip-over-length`). The first run, on an 8 GB M2 on 25 December 2026, was killed by macOS at batch 2 and 3,072 tokens. A result that could not be uploaded (no network at the end of a run) is pushed at the next call, tried three times a minute apart.

Settings are `KEY=value` lines in `~/zeus-lab/config`: `HOURS` (for example `0-7` or `22-6`), `MIN_IDLE_MIN`, `MIN_FREE_GB`, `MAX_MINUTES`, `PAUSE_WHEN_ACTIVE` (1 or 0). Logs: `~/zeus-lab/lab.log` (one line per event) and `~/zeus-lab/run.log` (the last run).

The lab runs the code on `main`, from its own clone. That is the same trust as the cloud workflow: whatever is merged to `main` is what runs.

## The plan and the results

`plan.json` lists the experiments in order. The lab runs the first one this Mac has the memory for and has not finished; when all are done it repeats them with a new seed (`qwen15-baseline-r2`), which measures how much the same recipe varies from run to run. Add an experiment by adding a line and merging.

Each result is `results/<date>-<name>.json` on the `lab` branch: the recipe, the chip and memory (no machine name or user), the commit it trained from, the dataset counts, and `eval.json` and `train_summary.json` exactly as the trainer wrote them. A failed or stopped run records its status and the end of its log, and no numbers. Lab scores are measured on the frozen eval split with the first 200 examples, so they compare with each other and not with the cloud scorecard.
