#!/bin/sh
# Atom Desktop's installer:
#   curl -fsSL https://raw.githubusercontent.com/ViviaTech/atom-desktop/main/install.sh | sh
# Gets Atom Desktop into ~/.config/plasma-rice: the newest release on your channel that is signed with Atom's release
# key (checked here, before anything of it runs). Then that release goes on by itself (rice.py update fresh): it
# checks this system (KDE Plasma on Wayland, the Plasma version), installs what's missing (one password prompt; AUR
# packages in a terminal you watch; on a distro that isn't Arch's family you get the command to paste, and this goes on
# when you run it again) and puts every piece in place.
# ATOM_CHANNEL=stable|beta|alpha picks the channel (alpha by default: Atom is alpha-only for now, the others
# stay empty until it's polished). Run it again any time: an install that stopped halfway goes on, a finished one
# is left alone.
# Everything is a function and the last line starts it: half a download does nothing.
set -eu

# The key in atom/data/allowed_signers: a copy that was just downloaded can't vouch for itself.
key='releases@atom-desktop namespaces="git" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKKrXTJ09gIlEqMmsqixGldpungiNc4hUFt9OzsKmAMb'
repo="${ATOM_REPO:-https://github.com/ViviaTech/atom-desktop}"
channel="${ATOM_CHANNEL:-alpha}"
plasma=6.8      # the oldest Plasma a release runs on (atom/data/requirements.json)
dest="$HOME/.config/plasma-rice"
tmp=

say() { printf '%s\n' "$*"; }
stop() { say "$@" >&2; exit 1; }
# need COMMAND PACKAGE [ON-ARCH] [ON-DEBIAN]
need() {
    command -v "$1" >/dev/null 2>&1 && return 0
    how="install $2 with your distro's package manager"
    if command -v pacman >/dev/null 2>&1; then how="sudo pacman -S --needed ${3:-$2}"
    elif command -v dnf >/dev/null 2>&1; then how="sudo dnf install $2"
    elif command -v zypper >/dev/null 2>&1; then how="sudo zypper install $2"
    elif command -v apt >/dev/null 2>&1; then how="sudo apt install ${4:-$2}"
    fi
    stop "Atom Desktop needs $1 first:  $how"
}

# Said before anything is downloaded or installed; the release checks the rest itself.
check_plasma() {
    command -v plasmashell >/dev/null 2>&1 ||
        stop "KDE Plasma isn't installed here: Atom Desktop runs on Plasma 6 (Wayland session)."
    have=$(QT_QPA_PLATFORM=offscreen plasmashell --version 2>/dev/null | sed -n 's/^plasmashell \([0-9][0-9]*\.[0-9][0-9]*\).*/\1/p')
    [ -z "$have" ] || [ "$(printf '%s\n' "$plasma" "$have" | sort -V | head -n 1)" = "$plasma" ] ||
        stop "Atom Desktop needs Plasma $plasma or newer, and this is Plasma $have. Your distro brings the newer one" \
             "with its own updates: come back when it's there. Nothing was changed."
}

# git in the copy, the same whatever your own git setup says
ours() { GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 git --no-replace-objects -C "$copy" "$@"; }

# commit_of TAG: the commit a release tag names, once its signature and its name are right (release() in atom/updater.py)
commit_of() {
    id=$(ours rev-parse --verify --quiet "refs/tags/$1") || return 1
    ours -c gpg.format=ssh -c gpg.ssh.program=ssh-keygen -c gpg.ssh.allowedSignersFile="$tmp/signers" \
        -c gpg.minTrustLevel=fully -c gpg.program=false -c gpg.openpgp.program=false -c gpg.x509.program=false \
        verify-tag "$id" >/dev/null 2>&1 || return 1
    ours cat-file tag "$id" | {
        read -r _ commit
        read -r kind
        read -r name
        [ "$kind" = "type commit" ] && [ "$name" = "tag $1" ] && say "$commit"
    }
}

# newest CHANNEL: "TAG COMMIT" of the newest release a channel takes (its own and every steadier one)
newest() {
    case $1 in
        stable) pre='' ;;
        beta) pre='(-beta\.[0-9]+)?' ;;
        *) pre='(-(alpha|beta)\.[0-9]+)?' ;;
    esac
    for tag in $(ours -c versionsort.suffix=-alpha -c versionsort.suffix=-beta for-each-ref --sort=-v:refname \
                     --format='%(refname:lstrip=2)' refs/tags | grep -E "^v[0-9]+\.[0-9]+\.[0-9]+$pre\$"); do
        if commit=$(commit_of "$tag"); then
            say "$tag $commit"
            return 0
        fi
        say "  $tag isn't signed with Atom's release key: skipped" >&2
    done
    return 1
}

# The newest release, checked out in $copy on the branch the updater manages. Edits of your own are never overwritten.
take_release() {
    printf '%s\n' "$key" > "$tmp/signers"
    found=$(newest "$channel") || {
        found=$(newest alpha 2>/dev/null) || stop "There's no signed release to install: try again later."
        say "  no $channel release yet: taking ${found%% *}"
    }
    ours checkout --quiet -B atom-release "${found#* }" || stop "Atom Desktop ${found%% *} can't be put in $copy."
    say "  Atom Desktop ${found%% *}"
}

# An install is finished once the release says so (rice.py update fresh drops the mark) and its command is in place
# (which tells for copies older than the mark).
finished() { [ ! -e "$dest/.git/atom-installing" ] && [ -e "$HOME/.local/bin/atom" ]; }

main() {
    check_plasma
    need git git
    need ssh-keygen openssh openssh openssh-client
    need python3 python3 python
    case $channel in stable|beta|alpha) ;; *) stop "ATOM_CHANNEL is stable, beta or alpha, not '$channel'." ;; esac

    mkdir -p "${dest%/*}"
    tmp=$(mktemp -d "$dest.XXXXXX")         # (beside it: the finished download only has to be renamed)
    trap 'rm -rf "$tmp"' EXIT
    trap 'exit 1' HUP INT TERM
    if [ -d "$dest/.git" ]; then
        if finished; then
            say "Atom Desktop is already in $dest: update it from Atom Manager (the gear in the launcher)"
            say "or with: $dest/rice.py update check && $dest/rice.py update start"
            exit 0
        fi
        copy=$dest
        say "Going on with the install in $dest"
        [ -z "$(ours rev-list -1 HEAD --not --remotes --tags)" ] ||
            stop "It has commits of your own: finish it by hand with $dest/rice.py install"
        git -C "$copy" fetch --quiet --tags || say "  (couldn't ask for newer releases: going on with the ones here)"
        take_release
    elif [ -e "$dest" ]; then
        stop "$dest exists and isn't an Atom copy: move it away first."
    else
        copy=$tmp/copy
        say "Getting Atom Desktop from $repo"
        git clone --quiet --no-checkout "$repo" "$copy"
        : > "$copy/.git/atom-installing"
        take_release
        mv "$copy" "$dest"
    fi
    rm -rf "$tmp"
    exec python3 "$dest/rice.py" update fresh
}

main "$@"
