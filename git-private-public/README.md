# Git Private-Public: Dual `.git` Directories for Local + GitHub

## The Problem

You have a git repo that you want to:
1. Push to **GitHub** (public) with a clean history and appropriate author email
2. Push/pull between **local machines** (private) with machine-specific
   config, personal notes, and possibly keys/tokens that GitHub would reject
3. Keep the **same working tree** for both — no separate directories

Git can only have one `.git` directory at a time. But you can have two git
directories and symlink between them.

## The Solution: `.git-private` + `.git-public` + Symlink

```
~/dotfiles/
├── .git                  → .git-private    (symlink — default, most of the time)
├── .git-private/                            (versioned git dir — local/personal config)
│   ├── config            # user.email = ljubomir@macbook2, remote = gigul2:dotfiles
│   ├── hooks/            # custom hooks if any
│   └── ...
├── .git-public/                             (versioned git dir — GitHub-oriented config)
│   ├── config            # user.email = Ljubomir Josifovski@gmail.com, remote = github
│   └── ...
├── .gitignore            # ignore both .git-private and .git-public (they're separate)
└── README.md             # the working tree files (same for both)
```

## How It Works

### Default State: `.git → .git-private`

```bash
ls -l .git
# .git → .git-private
```

Git operations use the **private** config:
- `user.email = ljubomir@macbook2` (machine-specific)
- `remote origin = ljubomir@gigul2:dotfiles` (SSH to local server)
- Can contain personal README.XX files with notes, command stanzas,
  keys, and tokens that should NEVER reach GitHub

### When Pushing to GitHub: `.git → .git-public`

```bash
# Switch to public git dir
ln -sfn .git-public .git

# Now git operations use the public config:
# user.email = Ljubomir Josifovski@gmail.com
# remote origin = git@github.com:ljubomirj/dotfiles.git

git push origin main

# Switch back
ln -sfn .git-private .git
```

### What Goes Where

| Content | `.git-private` | `.git-public` |
|---------|:---:|:---:|
| Source files (README.md, configs, scripts) | ✅ | ✅ |
| Personal notes with keys/tokens (README.XX) | ✅ | ❌ (gitignored or not added) |
| Machine-specific author email | ✅ | ❌ |
| GitHub-appropriate author email | ❌ | ✅ |
| SSH remote to local server | ✅ | ❌ |
| GitHub remote (`git@github.com:...`) | ❌ | ✅ |
| Git hooks | ✅ (local) | ✅ (CI-oriented) |

### Config Differences (Real Example)

**`.git-private/config`:**
```ini
[user]
   name = Ljubomir Josifovski
   email = ljubomir@macbook2
[remote "gigul2"]
   url = ljubomir@gigul2:dotfiles
   fetch = +refs/heads/*:refs/remotes/gigul2/*
```

**`.git-public/config`:**
```ini
[user]
   name = Ljubomir Josifovski
   email = Ljubomir Josifovski@gmail.com
[remote "origin"]
   url = git@github.com:ljubomirj/dotfiles.git
   fetch = +refs/heads/*:refs/remotes/origin/*
[remote "gigul2"]
   url = ljubomir@gigul2:dotfiles
   fetch = +refs/heads/*:refs/remotes/gugl2/*
```

Key difference: `user.email` and default `origin` remote.

## The `.gitignore`

```gitignore
*~
.viminfo
.*.s[wv]?
.git-public
.git-private
```

Both `.git-private/` and `.git-public/` are gitignored so they're never
tracked within each other. The actual `.git/` symlink is also effectively
ignored (git follows symlinks to the target).

## Versioning the Git Configs Themselves

Since `.git-private/` and `.git-public/` are actual directories (not
symlinks), you can add them to a separate tracking mechanism. The
configs inside them change rarely and record important setup decisions:

```bash
# These are NOT tracked by the main repo (they're gitignored)
# But you can version them separately for reference
cp .git-private/config dotfiles-git-private-config
cp .git-public/config dotfiles-git-public-config
# Add these copies to githome or a private repo
```

Alternatively, just keep them in the `githome` system (separate bare repo)
so the config history is preserved without polluting the working tree's git.

## Private Notes Pattern: `README.XX`

The working tree can contain files that are:
- **Tracked by `.git-private`** (committed locally, pushed to private remotes)
- **Not tracked by `.git-public`** (either `.gitignore`d or never `git add`ed
  when the public symlink is active)

GitHub will **reject pushes** that contain secrets (API keys, tokens) anyway —
this setup prevents those files from being in the public repo's index at all.

```bash
# With .git → .git-private:
echo "sk-abc123..." > README.XX
git add README.XX
git commit -m "personal notes with keys"
# This commit exists in .git-private but NOT in .git-public

# With .git → .git-public:
# README.XX is either .gitignored or simply never added
# git status shows it as untracked
git push origin main   # safe — README.XX not in the push
```

## Workflow

```bash
# Daily: private is default
# (symlink already pointing to .git-private)
git add README.md
git commit -m "update docs"
git push gigul2 main       # push to private server

# Occasional: push to GitHub
ln -sfn .git-public .git
git status                  # verify no private files staged
git push origin main        # push to GitHub
ln -sfn .git-private .git   # switch back
```

## How to Set Up (On a New Clone)

```bash
# Clone from GitHub first
git clone git@github.com:ljubomirj/dotfiles.git dotfiles-new
cd dotfiles-new

# Rename the default .git to .git-public
mv .git .git-public

# Create .git-private (could be a fresh init or cloned from private server)
git init --separate-git-dir=.git-private
# Or: git clone ljubomir@gigul2:dotfiles .git-private

# Set private as default
ln -sfn .git-private .git

# Verify
ls -l .git           # → .git-private
git remote -v        # shows private remotes
```

## Why Not Use Git Worktrees for This?

Worktrees share the same `.git` database — they can't have different
`user.email` or different remotes. The dual-directory pattern gives you
completely independent git configs while sharing one working tree.

## Caveats

1. **The working tree state is shared.** If you `git add` a file in private
   mode, it's staged in `.git-private/index`, not `.git-public/index`. But
   the file on disk is the same.
2. **Branch names can diverge.** `.git-private` might have commits on `main`
   that `.git-public` doesn't know about (because they involve private files).
   This is fine — the public repo just sees a "behind" state and you push
   only the public-appropriate commits.
3. **Don't switch the symlink mid-operation.** A rebase or merge that spans
   a symlink switch would be confusing. Switch when the working tree is clean.
4. **Shell prompt can show which git dir is active:**
   ```bash
   # In PROMPT_COMMAND or PS1:
   GIT_DIR_NAME=$(basename "$(readlink .git 2>/dev/null)" 2>/dev/null)
   # Shows "git-private" or "git-public"
   ```
