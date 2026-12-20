#!/usr/bin/env bash
#
# bootstrap.sh — fresh-machine bootstrap for Nix/home-manager dotfiles.
#
# The heavy lifting is DECLARATIVE now. This script's whole job is to get Nix
# and the repo onto a new box, then hand off to `home-manager switch` — which
# writes every symlink the old bootstrap used to hand-wire, plus zsh, mise,
# oh-my-posh, and the CLI toolchain, all from the flake. Homebrew is a
# supporting actor (macOS only) for the few heavy / GUI things HM deliberately
# doesn't manage, and it runs LAST because Nix and brew don't depend on each
# other — so the reproducible core is fully working before any imperative
# brew step runs.
#
# Also the path for a non-NixOS Linux box (Raspberry Pi OS → the raspios
# profile): same Nix + home-manager flow, minus the macOS-only phases. NOT for
# a NixOS host: those provision via nixos-rebuild (see the linux-* host config
# under hosts/, reserved for M6+), not this script.

set -euo pipefail

REPO_URL="https://github.com/plongitudes/dotfiles.git"
DOTFILES="${HOME}/.dotfiles"
PROFILE_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles"
PROFILE_FILE="$PROFILE_DIR/profile"   # which flake profile this machine builds
# HM_CONFIG is chosen in phase 2.5 and persisted to $PROFILE_FILE — no machine
# identity is hardcoded here (this bootstrap is public).

# ── UI helpers ────────────────────────────────────────────────────────────
# Prompts and headings go through gum (charmbracelet) once it's available. It
# can't be there from the start: gum comes from Nix, and phases 0-2 are what
# install Nix and clone the repo. So every helper has a plain printf/read
# fallback, used until setup_gum (after phase 2) fills in $GUM — and for the
# whole run if fetching gum fails.
GUM=""
have() { command -v "$1" >/dev/null 2>&1; }

say() {
    if [ -n "$GUM" ]; then
        printf '\n'
        "$GUM" style --bold --foreground 214 --border rounded --padding '0 1' "$1"
    else
        printf '\n...---===### [[[ %s ]]]\n' "$1"
    fi
}

step() {
    if [ -n "$GUM" ]; then "$GUM" style --faint "  $1"; else printf '      %s\n' "$1"; fi
}

# confirm <question> <y|n> — yes/no with a default; returns 0 for yes.
confirm() {
    local rc=0 ans
    if [ -n "$GUM" ]; then
        if [ "$2" = y ]; then "$GUM" confirm "$1" || rc=$?; else "$GUM" confirm --default=false "$1" || rc=$?; fi
        # gum reads keys in raw mode, so Ctrl-C reaches it rather than this
        # script; it reports 130. Treat that as "abort", not as "no".
        if [ "$rc" -eq 130 ]; then exit 130; fi
        return "$rc"
    fi
    if [ "$2" = y ]; then printf '\n      %s [Y/n]: ' "$1"; else printf '\n      %s [y/N]: ' "$1"; fi
    read -r ans
    case "${ans:-$2}" in [yY]*) return 0 ;; *) return 1 ;; esac
}

# ask <prompt> [default] — one line of text on stdout.
ask() {
    local ans
    if [ -n "$GUM" ]; then
        "$GUM" input --prompt "$1: " --value "${2:-}"
    else
        printf '\n      %s%s: ' "$1" "${2:+ [$2]}" >&2
        read -r ans
        printf '%s\n' "${ans:-${2:-}}"
    fi
}

# pick_one <header> <default> <option>... — the chosen option on stdout.
pick_one() {
    local header="$1" default="$2"
    shift 2
    if [ -n "$GUM" ]; then
        "$GUM" choose --header "$header" --selected "$default" "$@"
    else
        printf '\n      %s\n' "$header" >&2
        printf '        %s\n' "$@" >&2
        ask "choice" "$default"
    fi
}

