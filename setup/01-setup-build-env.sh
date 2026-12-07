#!/usr/bin/env bash
# Run INSIDE WSL (Ubuntu 24.04) once. Installs everything needed to build LineageOS.
set -euo pipefail

sudo apt-get update
sudo apt-get install -y \
  bc bison build-essential ccache curl flex g++-multilib gcc-multilib git git-lfs \
  gnupg gperf imagemagick protobuf-compiler python3-protobuf python-is-python3 \
  lib32readline-dev lib32z1-dev libdw-dev libelf-dev libsdl1.2-dev libssl-dev \
  libxml2 libxml2-utils lz4 lzop pngcrush rsync schedtool squashfs-tools \
  xsltproc zip unzip zlib1g-dev libncurses-dev

# repo
mkdir -p ~/bin
curl -fsSL https://storage.googleapis.com/git-repo-downloads/repo -o ~/bin/repo
chmod a+x ~/bin/repo
grep -q 'HOME/bin' ~/.profile || echo 'export PATH="$HOME/bin:$PATH"' >> ~/.profile

# ccache (50 GB) and build environment
grep -q USE_CCACHE ~/.bashrc || cat >> ~/.bashrc <<'RC'
export USE_CCACHE=1
export CCACHE_EXEC=/usr/bin/ccache
export CCACHE_DIR=$HOME/.ccache
RC
mkdir -p ~/.ccache   # must exist before the first build, otherwise the sandbox creates a file in its place
CCACHE_DIR=~/.ccache ccache -M 50G

# git: repo needs a name and an email - set your own if not set yet
git lfs install
if ! git config --global user.name >/dev/null; then
  read -rp "git user.name: " n;  git config --global user.name "$n"
  read -rp "git user.email: " e; git config --global user.email "$e"
fi
git config --global color.ui false   # so that repo init does not ask questions

echo "Done. Restart the shell (or: source ~/.profile ~/.bashrc)."
