# Cases

Cases are organized first by physical problem and then by study topic:

```text
cases/<physical-problem>/
├── mesh/
├── studies/<topic>/*.yaml
└── runs/
```

Each study YAML is a complete `femx-cfd` case that can be validated and run on
its own. Study topics describe the question being investigated, such as
`forward`, `linear-solver`, or `envar`; they are not tied to one implementation
package or solver backend.

The source `.geo` files and study YAML files are tracked. Generated meshes and
run outputs are local artifacts and are ignored by Git.

Pass the exact YAML file to the project scripts, for example:

```bash
bash scripts/local/verify.sh \
  cases/2d-cavity/studies/forward/re1000-resolve-cuda.yaml
bash scripts/local/run.sh \
  cases/2d-cavity/studies/linear-solver/re100-collect.yaml 1
```
