# Git Bare Repo + Worktrees: Private Notes + Public Code

## The Problem

You contribute to a public open-source project but need to maintain:
1. **Private notes** — personal documentation, admin notes, learnings, agent
   instructions — that should never reach GitHub
2. **Multiple feature branches** — tracked in your public fork
3. **Upstream tracking** — read-only copy of the original project for reference
4. **Sync across machines** — private notes versioned via git for push/pull
   between your computers

A regular git clone mixes all of these: one working tree, one `.git`, one set
of branches. Private files committed locally are just one `git push` away from
being public.

## The Solution: Nested Repos — Private Parent, Bare Public Child

```
~/project/                          # Private notes repo (separate git)
├── .git/                           # Private git — tracks README.LJ, notes, etc.
├── README.LJ                       # Personal admin notes (private)
├── LEARNINGS.md                    # Project learnings (private)
├── CLAUDE.md                       # Agent instructions (private)
└── github/                         # Public bare repo
    ├── .git/                       # Bare clone of YOUR fork on GitHub
    └── worktrees/
        ├── upstream-main/          # Track upstream/main (read-only)
        ├── fork-main/              # Track your fork's main (editable)
        ├── feature-a/              # Feature branch A
        └── feature-b/              # Feature branch B
```

### Why This Structure

| Concern | Where It Lives |
|---------|---------------|
| Private notes (never public) | `~/project/` — separate git repo, private remote |
| Public code (your fork) | `~/project/github/.git` — bare clone of GitHub fork |
| Working on feature A | `~/project/github/worktrees/feature-a/` — isolated worktree |
| Reading upstream code | `~/project/github/worktrees/upstream-main/` — read-only |
| Syncing private notes across machines | `git push/pull` in `~/project/` to private remote |

The key insight: **the parent directory's `.git` has nothing to do with the
public repo.** They are completely separate git repositories. The parent repo
tracks private files only. The bare repo under `github/` tracks public code
only. They never mix.

## Why a Bare Repo for the Public Part?

A bare repo (`git clone --bare`):
- Has **no working tree** — no files checked out at `~/project/github/` level
- **Can't accidentally commit** in the parent directory (there's nothing to
  `git add`)
- Is the **natural home for worktrees** — `git worktree add` creates working
  directories elsewhere while the bare repo is just the database
- Has a **clean mental model**: worktrees are where work happens; the bare
  repo is just the git database

## Setup Commands

### Step 1: Create the Private Notes Repo

```bash
cd ~/project
git init
git add README.LJ LEARNINGS.md CLAUDE.md
git commit -m "Initial private notes"
# Optional: add private remote for multi-machine sync
git remote add origin ljubomir@gigul2:project-notes
git push -u origin main
```

### Step 2: Create the Bare Public Repo

```bash
cd ~/project
mkdir -p github/worktrees
cd github
git clone --bare https://github.com/YOUR-USERNAME/YOUR-FORK.git .git
git --git-dir=.git remote add upstream https://github.com/UPSTREAM/UPSTREAM-REPO.git
git --git-dir=.git fetch upstream main
git --git-dir=.git fetch origin   # get all branches from your fork
```

### Step 3: Create Worktrees

```bash
cd ~/project/github

# Upstream main — read-only reference copy
git --git-dir=.git worktree add worktrees/upstream-main upstream/main

# Your fork's main — editable, can customize README
git --git-dir=.git worktree add worktrees/fork-main -b fork-main origin/main

# Existing feature branch from your fork
git --git-dir=.git worktree add worktrees/feature-a -b feature-a origin/feature-a

# New feature branch based on upstream
git --git-dir=.git worktree add worktrees/feature-b -b feature-b upstream/main
```

### Step 4: Update Fork's README (Optional but Recommended)

When your fork has multiple non-obvious branches, document them in the
fork's main-branch README:

```bash
cd ~/project/github/worktrees/fork-main
# Edit README.md to add at the top:
# > **Note:** This is a fork of [upstream/repo](...) with additional branches.
# > 1. `feature-a` — description
# > 2. `feature-b` — description

git add README.md
git commit -m "Document fork branches in README"
git push origin fork-main:main
```

