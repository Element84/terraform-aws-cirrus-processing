# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](http://semver.org/spec/v2.0.0.html).

## Unreleased

### Added

### Changed

### Fixed

### Removed

## [1.0.0] - 2026-04-29

### Added

- Processing components split into a standalone module, separate from the cirrus core module; ties into an existing cirrus core deployment via SSM parameter store.
- Integration testing harness with multiple suites for end-to-end validation of all components (feeder source through workflow execution, with DLQ polling). Covers a wide range of config permutations. Runs on CI or locally. See `integration-testing/`.
- Primary resources (EC2 instances, lambdas, state machines, roles, etc.) are now tagged with their associated feeder / compute / workflow name for easier discovery.
- `yaml-def-loader` utility module for YAML definition rendering, replacing inline handling. Power users can bypass it and target feeder, compute, and workflow modules directly via HCL.

### Changed

- Task infrastructure is now specific to a single workflow; task definitions live inside the workflow definition. The tasks modules are now submodules of the workflow module.
- `task-batch-compute` renamed to `compute` for brevity and consistency with `feeder` / `workflow`.
- Task configs (now part of workflow config) must be either `lambda` or `batch`, not both.
- IAM roles now use complete names (with truncation + unique hash suffix for lengthy names) instead of auto-generated suffixes, improving discoverability.
- YAML definition template variables now use `builtin.` namespace for all Cirrus SSM deployment parameters / builtin values.
- Template variable object structure is no longer enforced; users can choose their own schemas.
- Task and workflow `role_statements` now supports multiple conditions.

### Fixed

- Various edge cases from certain configuration combinations as revealed by the integration testing suite.

### Removed

- `typed-definitions` module, no longer needed due to reduced complexity.
- SSM parameter support in YAML definitions; the new deployment model supports injecting dynamic values directly.
- Support for referencing existing compute environments and/or job queues from compute resources; the new deployment model makes it simpler to create compute externally and pass params into workflows.