# pick_many <header> <preselected, comma-separated> <option>... — the chosen
# options on stdout, one per line. Choosing nothing is a valid answer.
pick_many() {
    local header="$1" preselected="$2" ans
    shift 2
    if [ -n "$GUM" ]; then
        "$GUM" choose --no-limit --header "$header" --selected "$preselected" "$@"
    else
        printf '\n      %s\n' "$header" >&2
        printf '        %s\n' "$@" >&2
        ans="$(ask "space-separated, or 'none'" "$(printf '%s' "$preselected" | tr ',' ' ')")"
        # One option per line, so the unquoted split is the point.
        # shellcheck disable=SC2086
        if [ "$ans" != none ]; then printf '%s\n' $ans; fi
    fi
}

# Fetch gum at the version flake.lock pins (--inputs-from), so it is the same
# gum on every machine and shares the store with the switch that follows.
# Only stdout is captured: nix draws its own progress bar on stderr, and this
# can be the run's first nixpkgs fetch (a minute on a Pi), so let it show.
setup_gum() {
    local out
    step "fetching gum for the prompts…"
    if out="$(nix build --inputs-from "$DOTFILES" nixpkgs#gum --no-link --print-out-paths)" \
        && [ -x "$out/bin/gum" ]; then
        GUM="$out/bin/gum"
    else
        step "couldn't fetch gum — carrying on with plain prompts"
    fi
}

# ── args ──────────────────────────────────────────────────────────────────
# The script is re-runnable: every phase below is guarded to skip work already
# done, so re-running is safe (e.g. to install mise later, or pick up new casks).
# --profile <name> overrides/updates the saved profile on a re-run; without it a
# saved profile is reused and a fresh box prompts.
PROFILE_ARG=""
usage() { printf 'usage: bootstrap.sh [--profile <name>]\n'; }
while [ $# -gt 0 ]; do
    case "$1" in
        --profile)
            [ $# -ge 2 ] || { echo "bootstrap.sh: --profile needs a value" >&2; exit 1; }
            PROFILE_ARG="$2"; shift 2 ;;
        --profile=*) PROFILE_ARG="${1#*=}"; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "bootstrap.sh: unknown argument: $1" >&2; usage >&2; exit 1 ;;
    esac
done

# Non-blocking problems (e.g. plugin/tool install) are collected here and printed
# as a summary at the end, so they're visible without aborting the whole run.
warnings=()

os="$(uname)"

# ── phase 0: platform prereqs ─────────────────────────────────────────────
# git + curl come from Xcode Command Line Tools; a fresh Mac has neither, and
# both the clone and the Homebrew installer need them. This pops a GUI prompt,
# and the install runs async — so we bail and ask for a re-run once it's done.
if [ "$os" = "Darwin" ]; then
    if ! xcode-select -p >/dev/null 2>&1; then
        say "Installing Xcode Command Line Tools"
        step "Accept the GUI prompt, let it finish, then re-run this script."
        xcode-select --install || true
        exit 1
    fi
elif [ "$os" = "Linux" ]; then
    # Raspberry Pi OS Lite ships without git. Named here rather than apt-installed
    # for you: the fix is one command and this script otherwise needs no sudo.
    for tool in git curl; do
        have "$tool" || { echo "bootstrap.sh: $tool not found — sudo apt install git curl, then re-run" >&2; exit 1; }
    done
fi

# ── phase 1: install Nix (flakes-enabled) ─────────────────────────────────
# Determinate Systems installer: flakes + nix-command on by default, manages
# the /nix APFS volume, and survives macOS upgrades (the classic pain point
# the official installer leaves you to fix by hand).
#
# "Installed" is judged by the install itself, not by PATH: a shell opened
# before the install (or one that doesn't read the profile hook, like a bare
# bash on Raspberry Pi OS) has no `nix` on PATH even though /nix is complete,
# and re-running the installer there only downloads it again to be told so.
# So load Nix's profile script first if it exists, then look.
nix_profile=/nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
load_nix() {
    if [ -e "$nix_profile" ]; then
        # shellcheck disable=SC1090
        . "$nix_profile"
    fi
}

load_nix
if have nix; then
    say "Nix already installed — skipping"
else
    say "Installing Nix (Determinate Systems installer)"
    curl --proto '=https' --tlsv1.2 -sSf -L https://install.determinate.systems/nix \
        | sh -s -- install --no-confirm
    load_nix # bring nix onto PATH for the rest of THIS script run
fi