## Daily Workflow

### Work on a Feature

```bash
cd ~/project/github/worktrees/feature-a
# ... edit, build, test ...
git add -A
git commit -m "Implement feature X"
git push origin feature-a
```

### Pull Latest Upstream

```bash
cd ~/project/github/worktrees/upstream-main
git fetch upstream
git reset --hard upstream/main
```

### Sync Private Notes Across Machines

```bash
cd ~/project
git add README.LJ
git commit -m "Update notes from macbook2"
git push gigul2 main
```

On another machine:
```bash
cd ~/project
git pull gigul2 main
```

### Create a New Feature Branch from Current Upstream

```bash
cd ~/project/github
git --git-dir=.git fetch upstream main
git --git-dir=.git worktree add worktrees/new-feature -b new-feature upstream/main
cd worktrees/new-feature
git push -u origin new-feature   # publish to your fork
```

## Worktree Management

```bash
# List all worktrees
cd ~/project/github
git --git-dir=.git worktree list

# Remove a worktree when done
git --git-dir=.git worktree remove worktrees/old-feature

# Move a worktree
git --git-dir=.git worktree move worktrees/old-name worktrees/new-name

# Repair worktrees after git operations
git --git-dir=.git worktree repair

# Prune stale worktree entries
git --git-dir=.git worktree prune
```

## What Goes in Private vs Public

| File | Private Repo (`~/project/`) | Public Worktrees (`github/worktrees/*`) |
|------|:---:|:---:|
| `README.LJ` — personal admin notes | ✅ | ❌ (never added) |
| `LEARNINGS.md` — project lessons | ✅ | ❌ (never added) |
| `CLAUDE.md` — agent instructions | ✅ | ❌ (never added) |
| Source code (`.c`, `.h`, `Makefile`) | ❌ | ✅ |
| Public `README.md` | ❌ | ✅ |
| Build artifacts (`.o`, `.so`) | ❌ | ❌ (gitignored) |

## `.gitignore` for the Private Repo

```gitignore
# The public repo — managed separately, not tracked here
github/

# Build artifacts that happen to land here
*.o
*.so
*.dylib
```

## Removing Private Files That Accidentally Landed in a Public Branch

Use BFG Repo-Cleaner:

```bash
cd ~/project/github
brew install bfg

# Delete a specific file from entire history
bfg --delete-files README.LJ .

# Cleanup
git reflog expire --expire=now --all
git gc --prune=now --aggressive

# Repair worktrees after history rewrite
git --git-dir=.git worktree repair

# Force push the cleaned branch
cd worktrees/affected-branch
git push origin affected-branch --force-with-lease
```

## Why Not Just Use `.gitignore` and One Repo?

Because `.gitignore` only prevents files from being *tracked*. It doesn't
prevent them from being accidentally `git add -f`'d or from existing in old
commits. And it doesn't solve the multi-repo problem: you need different
remotes, different `user.email`, and different branch structures for private
vs public.

## Why Not a Single Repo with Sparse Checkout?

Sparse checkout controls which files are *checked out*, not which commits
exist. Private commits would still be in the git history and could be pushed.
The dual-repo approach ensures private data never enters the public repo's
object database at all.

## Real-World Example

The DS4 project at `~/ds4/` uses exactly this structure:
- **Private**: `~/ds4/` with `README.LJ`, `LEARNINGS.md`, `CLAUDE.md`
- **Public**: `~/ds4/github/.git` (bare clone of `github.com/ljubomirj/ds4`)
- **Worktrees**: `upstream-main`, `fork-main`, `reap-compact`, `l26f-public`, `l26f-private`

See `~/.claude/skills/git-bare-repo-worktrees.md` for the detailed skill
template with all commands needed to recreate this structure for any project.

## Principles

1. **Complete separation** — private and public repos share no git objects
2. **Worktrees for isolation** — each branch has its own directory; no stash/checkout dance
3. **Bare repo as database** — the natural git model: one database, many working copies
4. **Parent for private** — the top-level directory is the private notes repo; public code lives *inside* it
5. **No accidental pushes** — private files literally don't exist in the public repo's object database
