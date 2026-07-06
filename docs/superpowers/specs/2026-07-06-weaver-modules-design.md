# Context-Aware Weaver-Module Switching

## What

Extend the Telescope picker so it switches between **modules** of a package
(not just top-level pnpm packages) when the current directory is inside a
package laid out with a `src/modules/` directory (e.g. `apps/weaver`).

## Why

Weaver-style apps hold many sub-modules under `src/modules/<name>` with no
manifest and no `package.json` marker. Today the picker only navigates
top-level pnpm packages, so jumping between modules inside such an app means
manual `cd`. This adds that navigation without a new command to learn.

## Behavior

**Mode detection (at picker open).** Walk up from cwd to the nearest
`package.json`, bounded at the monorepo root. If that package contains
`src/modules/` (configurable via `module_dir`), open in **module mode**.
Otherwise open in **package mode** (current behavior, unchanged).

**Package mode.** Unchanged: lists pnpm workspace packages + root, selecting
one `cd`s into it.

**Module mode.**
- Lists immediate subdirectories of `<package>/src/modules`, reusing the
  existing `excluded_dirs` filter (skips `__tests__`, etc.).
- Display shows the module name; value is the module's path relative to the
  monorepo root, so the existing cd mechanism (`currentMonorepo .. "/" .. value`)
  works unchanged.
- First entry is a `⬆ packages` sentinel. Selecting it re-opens the picker in
  package mode (no directory change) so the user can jump to a different app.

**Generic, not hardcoded to "weaver".** Detection keys off the presence of
`src/modules` in the enclosing package, not the name. `module_dir` defaults to
`"src/modules"`.

```mermaid
flowchart TD
    A[Picker opens] --> B[Find nearest package.json up from cwd]
    B --> C{package has src/modules?}
    C -->|no| D[Package mode: pnpm packages + root]
    C -->|yes| E[Module mode: ⬆ packages + module dirs]
    E --> F{selection}
    F -->|⬆ packages| D
    F -->|a module| G[cd into src/modules/name]
    D -->|a package| H[cd into package]
```

## Code shape

- `utils.lua`: add `find_enclosing_package(start, monorepo_root)` and
  `list_modules(package_root, module_dir)` (returns module paths relative to
  monorepo root, excluded dirs filtered).
- `init.lua`: add `module_dir` config (default `"src/modules"`); add
  `resolve_picker_context()` returning `{ mode, entries }`.
- `lua/telescope/_extensions/pnpm_monorepo.lua`: source the entry list from
  `resolve_picker_context()`; entry_maker shows basename in module mode;
  `select_project` gains one branch for the `⬆ packages` sentinel that re-opens
  the picker in package mode.

## Out of scope (YAGNI)

- Combined package+module list.
- Per-package opt-out of module mode.
- A module manifest (none exists).
- A dedicated jump-to-app-root entry (`⬆ packages` covers it).

## Testing

Parameterized specs against a temp fixture tree (a weaver-style package, a
plain package, and the monorepo root):
- `find_enclosing_package`: cwd inside weaver → weaver root; cwd in a plain
  package → that package; cwd at root → nil/root.
- `list_modules`: returns module dirs, filters `excluded_dirs`, empty when no
  `src/modules`.

## Unresolved questions

None.