# ── phase 2: clone the dotfiles repo ──────────────────────────────────────
if [ ! -d "$DOTFILES/.git" ]; then
    say "Cloning dotfiles → $DOTFILES"
    git clone "$REPO_URL" "$DOTFILES"
else
    say "Dotfiles already present at $DOTFILES — skipping clone"
fi

# Nix and the repo both exist from here on, so the rest of the run gets gum.
setup_gum

# ── phase 2.5: select this machine's profile ──────────────────────────────
# switch()/nixie() (aliases.zsh) build the flake profile named in $PROFILE_FILE,
# NOT the hostname — so no machine identity lives in the public repo. Persist the
# choice once here; re-runs reuse it.
if [ -n "$PROFILE_ARG" ]; then
    HM_CONFIG="$PROFILE_ARG"
    mkdir -p "$PROFILE_DIR"
    printf '%s\n' "$HM_CONFIG" > "$PROFILE_FILE"
    say "Profile set to $HM_CONFIG (from --profile)"
elif [ -f "$PROFILE_FILE" ]; then
    HM_CONFIG="$(cat "$PROFILE_FILE")"
    say "Using existing profile: $HM_CONFIG (pass --profile <name> to change)"
else
    if [ "$os" = "Linux" ]; then default_profile="raspios"; else default_profile="darwin-personal"; fi
    say "Select this machine's profile"
    step "darwin-personal — personal Mac"
    step "darwin-work     — work Mac"
    step "raspios         — Raspberry Pi OS (aarch64)"
    HM_CONFIG="$(pick_one "profile" "$default_profile" darwin-personal darwin-work raspios)"
    mkdir -p "$PROFILE_DIR"
    printf '%s\n' "$HM_CONFIG" > "$PROFILE_FILE"
    step "wrote $PROFILE_FILE"
fi

# ── phase 2.6 (optional): private overlay repo ────────────────────────────
# Home machines keep home-specific tooling in a SEPARATE private repo that the
# public config sources only if present, at ~/.undisclosed (the path zshrc +
# the nvim molten loader expect). The URL is intentionally NOT hardcoded —
# this bootstrap is public. Paste it to clone, or leave blank (e.g. on a work
# box).
#
# A private repo wants an SSH URL (git@host:user/repo.git), and a fresh box has
# no key to offer. So for an SSH URL with no key in ~/.ssh: generate one, show
# the public half, and wait while it's added to the git host. Registering it is
# left as a manual step on purpose — doing it from here would mean logging this
# script into your git host, which is more access than a bootstrap should hold.
# An existing key is never touched. A failed clone is not fatal: the overlay is
# optional, so it becomes a warning and the switch still runs.

# Prints the path of this user's first SSH public key, if there is one.
ssh_pubkey() {
    local f
    for f in "$HOME"/.ssh/id_*.pub; do
        if [ -f "$f" ]; then printf '%s\n' "$f"; return 0; fi
    done
    return 1
}

# Expands the GitHub shorthand `user/repo` to its SSH URL; anything else (a
# full URL, an absolute path) passes through unchanged. GitHub is assumed
# because that is where this repo itself lives.
overlay_url() {
    if printf '%s' "$1" | grep -Eq '^[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9._-]+$'; then
        printf 'git@github.com:%s.git\n' "${1%.git}"
    else
        printf '%s\n' "$1"
    fi
}

