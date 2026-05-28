# .bashrc Setups That Have Stood the Test of Time

Patterns from `~/.bashrc` (~4680 lines, maintained across 5+ machines over years)
that have proven durable and composable.

---

## 1. Githome: Dotfiles Under Git Without a `.git` in `$HOME`

### The Problem

You want to version-control dotfiles in `$HOME`, but you don't want a `.git/`
directory polluting the home directory, and you don't want every file under
`$HOME` tracked by default.

### The Solution: `git init --bare`

```bash
# One-time setup
git init --bare $HOME/.githome

# Disregard files by default — only track explicitly added files
githome config status.showUntrackedFiles no
```

### The Core Function

```bash
githome() { (cd "$HOME" && git --git-dir="$HOME"/.githome/ --work-tree="$HOME" "$@";) }
```

Key design decisions:
- **Function, not alias** — allows composition like `GIT=githome gilg` (the `GIT`
  env var is read by the `gi*` family below)
- **Subshell `(cd ...)`** — paths work independent of current directory; the
  `cd` doesn't pollute the caller's shell state

### Everyday Use

```bash
githome status
githome add .vimrc
githome commit -m "Add vimrc"
githome diff
githome log --oneline -10
```

### The `giho` Wrapper (with `set -x` for Visibility)

```bash
giho() { local -; set -x; githome "$@"; }
```

`local -` makes `set -x` local to the function scope — the caller's shell
doesn't have xtrace enabled after the function returns.

### Multi-Machine Sync

```bash
# Pull from another machine (assuming SSH access)
giho-fetch-gigul2()  { local -; set -x; githome fetch --tags "$@" gigul2 main:refs/remotes/gigul2/main; }
giho-merge-gigul2()  { local -; set -x; githome merge "$@" refs/remotes/gigul2/main; }
giho-push-gigul2()   { local -; set -x; githome push --follow-tags "$@" gigul2 main:refs/remotes/$(hostname -s)/main; }
```

### Machine-Specific Files via Symlinks

Git can't track symlinks as the files they point to. Workaround:
- Move the real file to a hostname-suffixed version: `.inputrc-gigul2`
- Symlink the generic name to it: `.inputrc → .inputrc-gigul2`
- Add the hostname-suffixed file to githome

```bash
# On gigul2:
mv .inputrc .inputrc-gigul2
ln -s .inputrc-gigul2 .inputrc
githome add .inputrc-gigul2
```

### Listing Managed Files

```bash
giho-ls() {
  (cd /
  githome ls-files | while read i; do
    echo -n "$(githome -c color.status=always status "$i" -s | sed "s#$i##")"
    echo -e "¬/$i¬\e[0;33m$(githome -c color.ui=always log -1 --format="%s" -- "$i")\e[0m"
  done
  ) | column -t -s¬
}
```

---

## 2. Function Composition: `codex-*` Using `cdx-e-*`

### The Pattern: Separate Argument Generation from Execution

Instead of hardcoding flags into every wrapper function, factor argument
generation into tiny single-purpose "evaluator" functions (`cdx-e-*`), then
compose them in higher-level wrappers.

### The Evaluators (Argument Generators)

```bash
cdx-e-arg()  { echo "-c model_reasoning_summary_format=experimental"; }
cdx-e-gpt()  { echo "-m gpt-5.5"; }
cdx-e-codex(){ echo "-m gpt-5.3-codex"; }
cdx-e-high() { echo '-c model_reasoning_effort="high"'; }
cdx-e-yolo() { echo "--dangerously-bypass-approvals-and-sandbox"; }
```

Each function `echo`s exactly one fragment. No side effects, no state.

### The Runner (Thin Shell)

```bash
codex-run() { { local -; set -x; } 2>/dev/null; codex "$@"; }
```

### The Composition Layer

```bash
codex-yolo()       { codex-run "$(cdx-e-arg)" "$(cdx-e-yolo)" "$@"; }
codex-yolo-high()  { codex-yolo "$(cdx-e-high)" "$@"; }
codex-high()       { codex-run "$(cdx-e-arg)" "$(cdx-e-high)" "$@"; }
codex-codex()      { codex-run "$(cdx-e-arg)" "$(cdx-e-codex)" "$@"; }
codex-gpt()        { codex-run "$(cdx-e-arg)" "$(cdx-e-gpt)" "$@"; }
```

### Why This Works

