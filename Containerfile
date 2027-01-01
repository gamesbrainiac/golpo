# Golpo dev container (podman only). Build: tools/container/build.sh (make container-build). Never a bare `podman build`: it needs --format docker for SHELL.
#
# Every tool version comes from tools/versions.env, copied in below and sourced in each RUN; every
# download is checked against tools/container/checksums.txt. There are no version numbers in this
# file. The image is linux/amd64 only: Flutter publishes no Linux arm64 SDK. On an arm64 host
# (Apple silicon) podman runs it under emulation. See docs/dev-container.md.

# Debian 12 slim, pinned by manifest-list digest (docker.io/library/debian:bookworm-slim).
# Chosen because it still packages the pinned JDK major version (Debian 13 dropped it).
FROM --platform=linux/amd64 docker.io/library/debian@sha256:8fc23199a66929a35c183c2592c022cd5a99f07fd512fc0e1b9cee4b7329fe2c

SHELL ["/bin/bash", "-euo", "pipefail", "-c"]

ENV LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    DEBIAN_FRONTEND=noninteractive \
    GOLPO_IN_CONTAINER=1 \
    HOME=/home/golpo \
    FLUTTER_ROOT=/opt/flutter \
    ANDROID_HOME=/opt/android-sdk \
    ANDROID_SDK_ROOT=/opt/android-sdk \
    PUB_CACHE=/home/golpo/.pub-cache \
    GRADLE_USER_HOME=/home/golpo/.gradle \
    NPM_CONFIG_CACHE=/home/golpo/.npm \
    NPM_CONFIG_UPDATE_NOTIFIER=false \
    NPM_CONFIG_FUND=false \
    DART_SUPPRESS_ANALYTICS=true \
    FLUTTER_SUPPRESS_ANALYTICS=true \
    PATH=/opt/flutter/bin:/opt/flutter/bin/cache/dart-sdk/bin:/home/golpo/.pub-cache/bin:/opt/node/bin:/opt/android-sdk/cmdline-tools/latest/bin:/opt/android-sdk/platform-tools:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

# Version pins and checksum table: the only inputs that change when a tool is bumped.
COPY tools/versions.env tools/container/checksums.txt tools/container/fetch.sh tools/container/install-rust.sh /opt/golpo-build/

# 1. System packages and the JDK (JDK_VERSION is a major version; Debian supplies the patch level).
RUN . /opt/golpo-build/versions.env \
 && apt-get update \
 && apt-get install -y --no-install-recommends \
      bash ca-certificates curl git make unzip xz-utils zip \
      libsqlite3-0 "openjdk-${JDK_VERSION}-jdk-headless" \
 && git config --system --add safe.directory /work \
 && git config --system --add safe.directory /opt/flutter \
 && rm -rf /var/lib/apt/lists/* /var/cache/apt/*

# 2. Non-root user with a fixed uid/gid (see docs/dev-container.md for --userns=keep-id).
RUN groupadd --gid 1000 golpo \
 && useradd --uid 1000 --gid 1000 --create-home --home-dir /home/golpo --shell /bin/bash golpo \
 && mkdir -p /work /opt/flutter /opt/android-sdk \
 && chown golpo:golpo /work /opt/flutter /opt/android-sdk /opt/golpo-build

# 3. Node, gitleaks, lefthook (root-owned, read-only for the user).
RUN . /opt/golpo-build/versions.env \
 && arch="$(dpkg --print-architecture)" && tmp="$(mktemp -d)" \
 && /opt/golpo-build/fetch.sh node "$NODE_VERSION" "$arch" "$tmp/node.tar.xz" \
 && mkdir /opt/node && tar -xJf "$tmp/node.tar.xz" -C /opt/node --strip-components=1 \
 && /opt/golpo-build/fetch.sh gitleaks "$GITLEAKS_VERSION" "$arch" "$tmp/gitleaks.tar.gz" \
 && tar -xzf "$tmp/gitleaks.tar.gz" -C /usr/local/bin gitleaks \
 && /opt/golpo-build/fetch.sh lefthook "$LEFTHOOK_VERSION" "$arch" /usr/local/bin/lefthook \
 && chmod 0755 /usr/local/bin/lefthook \
 && rm -rf "$tmp"

USER golpo
WORKDIR /home/golpo

# 4. Android SDK: command-line tools, platform-tools, platform and build-tools for the pinned API
#    level; licences accepted non-interactively. sdkmanager checks its own downloads (SHA-1 from
#    Google's repository manifest over HTTPS). The tree stays writable so Gradle can fetch more.
RUN . /opt/golpo-build/versions.env \
 && tmp="$(mktemp -d)" \
 && /opt/golpo-build/fetch.sh android-cmdline-tools "$ANDROID_CMDLINE_TOOLS" "$(dpkg --print-architecture)" "$tmp/cmdline.zip" \
 && unzip -q "$tmp/cmdline.zip" -d "$tmp" \
 && mkdir -p "$ANDROID_HOME/cmdline-tools" && mv "$tmp/cmdline-tools" "$ANDROID_HOME/cmdline-tools/latest" \
 && rm -rf "$tmp" \
 && { yes || true; } | sdkmanager --licenses >/dev/null \
 && sdkmanager "platform-tools" "platforms;android-${ANDROID_COMPILE_SDK}" "build-tools;${ANDROID_BUILD_TOOLS}" \
 && rm -rf "$HOME/.android/cache"

# 5. Flutter SDK (carries its own Dart).
RUN . /opt/golpo-build/versions.env \
 && tmp="$(mktemp -d)" \
 && /opt/golpo-build/fetch.sh flutter "$FLUTTER_VERSION" "$(dpkg --print-architecture)" "$tmp/flutter.tar.xz" \
 && tar -xJf "$tmp/flutter.tar.xz" -C /opt/flutter --strip-components=1 --no-same-owner \
 && rm -rf "$tmp"

# 6. Analytics off; Android artifacts only (separate layer: smaller commits, better reuse).
RUN dart --disable-analytics >/dev/null \
 && flutter config --no-analytics --no-cli-animations --android-sdk "$ANDROID_HOME" >/dev/null \
 && flutter precache --android --no-ios --no-web --no-linux --no-windows --no-macos --no-fuchsia \
 && rm -rf "$PUB_CACHE"/_temp

# 7. The pinned Rust that builds the speech recogniser of the app (packages/golpo_speech), root-owned.
#    Under the emulation of an Apple silicon Mac rustc crashes (exit 4): the image is then made without it (docs/dev-container.md).
#    /bin/sh is bash, as on the macOS host: repo scripts run with `sh` use `set -o pipefail` (dash rejects it).
#    Also clang for Dart native-asset build hooks (native_toolchain_c needs clang on Linux; golpo_plugin_host
#    compiles quickjs-ng and the workspace tests need it). Last and root-only so the layers above stay cached (FND-304).
USER root
RUN apt-get update \
 && apt-get install -y --no-install-recommends clang lld libc6-dev \
 && ln -sf /bin/bash /bin/sh \
 && rm -rf /var/lib/apt/lists/* /var/cache/apt/* \
 && { sh /opt/golpo-build/install-rust.sh /opt/golpo-rust || [ $? -eq 4 ]; }
USER golpo

WORKDIR /work
CMD ["bash"]
