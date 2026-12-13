# AGENTS.md

This file provides guidance to AI coding agents when working with code in this repository.

## Project Overview

LogStreamGC deletes CloudWatch log streams after their retention period has passed, as both a CLI and a Lambda.
A stream is judged by its last event, falling back to creation time only for a stream that never received one.

## Development Commands

- `cargo clippy --all-targets -- -D warnings` - lint as CI does
- `pre-commit run --all-files` - the commit gate, including `terraform fmt`/`validate`

CI builds and tests on `ubuntu-24.04-arm` against `aarch64-unknown-linux-musl`; to reproduce that locally use
`cargo build --release --target aarch64-unknown-linux-musl` (needs `musl-tools` and the target installed).
Terraform is never *applied* by CI.

The Terraform check is deliberately absent from `on.push.paths`. That filter gates the *whole* workflow, and `package`/`deploy` are gated only by `if: github.event_name == 'push'` — listing `.tf` there would make a Terraform-only push to `main` deploy the Lambda. The `pull_request` trigger has no path filter, so the check still runs on every PR, which is where it gates.

## Conventions

- `Config::default()` in `src/lib.rs` and the clap `default_value` strings in `src/main.rs` are hand-synchronized.
  Changing a default in one file requires changing it in the other; both carry a comment saying so.
- `Config` is public with public fields, so `gc_log_streams` calls `Config::normalize()` to clamp every limit before
  use — including `retention_multiplier`, where a non-positive or non-finite value would put the cutoff at or after
  today and delete every stream in the group. Add new clamping there rather than relying on clap's validators, which
  only cover the CLI path.
- The `lambda` binary name is load-bearing: the shared `lambda-package.yml` workflow copies
  `target/<target>/release/lambda` to `bootstrap`.

## Terraform

Terraform uses per-region workspaces. Source the matching env script (`. env-<region>`) to set the region and select
the workspace before running `terraform`.

The function, its execution role and log group, its errors alarm (one per region) and the GitHub deploy role come from the
[`lambda-utils`](https://github.com/jluszcz/lambda-utils) Terraform module; only this function's own policies and
triggers are declared here. The deploy role trusts `refs/heads/main` only, so a workflow on any other branch cannot
assume it. The alarm mails the account's `alarms` SNS topic, which lives in the AmazonWebServices repo.
