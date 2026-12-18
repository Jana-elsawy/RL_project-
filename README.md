# RL tile selection for Sentinel-2 built-up mapping

A reinforcement-learning agent that decides which tiles of a large satellite image get a more
expensive full-resolution segmentation, under a budget. A cheap coarse U-Net (40 m) covers every
tile; the agent picks the tiles whose re-analysis with a fine U-Net (10 m) is worth the cost; the
output is a merged built-up map (fine where picked, coarse elsewhere).

Study area: the polygon in `RL-project.geojson` (about 377.6 km², Greater Cairo / Giza, UTM zone 36N).
Data: Sentinel-2 L2A 2021 median composite (5 bands, 7 clear dates) and ESA WorldCover 2021 (the labels).
Track: Engineer. Design notes and the scientific assessment: [docs/project_understanding_report.md](docs/project_understanding_report.md).

## Result, stated plainly

On the held-out test blocks (5 windows, 186 tiles, 76 km²; evaluated once, 5 agent seeds):

| merged-map F1 | 10 % of tiles | 25 % | 50 % |
|---|---|---|---|
| coarse U-Net only (no fine tiles) | 0.781 | | |
| random tiles | 0.784 | 0.791 | 0.802 |
| rank by coarse-model uncertainty | 0.785 | 0.793 | **0.807** |
| ridge regression to predict the gain | 0.786 | 0.792 | 0.805 |
| one-step REINFORCE (Uzkent-style) | 0.786 | 0.793 | 0.804 |
| **Double DQN (this work)** | 0.786 ± 0.001 | 0.793 ± 0.002 | 0.801 ± 0.002 |
| oracle (knows the true gains) | 0.795 | 0.805 | 0.809 |
| fine U-Net on every tile | 0.819 | | |

- Running the fine model everywhere gains +0.038 F1 over the coarse model; that is all a selection policy can recover.
- **The DQN does not beat simple baselines.** At 10 % and 25 % it is within seed spread of the best non-RL method;
  at 50 % it is below the uncertainty heuristic. It recovers 13 / 30 / 51 % of the coarse-to-fine gap.
- It does stop early at the 50 % budget (86 of 93 allowed tiles) at slightly lower F1.
- Why (post-hoc check on the test tables, nothing was tuned on it): a few tiles hold most of the gain (the best 25 %
  hold 72 % of it), but the cheap per-tile features barely predict *which* tiles. Within-window rank correlation
  with the true gain is +0.27 for the coarse model's uncertainty and about 0 for the spectral indices and for the
  ridge regression (+0.01). NDBI is also misleading in this arid scene (AUC 0.28 for built-up vs bare soil).
- The agent learned from only **190 distinct tiles** (the validation blocks; see below). More areas would be the first fix.
- The efficiency premise is weak at this scale: the fine U-Net costs about 21 ms per tile on a laptop CPU, so a full
  scan of the 186 test tiles takes about 4 s. Selection would matter for much larger areas or a far costlier fine model.
- Labels are ESA WorldCover (a satellite-derived product), not hand-drawn ground truth, and there is one study area.

Full numbers, per-seed results, figures and the DQN's chosen tiles: [docs/results/](docs/results/).

## Run the web demo (what the Docker image does)

The submitted image is a **web** project: it starts a server on port 8000 and keeps running. No arguments, no login, no network.

```bash
docker run --rm -p 8000:8000 <image>          # then open http://localhost:8000
```

The page shows the held-out test area (186 tiles, 76 km²) as a true-colour Sentinel-2 map with the tile grid on top. Pick a
selection policy (random, NDBI, low NDVI, coarse-model uncertainty, ridge ranker, one-step REINFORCE, the Double DQN, or the
oracle) and a budget (5-60 % of tiles); the page marks the tiles that policy sends to the fine U-Net, draws the merged built-up
map next to the reference, the coarse and the fine-everywhere maps, and compares all eight policies at that budget with a verdict
computed from the numbers. Hovering over a tile shows the cheap features the policies see and, for explanation only, the gain
the fine model really brings there.

- **Port / health path:** 8000, `/healthz` (HTTP 200 as soon as the server is up, even while the models are still loading;
  the page shows its loading stage). `/api/status`, `/api/info`, `/api/run?budget=0.25` and `/layer/<name>.png` feed the page.
- **Start-up:** the two U-Nets' predictions are computed once at image build time (36 MB inside the image), so the container only
  loads them and the agents. Nothing is trained and nothing is downloaded at run time; the server never writes outside `/tmp`.
- **Same numbers as the batch run:** the demo calls the same evaluation code as `src/run.py`. At 10/25/50 % its F1 for every policy
  except Random matches `docs/results/results.csv` to within 0.00001. Random differs by up to 0.0025 because the batch run carries
  its random-number state from one budget to the next while the demo starts every budget from the same seeds.
- **The batch evaluation** (the earlier kind-`batch` run) is still in the same image:
  `docker run --rm --entrypoint python <image> /app/src/run.py --data /data --out /out` (about 1 minute; writes `summary.md`,
  `metrics.json`, `results.csv`, `figures/` and `selected_tiles_dqn_25pct.csv` to `/out`).

If `/data` holds a `study_area.npz` with the layout written by `scripts/pack_data.py`, the demo uses it (and computes the two
U-Net predictions at start-up, which takes longer); otherwise it uses the baked-in study area. See
[docs/submission_metadata.md](docs/submission_metadata.md) for the exact build, test and push commands from the course
submission rules.

