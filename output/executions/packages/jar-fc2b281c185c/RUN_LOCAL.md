# Run the reviewed author analysis

From the repository root, restore the checked inputs and stage the native plan.

```sh
python3 scripts/materialize_execution_inputs.py --package-id jar-fc2b281c185c --verify-archive
python3 scripts/prepare_author_replay.py jar-fc2b281c185c
```

MATLAB stages require the operator authorization described in the [README](../../../../README.md).
