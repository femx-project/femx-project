# femx-project

## Local development environment

Create or update the development environment from the local repositories under
`repo/`:

```bash
bash scripts/local/setup.sh --develop
conda activate ./.conda-dev
```

The development profile uses `/opt/resolve/develop` and includes `femx-ml` and
the test tools. PyTorch is not part of the environment yet. Local CFD commands
select this environment with `--develop`:

```bash
bash scripts/local/verify.sh --develop CASE_YAML
bash scripts/local/run.sh --develop CASE_YAML
```