UNDISCLOSED="${HOME}/.undisclosed"
if [ ! -d "$UNDISCLOSED/.git" ]; then
    OVERLAY_URL="$(overlay_url "$(ask "private overlay repo — user/repo or an SSH URL (blank to skip)")")"
    if [ -z "${OVERLAY_URL:-}" ]; then
        step "skipped — no private overlay"
    else
        case "$OVERLAY_URL" in
            git@*|ssh://*)
                if ! pubkey="$(ssh_pubkey)"; then
                    say "No SSH key on this machine — generating one"
                    step "ssh-keygen asks for a passphrase next; empty is allowed"
                    mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh"
                    ssh-keygen -t ed25519 -f "$HOME/.ssh/id_ed25519" -C "$(id -un)@$(hostname)"
                    pubkey="$HOME/.ssh/id_ed25519.pub"
                    say "Add this public key to your git host, then continue"
                    step "GitHub: https://github.com/settings/ssh/new"
                    printf '\n'
                    cat "$pubkey"
                    printf '\n'
                    confirm "key added — clone the overlay now?" y || OVERLAY_URL=""
                else
                    step "using existing SSH key: $pubkey"
                fi
                ;;
        esac
        if [ -n "$OVERLAY_URL" ]; then
            say "Cloning private overlay → $UNDISCLOSED"
            until git clone "$OVERLAY_URL" "$UNDISCLOSED"; do
                if [ -n "${pubkey:-}" ]; then step "if it was a permissions error, register this key first: $pubkey"; fi
                if ! confirm "clone failed — try again?" y; then
                    warnings+=("private overlay not cloned — re-run bootstrap.sh once the SSH key is registered")
                    break
                fi
            done
        else
            warnings+=("private overlay not cloned — re-run bootstrap.sh once the SSH key is registered")
        fi
    fi
fi

# ── phase 3: THE CORE — home-manager switch ───────────────────────────────
# The important step. `nix run home-manager/master` fetches HM just to run
# the first switch (afterward the `switch` alias in aliases.zsh takes over,
# using the HM pinned in flake.lock). `-b backup` renames any pre-existing
# colliding file to <name>.backup instead of aborting, so this is safe on a
# box that isn't perfectly fresh. --impure because the flake derives
# home.username from $USER (getEnv), so no username is committed to the repo.
if [ -e /etc/NIXOS ]; then
    say "NixOS host detected"
    step "This repo provisions NixOS via nixos-rebuild, not home-manager"
    step "standalone. See the linux-* NixOS host config under hosts/ (M6+). Stopping here."
    exit 0
fi
say "Running home-manager switch (#$HM_CONFIG) — this does the real work"
nix run home-manager/master -- switch --impure -b backup --flake "$DOTFILES#$HM_CONFIG"

# ── phase 3.5 (optional): install mise-pinned dev tools ───────────────────
# home-manager installs mise + writes ~/.config/mise/config.toml, but the pinned
# runtimes (go/node/python/rust/…) aren't fetched until `mise install` runs — so
# a fresh shell warns about missing tools until then. This can be slow/large, so
# ask first; skip and run `mise install` yourself later if you'd rather. (Called
# by full path: the switch just created ~/.nix-profile but this shell's PATH
# predates it.)
mise_bin="${HOME}/.nix-profile/bin/mise"
if [ -x "$mise_bin" ]; then
    if confirm "install mise-pinned dev tools now (go, node, python, rust, …)?" n; then
        say "Installing mise-pinned tools"
        "$mise_bin" install
    else
        step "skipped — run 'mise install' later to fetch them"
    fi
fi

