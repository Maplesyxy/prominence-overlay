# Build box for the Linux (.deb/.AppImage) and Windows (NSIS .exe, cross via cargo-xwin) bundles.
# Ubuntu 22.04 so the Linux binaries run on glibc >= 2.35 distros.
FROM --platform=linux/amd64 ubuntu:22.04
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
      build-essential curl wget file ca-certificates pkg-config git xz-utils \
      libwebkit2gtk-4.1-dev libgtk-3-dev libayatana-appindicator3-dev librsvg2-dev libssl-dev libxdo-dev \
      libdbus-1-dev libxcb1-dev libxrandr-dev libxcb-randr0-dev libxcb-shm0-dev libpipewire-0.3-dev libgbm-dev \
      libegl1-mesa-dev libclang-dev clang lld llvm nsis \
      xvfb x11-utils imagemagick dbus-x11 fonts-cantarell fonts-dejavu-core \
    && rm -rf /var/lib/apt/lists/*
RUN curl -fsSL https://deb.nodesource.com/setup_22.x | bash - && apt-get install -y nodejs && rm -rf /var/lib/apt/lists/*
ENV RUSTUP_HOME=/opt/rustup CARGO_HOME=/opt/cargo PATH=/opt/cargo/bin:$PATH
RUN curl -fsSL https://sh.rustup.rs | sh -s -- -y --profile minimal --default-toolchain stable \
    && rustup target add x86_64-pc-windows-msvc
RUN curl -fsSL https://github.com/rust-cross/cargo-xwin/releases/download/v0.18.4/cargo-xwin-v0.18.4.x86_64-unknown-linux-musl.tar.gz \
      | tar -xz -C /opt/cargo/bin
RUN npm install -g @tauri-apps/cli@2
ENV APPIMAGE_EXTRACT_AND_RUN=1 CARGO_BUILD_JOBS=4
WORKDIR /src
# Ubuntu 22.04's NSIS 3.08 lacks Win\RestartManager.nsh that tauri's installer script includes: take 3.10's headers
RUN apt-get update && apt-get install -y --no-install-recommends unzip && rm -rf /var/lib/apt/lists/* \
    && curl -fsSL -o /tmp/nsis.zip "https://downloads.sourceforge.net/project/nsis/NSIS%203/3.10/nsis-3.10.zip" \
    && unzip -q /tmp/nsis.zip -d /tmp/nsis && cp -rn /tmp/nsis/nsis-3.10/Include/* /usr/share/nsis/Include/ \
    && rm -rf /tmp/nsis /tmp/nsis.zip
