# Run the reviewed author analysis

From the repository root, restore the checked inputs and stage the native plan.

```sh
python3 scripts/materialize_execution_inputs.py --package-id jar-5e3f248fa491 --verify-archive
python3 scripts/prepare_author_replay.py jar-5e3f248fa491
```

MATLAB stages require the operator authorization described in the [README](../../../../README.md).