# ── phase 3.6 (optional): install nvim plugins + LSP tooling ───────────────
# lazy.nvim (plugins) and mason (LSP / formatters / linters) install on first run.
# Do it headlessly here so a fresh box has a working editor with no manual launch.
# Delegates to bin/nvim-lazy-sync + bin/nvim-mason-install (from the repo cloned in
# phase 2): both use the SYNC install form (blocks, no racing the quit) and stream
# output (nothing hidden). lazy adds a completeness gate (non-zero if a clone is
# missing); mason relies on a timeout guard + its own logging (no stable API to
# gate on). Called non-blocking — any failure lands in $warnings for the end-of-run
# summary rather than aborting. Skip to install later via a normal nvim launch.
#
# First, which languages: config/nvim/lua/plongitudes/langs.lua holds the
# per-language tooling (mason tools, treesitter parsers, LSP servers) and reads
# this machine's choice from $LANGS_FILE — one name per line; no file means all
# of them. The menu's options come from that same Lua file, so there is no
# second list to keep in step. Asked even if the install below is skipped: nvim
# installs treesitter parsers on its first launch either way. Re-run this script
# to change the choice (the menu starts from the saved one).
LANGS_FILE="$PROFILE_DIR/nvim-langs"
nvim_bin="${HOME}/.nix-profile/bin/nvim"
if [ -x "$nvim_bin" ]; then
    all_langs="$("$nvim_bin" --headless -u NONE --cmd "set rtp^=$DOTFILES/config/nvim" \
        -c 'lua io.stdout:write(table.concat(require("plongitudes.langs").names, "\n"), "\n")' \
        -c 'qa!' 2>/dev/null || true)"
    if [ -n "$all_langs" ]; then
        say "Select the languages nvim sets up on this machine"
        step "each brings its LSP server, formatter, linter and treesitter parser"
        "$nvim_bin" --headless -u NONE --cmd "set rtp^=$DOTFILES/config/nvim" \
            -c 'lua for name, note in pairs(require("plongitudes.langs").notes) do io.stdout:write(name, " — ", note, "\n") end' \
            -c 'qa!' 2>/dev/null | while IFS= read -r note; do step "$note"; done || true
        if [ -f "$LANGS_FILE" ]; then current="$(cat "$LANGS_FILE")"; else current="$all_langs"; fi
        # $all_langs is one bare word per line; splitting it is the point.
        # shellcheck disable=SC2086
        chosen="$(pick_many "languages" "$(printf '%s' "$current" | tr '\n' ',')" $all_langs)"
        mkdir -p "$PROFILE_DIR"
        printf '%s\n' "$chosen" > "$LANGS_FILE"
        step "wrote $LANGS_FILE"
    else
        warnings+=("could not read the nvim language list — nvim will set up every language")
    fi

    if confirm "install nvim plugins + LSP tooling now (lazy + mason)?" n; then
        say "Syncing lazy.nvim plugins"
        NVIM="$nvim_bin" "$DOTFILES/bin/nvim-lazy-sync" \
            || warnings+=("lazy plugin install incomplete — editor may be degraded; re-run bin/nvim-lazy-sync or :Lazy sync")
        say "Installing mason tools (LSP / formatters / linters)"
        # Mason installs some tools with npm / pip / gem, which come from mise —
        # and this shell predates mise's activation, so they aren't on PATH.
        # Put mise's shims there for this one command; they pick versions from
        # ~/mise.toml by walking up from cwd, hence the cd. A no-op if the mise
        # install above was skipped (no shims dir).
        (cd "$HOME" && PATH="${XDG_DATA_HOME:-$HOME/.local/share}/mise/shims:$PATH" \
            NVIM="$nvim_bin" "$DOTFILES/bin/nvim-mason-install") \
            || warnings+=("mason tool install had problems — re-run bin/nvim-mason-install or use :Mason")
    else
        step "skipped — launch nvim for plugins; bin/nvim-mason-install for the LSP tooling"
    fi
fi

