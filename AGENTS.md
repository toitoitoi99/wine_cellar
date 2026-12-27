# Wine Cellar development

## One issue, one session

- Use `gh issue list --state open`, `gh pr list` and `git worktree list` before starting. Create a `task` issue if needed. Keep the scope and acceptance checks on the issue. This repository is public: never post personal cellars, label photos, credentials, device identifiers or signing material.
- Keep `main` clean. Never switch, reset, stash, clean or build in another session's checkout. A checkout on `wip/*` is reserved for its owner; its changes are **not** in new tasks. Coordinate dependencies before working on overlapping features. Never publish a mixed working tree.
- From the clean main checkout, run `python3 tools/cellar.py start 12` (replace 12 with the open issue number). Requires Git, authenticated GitHub CLI, Python 3 and Xcode with an iPhone simulator runtime. The command prints the new folder, next to the primary clone under `<clone>-worktrees/task-12`. Open the new session there. Work only on `task/12`, based on freshly fetched `origin/main`. If claimed, contact the owner; do not share the worktree.
- Agree on one owner before touching shared project settings, signing, entitlements or version numbers. For SwiftData or CloudKit changes label the issue `schema`, check other open schema tasks and serialize them. Preserve installed stores, external photos and compatibility with previous versions. Test upgrades on synthetic data. Do not deploy schemas or release builds as part of a feature task.

## In the task checkout

- Run only the relevant tests, for example `python3 tools/cellar.py test WineCellarTests/BottlePersistenceTests WineCellarUITests/CellarBrowseTests`. Pass one or more XCTest selectors. For UI changes also run `python3 tools/cellar.py run` and inspect the app in Simulator. The wrapper uses the shared WineCellar scheme, a dedicated simulator UDID and this worktree's ignored `DerivedData/`. Use the printed UDID, never a generic `booted` destination or a global simulator shutdown.
- Keep the task simulator signed out. Debug previews use a local temporary store scoped to the simulator. Use synthetic data only. UI tests that write data must set `app.launchEnvironment["CELLAR_TEST_STORE"] = UUID().uuidString` before launch. In-memory SwiftData tests must specify `cloudKitDatabase: .none`. Account checks may exercise the real configuration without writing records. Never install on a personal phone without explicit authorization.

## Integrate and retire

- Commit only your task. Push with `git push -u origin HEAD` from its branch. Open a PR against `main`, linking `Closes #12`, scope, actual checks and data impact. Never push to `main` or bypass the rules. Review and resolve discussion before merging.
- Xcode Cloud runs Wine Cellar CI on PRs targeting `main` and pushes to `main`. Wait for the latest commit's build and tests to pass. For storage changes, also run `python3 tools/cellar.py test WineCellarTests/StoreUpgradeTests` locally. Keep historical fixture schemas frozen; add coverage for new migration paths rather than updating the old model to match the app.
- Integrate one PR at a time. Fetch `origin` and bring the latest `origin/main` into the task before merging; resolve overlaps with their owners, rerun affected checks and push any updates. Squash merge only when authorized. No automatic release.
- Once merged, run `python3 tools/cellar.py dispose` **inside the task** to delete only its dedicated simulator and disposable records. Check for remaining work, leave the directory, then `git worktree remove <task-path>` from main. Never force removal. Fast-forward the clean checkout with `git pull --ff-only origin main`.