| Property | Benefit |
|----------|---------|
| **Single source of truth** | The `-m gpt-5.5` string lives in exactly one place |
| **Combinatorial explosion is free** | 4 evaluators → 6 composed functions, not 6× duplicated flags |
| **`echo` is a pure interface** | Evaluators can be tested independently: `cdx-e-high` → verify output |
| **Layers are thin** | Each function does one thing: generate args, run binary, or compose |
| **User args passthrough** | `"$@"` at each layer means `codex-gpt "refactor this"` Just Works |

### The Anti-Pattern (What This Avoids)

```bash
# BAD: duplicated flags, hard to update, easy to get out of sync
codex-yolo()       { codex -c model_reasoning_summary_format=experimental --dangerously-bypass-approvals-and-sandbox "$@"; }
codex-yolo-high()  { codex -c model_reasoning_summary_format=experimental --dangerously-bypass-approvals-and-sandbox -c model_reasoning_effort="high" "$@"; }
# ... model name changes → must edit N functions
```

---

## 3. `export_append` and `export_prepend`: Colon-Separated Path Manipulation

### The Problem

Adding directories to `PATH`, `LD_LIBRARY_PATH`, etc. naively leads to:
- Duplicate entries
- Wrong order (prepend for overrides, append for fallbacks)
- Empty entries from unset variables

### The Functions

```bash
export_append() {
    local p="$1"
    local pp=${!p}
    shift
    if [[ "$pp" == "" ]]; then
        pp="$1";
        shift
    fi
    for a in "$@"; do
        if [[ "$a" != "" && ! "$pp" =~ (^|:)"$a"(:|$) ]]; then
            pp="$pp:$a"
        fi
    done
    export ${p}="$pp"
}

export_prepend() {
    local p="$1"
    local pp=${!p}
    shift
    if [[ "$pp" == "" ]]; then
        pp="$1";
        shift
    fi
    for a in "$@"; do
        if [[ "$a" != "" && ! "$pp" =~ (^|:)"$a"(:|$) ]]; then
            pp="$a:$pp"
        fi
    done
    export ${p}="$pp"
}
```

### Key Design Points

1. **Uses indirect expansion** (`${!p}`) — `export_append PATH /foo` reads the
   *current* value of `$PATH` via the variable name stored in `p`
2. **Regex guard** `(^|:)"$a"(:|$)` — prevents duplicates. Matches the path
   fragment only at colon boundaries (or start/end of string), avoiding false
   matches like `/foo` matching `/foobar`
3. **Handles unset variables** — if `$pp` is empty, initializes from the first
   argument rather than prepending/appending to nothing
4. **Idempotent** — safe to call multiple times; duplicate entries are skipped

### Usage Examples

```bash
# Append (lower priority — fallback locations)
export_append PATH "/opt/mosek/$m/tools/platform/linux64x86/bin"
export_append LD_LIBRARY_PATH "/opt/mosek/$m/tools/platform/linux64x86/bin"

# Prepend (higher priority — override system defaults)
export_prepend PATH /opt/homebrew/bin
export_prepend PATH /opt/homebrew/sbin
export_prepend LD_LIBRARY_PATH "$HOME/usr/local/lib"

# Multiple directories in one call
export_prepend PATH "$HOME/usr/local/bin" "$HOME/bin" "."
```

### Why Not Just `PATH="/new:$PATH"`?

```bash
# Naive prepend — duplicates accumulate across shell reloads
PATH="/opt/homebrew/bin:$PATH"    # first source: /opt/homebrew/bin:/usr/bin:...
PATH="/opt/homebrew/bin:$PATH"    # second source: /opt/homebrew/bin:/opt/homebrew/bin:/usr/bin:...

# With export_prepend — idempotent
export_prepend PATH /opt/homebrew/bin   # always exactly one entry
```

---

## 4. Echo/Debug Patterns: Showing What's Happening

### Pattern A: `local -; set -x` — Scoped Trace for Functions

```bash
giho() { local -; set -x; githome "$@"; }
```

`local -` makes ALL subsequent `set` options local to the function. When the
function returns, the caller's shell options are restored automatically. No
need for manual `set +x` / `set -x` save/restore.

This is used on virtually every `gi*` function in `.bashrc` (~40+ occurrences).

### Pattern B: Subshell Trace Suppressing Stderr