# ── phase 4 (macOS only, LAST): Homebrew ──────────────────────────────────
# Only the pragmatic-split set lives here: heavy media stacks and GUI apps that
# would be huge Nix closures on a storage-tight Mac, the neovide-app cask (which
# hard-deps brew's neovim — the Nix nvim stays the real editor via alias +
# EDITOR + the neovide config), and nerd fonts. Curate to taste.
if [ "$os" = "Darwin" ]; then
    if ! have brew; then
        say "Installing Homebrew"
        /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
    fi
    eval "$(/opt/homebrew/bin/brew shellenv)"

    say "Installing brew formulae + casks (pragmatic-split set)"

    # Only what the Mac genuinely wants from brew rather than Nix. Leave a
    # short comment on each so future-you knows WHY it's here and not in Nix.
    brew_formulae=(
        # heavy CLIs / media stacks kept in brew on this storage-tight Mac:
        ffmpeg          # huge Nix closure; brew ships a bottle
        imagemagick
    )
    brew_casks=(
        ghostty                            # terminal emulator (config in config/ghostty)
        neovide-app                        # GUI nvim front-end (targets Nix nvim)
        font-fantasque-sans-mono-nerd-font # guifont in config/nvim .../settings.lua
        hammerspoon                        # lock/sleep → Bluetooth release (config in config/hammerspoon); .app bundle, not in nixpkgs
        # GUI apps, e.g.:
        # firefox
        # rectangle
        # vlc
    )
    # ─────────────────────────────────────────────────────────────────────

    if [ ${#brew_formulae[@]} -gt 0 ]; then brew install "${brew_formulae[@]}"; fi
    if [ ${#brew_casks[@]} -gt 0 ]; then brew install --cask "${brew_casks[@]}"; fi
fi

# ── phase 4.5 (macOS only): Hammerspoon → Bluetooth permission ────────────
# config/hammerspoon/init.lua shells out to blueutil, and TCC judges the
# *responsible app* — Hammerspoon, not blueutil. Hammerspoon ships no
# NSBluetoothAlwaysUsageDescription, so macOS never prompts; without the grant
# blueutil fails silently under it (while working fine from a terminal that has
# the grant, which is the confusing part). There's no supported way to script a
# TCC grant — tccutil only resets, PPPC profiles can't allow Bluetooth — and
# writing TCC.db by hand is the kind of hack that breaks on the next OS update.
# So this phase only DETECTS and STEERS: read the grant if we can, say what's
# about to happen, open the exact pane. The grant is keyed to Hammerspoon's
# bundle ID + Developer ID signature, so it's once per machine, not once per
# cask upgrade.
if [ "$os" = "Darwin" ] && [ -d /Applications/Hammerspoon.app ]; then
    tcc_db="$HOME/Library/Application Support/com.apple.TCC/TCC.db"
    # Reading the user TCC.db needs Full Disk Access for the terminal, which a
    # fresh box won't have — so a failed read means "unknown", not "missing".
    hs_bt="$(sqlite3 "$tcc_db" "select auth_value from access \
    where service='kTCCServiceBluetoothAlways' and client='org.hammerspoon.Hammerspoon';" 2>/dev/null \
        || echo unknown)"
    if [ "$hs_bt" = "2" ]; then
        step "Hammerspoon already has Bluetooth permission"
    else
        say "Hammerspoon needs Bluetooth permission — manual step, macOS won't prompt for it"
        step "This will open System Settings → Privacy & Security → Bluetooth."
        step "In that pane: click +, choose /Applications/Hammerspoon.app, and make sure its toggle is on."
        step "Then launch Hammerspoon and grant Accessibility when it asks."
        if confirm "open System Settings now?" y; then
            open "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth"
        else
            step "skipped — grant it later; Hammerspoon's console shows 'bt: … failed' until you do"
        fi
        warnings+=("Hammerspoon Bluetooth permission was missing or unverifiable — confirm it in System Settings → Privacy & Security → Bluetooth")
    fi
fi

# ── phase 5: login shell ──────────────────────────────────────────────────
# home-manager installs zsh into the Nix profile but does NOT chsh you into it
# (that needs root + an /etc/shells entry). Asked rather than assumed, because
# it is the one system-level change in this script: it appends a line to /etc/shells
# and changes the account's login shell, both through sudo. The path is the
# profile symlink, not a store path, so it survives every later `switch`.
nix_zsh="${HOME}/.nix-profile/bin/zsh"
if [ -x "$nix_zsh" ] && [ "${SHELL:-}" != "$nix_zsh" ]; then
    say "Optional: make the Nix zsh your login shell"
    step "adds $nix_zsh to /etc/shells and runs chsh — both need sudo"
    if confirm "switch your login shell to the Nix zsh?" y; then
        if { grep -qxF "$nix_zsh" /etc/shells \
                || printf '%s\n' "$nix_zsh" | sudo tee -a /etc/shells >/dev/null; } \
            && sudo chsh -s "$nix_zsh" "$(id -un)"; then
            step "done — takes effect at your next login"
        else
            warnings+=("login shell not changed — by hand: add $nix_zsh to /etc/shells, then chsh -s $nix_zsh")
        fi
    else
        step "skipped — by hand later: add $nix_zsh to /etc/shells, then chsh -s $nix_zsh"
    fi
fi

# ── summary ────────────────────────────────────────────────────────────────
# Non-blocking problems (nvim plugins/tools) are surfaced here so they're visible
# without having aborted the run. The count guard avoids the bash-3.2 + `set -u`
# empty-array expansion error.
if [ ${#warnings[@]} -gt 0 ]; then
    say "Bootstrap finished with ${#warnings[@]} warning(s) — review:"
    for w in "${warnings[@]}"; do step "⚠ $w"; done
fi

say "Bootstrap complete. Open a fresh terminal to land in the new shell."