The packed study-area file (`assets/study_area.npz`, 66 MB) is stored in the repository as 14 parts
(`assets/study_area.npz.part00` to `part13`), because a single push of it timed out on a slow connection. Join them
before building the image yourself: `cat assets/study_area.npz.part* > assets/study_area.npz` (Windows:
`copy /b assets\study_area.npz.part* assets\study_area.npz`). The `build-image` GitHub Actions workflow does this itself,
builds the image on a Linux runner and runs the graders' restricted test on every pull request into `main`.

**Verified (web image, 1.79 GB, `linux/amd64`, built on the 4-core, 8 GB-RAM development PC):** started with the graders' web flags
(`--read-only`, `--tmpfs /tmp`, `--cap-drop ALL`, `--security-opt no-new-privileges`, 4 CPUs, 8 GB, user `runner`, port published on
127.0.0.1, empty `/data`, empty `/out`) it answered `/healthz` with HTTP 200 after 10-22 s in every run (limit 120 s), reported
"healthy" to Docker, served every page, layer and API endpoint, wrote nothing to `/out` and logged no errors. The demo was fully
loaded after 42 s and 94 s on two runs, but after 470 s on a third, when the host had under 1 GB of free RAM (Docker Desktop VM
limited to 3.8 GB, a browser and an editor open): the page then shows its loading stage for several minutes. With the 4 cores and
8 GB the course rules specify, expect the fast case. On a GitHub Actions runner (Ubuntu, same flags) the web image answered `/healthz` after 1 s, was fully loaded after 3 s,
served every page and layer, matched `docs/results/results.csv` (largest F1 difference 0.00033, the Random policy) and the batch
evaluation from the same image ran in 8 s: the `build-image` workflow passed on the pull request. The earlier batch-entrypoint
image had also passed the graders' batch test (exit 0, `results.csv` identical) on a runner and on this PC (122-317 s).

Without Docker (Windows):

```powershell
python -m venv .venv
.venv\Scripts\python -m pip install -r requirements.txt --extra-index-url https://download.pytorch.org/whl/cpu
.venv\Scripts\python src\run.py --data sample_data --out sample_out
```

`/data` may be empty. If it holds a `study_area.npz` with the layout written by `scripts/pack_data.py`, that is used;
otherwise the baked-in study area is.

## Pipeline and how to reproduce it

| Step | Script | Notes |
|---|---|---|
| 1. Download imagery and labels | `scripts/download_data.py` | Planetary Computer, free, about 35 min; offline step, never run in the container |
| 2. Check the data | `scripts/validate_data.py` | grid, landmarks, registration, saturation, index separability |
| 3. Spatial block split | `scripts/make_splits.py` | 8x8-tile blocks (5.12 km), 2-tile buffer, val and test blocks never touch |
| 4. Coarse and fine U-Nets | `scripts/train_unet.py --level coarse` / `--level fine --base 8 --patch 96 --steps 900` | trained on train blocks only; about 13 and 32 min on 4 CPU cores |
| 5. Scene tables (features, gains) | `scripts/build_scenes.py` | |
| 6. Agents | `scripts/train_agents.py` | 5 seeds of DQN and of the one-step baseline, ridge ranker; about 5 min per seed |
| 7. Pack data for the image | `scripts/pack_data.py` | writes `assets/study_area.npz` (gitignored, 66 MB) |
| 8. Evaluate | `src/run.py` | about 50 s |

Run them from VS Code through the launch configurations in `.vscode/launch.json`. `pytest -q` runs the 86 unit tests.

### Leakage control

- Three roles, disjoint in space: **train** blocks fit the U-Nets; **val** blocks (never seen by the U-Nets, so their
  predictions are honest) train the agent and the ridge baseline; **test** blocks are used once for the numbers above.
- Whole 5.12 km blocks are assigned; a 1.28 km buffer around val and test is dropped from train.
- Normalisation statistics come from training pixels only. Labels never enter an agent's observation (tested).
- Train-block tiles are not used for the agent: in-sample U-Net predictions would shrink the coarse-to-fine gap.

## MDP

One episode is one 8x8-tile window. Action: pick an uninspected valid tile for fine analysis, or stop (masked
actions are rejected). Observation: 14 cheap per-tile features (mean and std of NDVI, NDBI, NDWI, BSI, MNDWI from
40 m data; coarse mean probability and confidence; tile row and column), which tiles were inspected, what inspection
revealed (the fine model's built-up share), and the remaining budget. Reward for inspecting tile i: `g_i - lambda`,
with `g_i = (dTP_i - alpha*dFP_i) / G` and lambda = 0.002; stopping early or running out of budget adds
`-beta * sum(g_i - lambda)` over the uninspected tiles with `g_i > lambda` (beta = 0.5). Agent: Double DQN with a
permutation-equivariant per-tile Q-network and a stop output, 1,500 episodes per seed.

## Layout

```
src/web_app.py   web demo (container entrypoint)  src/rltiles/   library: features, env, agents, U-Net, scoring
src/run.py       batch evaluation                src/web/       the demo's page (one self-contained HTML file)
scripts/         offline pipeline steps          tests/         86 unit tests
models/          trained weights (3 MB)          docs/          report, results, logs, figures
Dockerfile, requirements-docker.txt              .vscode/       run and debug configurations
```

## Honest limits

One study area, 190 tiles for the agent, 186 for the test, labels from a product rather than people, a fine
model trained from scratch (no pretrained encoder), and a first-principles reward whose constants (lambda, beta)
were set from the validation gain distribution and not tuned. The result above is a negative one for RL on this data
and is reported as measured.

## AI assistance

Claude (Anthropic) wrote most of the code, tests and documentation in this repository under the team's direction;
the team chose the problem, the design and the study area, and is responsible for the results.
