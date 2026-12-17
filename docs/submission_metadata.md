# Submission: image build, test, push and metadata

Follows `Untitled document (1).pdf` (GitHub Container Registry, kind `batch`) and `project-submission (1).pdf`
(Docker Hub, `dsai402-2627-<team-name>:final`). The two PDFs name different registries: confirm which one your
instructor wants. The image is the same either way; only the tag and the login differ.

## Requirements and where the project meets them

| Rule | How |
|---|---|
| `docker run <image>` with no arguments | `ENTRYPOINT ["python", "/app/src/run.py", "--data", "/data", "--out", "/out"]` |
| CPU only, 4 cores, 8 GB, under 5 minutes | CPU torch build; measured about 50 s on 4 cores, well under 1 GB of RAM for the scene |
| Reads only `/data`, tolerates it empty | uses `/data/study_area.npz` if present, otherwise the baked-in study area, and prints which |
| Writes only to `/out` | results, figures and CSVs under `/out`; all caches redirected to `/tmp` |
| Read-only root, non-root, no network | user `runner` (uid 10001); `HOME`, `MPLCONFIGDIR`, `TORCH_HOME` etc. point to `/tmp`; nothing is downloaded |
| Weights and data baked in, pinned versions, fixed seed | `models/` and `assets/` copied to `/app`; `requirements-docker.txt` pins every package; seed 0 |
| Image contains code, weights, README | `src/`, `scripts/`, `tests/`, `models/`, `README.md`, `docs/` |
| Under about 5 GB, linux/amd64 | slim base plus CPU torch, expected about 1.5 GB |
| Exits 0 and `/out` not empty | exit 0 on success; on failure writes `/out/error.txt` and exits 1 |

## Build and test (needs a working Docker engine)

```bash
python scripts/pack_data.py                    # creates assets/study_area.npz (needs data/ from the earlier steps)
mkdir -p sample_data sample_out && chmod 777 sample_out
docker build --platform linux/amd64 -t ghcr.io/<github-user-lowercase>/proj-gNN:submission .
docker run --rm --network none \
  --read-only --tmpfs /tmp:rw,size=2g,exec,mode=1777 \
  --cap-drop ALL --security-opt no-new-privileges \
  --memory 8g --cpus 4 \
  -v "$PWD/sample_data":/data:ro -v "$PWD/sample_out":/out:rw \
  ghcr.io/<github-user-lowercase>/proj-gNN:submission
echo "exit code: $?"
ls -lR sample_out
```

Expected: exit code 0, and `sample_out` holding `summary.md`, `metrics.json`, `results.csv`,
`selected_tiles_dqn_25pct.csv` and two PNGs in `figures/`. The same run without Docker is stored in
`docs/results/`; the container's numbers should match to three decimals (same CPU-only torch, same seed).

## Build and test on GitHub Actions (no local Docker needed)

The development PC had a very slow, unstable connection, so the image is built and tested on GitHub's runners with
`.github/workflows/build-image.yml`:

- It runs on every pull request into `main` and builds the image, runs it with the graders' flags (read-only root,
  no network, 4 CPUs, 8 GB, non-root), checks exit code 0, a non-empty `/out` and a wall time under 300 s, prints the
  result and uploads `sample_out` as an artifact (Actions run page, "container-test-output").
- Manual run: Actions > build-image > Run workflow. Enter your group id (lowercase, e.g. `g07`). Tick **push** to also
  push `ghcr.io/<owner>/proj-<group>:submission`. It logs in with the repository secret `GHCR_TOKEN` if you created one
  (a classic token with only `write:packages`), otherwise with the workflow's own token. A manual run needs the workflow
  to exist on `main`, so merge the pull request first.
- After a push: set the package to **Private**, add the teaching account with **Read** (Package settings, Manage access),
  note the `sha256` digest the push prints, and fill in the metadata form below.

## Push from your own machine (image owner only; never put the token in Git)

```bash
# token: classic, scope write:packages only (https://github.com/settings/tokens/new?scopes=write:packages)
cat ~/ghcr_token.txt | docker login ghcr.io -u <github-user> --password-stdin
docker push ghcr.io/<github-user-lowercase>/proj-gNN:submission     # note the sha256 digest it prints
```

Then keep the package **Private**, add the teaching account with the **Read** role (Package settings, Manage
access), re-pull by digest and run the test again. Docker Hub variant: tag `<user>/dsai402-2627-<team-name>:final`,
repository private, three instructors added as read collaborators.

## Metadata form (fill the bracketed items)

| Field | Answer |
|---|---|
| Group number | [gNN from the Moodle PDF] |
| Team members (name, ID) | [two students] |
| Project title | RL tile selection for Sentinel-2 built-up mapping over Greater Cairo |
| Image owner (GitHub username) | [owner] |
| Full image name | ghcr.io/[owner, lowercase]/proj-[gNN]:submission |
| Digest | [sha256:... printed by docker push] |
| Project kind | batch |
| Port / Health path / Login | n/a |
| GPU needed | no |
| Expected runtime | about 10-60 s on 4 cores with enough RAM: measured 11 s on a GitHub Actions runner (container, graders' flags) and 48 s natively on the 4-core Windows development PC (coarse U-Net 5 s, fine U-Net on the test tiles 9 s, 8 policies x 3 budgets x 5 seeds 8 s, plots). Inside Docker Desktop on that same PC (VM limited to 3.8 GB, host nearly out of memory) it took 317 s cold and 122 s warm, so on a memory-starved machine it can approach the 5-minute limit. |
| `batch-net` justification | n/a (no network needed; everything is baked in) |
| Hardware used for training | local Windows 10 PC, 4 CPU cores, no GPU: coarse U-Net 13 min, fine U-Net 32 min, agents about 5 min per seed (5 seeds), data download about 35 min |
| What to look at, and what lands in /out | The run prints merged-map F1/IoU/recall/precision for random, index, uncertainty, ridge, one-step REINFORCE, DQN and an oracle at 10/25/50 % of tiles, plus the coarse-only and full-scan references, on 5 held-out test windows (186 tiles, 76 km²). `/out/summary.md` has the tables and a verdict computed from the numbers; `figures/selection_map.png` shows the reference, coarse, DQN-merged and full-scan maps; `selected_tiles_dqn_25pct.csv` lists the DQN's chosen tiles (UTM 36N). Headline: fine everywhere gains +0.038 F1 over coarse only; the DQN recovers 13/30/51 % of that gap but is not better than the uncertainty heuristic or random-plus-uncertainty baselines. |
| What to try | n/a (batch) |
| AI assistance disclosure | Claude (Anthropic) wrote most of the code, tests and documentation under our direction. The problem, study area, design decisions and the interpretation of results are ours. [edit to match the course policy wording] |