```bash
codex-run() { { local -; set -x; } 2>/dev/null; codex "$@"; }
```

The `{ local -; set -x; } 2>/dev/null` block:
1. Enables xtrace locally
2. Redirects stderr of the `set -x` command itself to `/dev/null` (suppresses
   the "++ set -x" trace line that bash sometimes emits)
3. BUT the xtrace output from the actual command (`codex "$@"`) still goes to
   stderr as normal

This is a cosmetic refinement: the trace shows what's being executed without
the meta-noise of enabling trace itself.

### Pattern C: Argument Arrays with Inline Comments

From `~/llama.cpp/llama_server_qwen3.6-35b-a3b_macbook2.sh`:

```bash
SERVER_ARGS=(
    --model "$MODEL_FILE" --alias "$MODEL_ALIAS"
    --host "$BIND_HOST" --port "$BIND_PORT"
    --log-verbosity 4
    --gpu-layers all
    --ctx-size 1048576                               # 1M context
    --rope-scaling yarn --rope-freq-scale 0.25       # YARN for 4x extrapolation
    --temp 1 --top-k 20 --top-p 0.95 --min-p 0.00
    --repeat-penalty 1.0 --presence-penalty 1.5
    --flash-attn on --cache-type-k q8_0 --cache-type-v q8_0 --kv-unified
    --cache-prompt --cache-ram 16384 --cache-reuse 512 --batch-size 2048 --ubatch-size 512
    --mmap --mlock
    --threads 8 --threads-batch 8 --parallel 4
    --n-predict 65536
    --chat-template-file "$TEMPLATE_FILE"
    --reasoning on --reasoning-format deepseek
    --chat-template-kwargs '{"preserve_thinking":false}'
    --reasoning-budget 32768 --reasoning-budget-message 'Reasoning budget exhausted. Stop thinking and provide the best final answer now.'
    --jinja
    --spec-type ngram-mod --spec-ngram-mod-n-min 48 --spec-ngram-mod-n-max 64 --spec-ngram-mod-n-match 24
    --no-mmproj
)
```

**Why arrays over strings:**
- Whitespace in arguments is handled correctly (critical for
  `--reasoning-budget-message '...'`)
- Comments can be placed inline (bash arrays ignore `#` between elements)
- Each argument is a separate array element — no word-splitting bugs

**Why `set -x` for the invocation:**

```bash
set -x
"$SERVER_BIN" "${SERVER_ARGS[@]}" >"${LOG_DIR}/log-${MODEL_ALIAS}-ppid_$$.log" 2>&1 &
PID="$!"
set +x
```

- The xtrace output shows the **fully expanded command** — every variable,
  every argument, exactly as the shell sees it
- The log file captures stdout/stderr of the *server*, but the xtrace shows
  what was *invoked* — critical for debugging startup failures
- `$$` in the log filename gives the parent PID, so you can correlate the log
  with `ps` output

### Pattern D: The `gi*` Family — Every Git Wrapper Traces

```bash
gi()      { local -; set -x; ${GIT:-git} "$@"; }
gist()    { local -; set -x; ${GIT:-git} status "$@"; }
gidf()    { local -; set -x; ${GIT:-git} diff "$@"; }
gilg()    { local -; set -x; ${GIT:-git} log -C --name-status --pretty="%h %ae %ai : %s" "$@"; }
gicom()   { local -; set -x; ${GIT:-git} commit "$@"; }
gipu()    { local -; set -x; ${GIT:-git} push --follow-tags "$@"; }
```

The `GIT` env var allows swapping the git binary/directory:
```bash
GIT=githome gilg    # uses githome's git dir for log
GIT=git gilg        # uses standard git (default)
```

Every command's expansion is visible. When a git command fails
unexpectedly, the trace shows exactly which flags, refs, and paths
were passed — no guesswork.

---

## Why These Patterns Endure

| Pattern | Why It Lasts |
|---------|-------------|
| **githome** | Zero-cost abstraction over git. No new tool to learn. No daemon. |
| **cdx-e-* composition** | Combinatorial explosion handled by shell, not by copy-paste. |
| **export_append/prepend** | Solves a real annoyance (duplicate PATH entries) with 15 lines of bash. |
| **`local -; set -x`** | Debugging built into every wrapper. Zero runtime cost when not debugging. |
| **Argument arrays** | Prevents the #1 cause of shell script bugs: incorrect word splitting. |
