# Keep VHS pinned: v0.12.0 has exited successfully without writing a GIF.
FROM ghcr.io/charmbracelet/vhs:v0.11.0

RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        ca-certificates curl unzip fontconfig libxcb1 libxkbcommon0 libxkbcommon-x11-0 \
    && rm -rf /var/lib/apt/lists/*

ENV LANG=C.UTF-8

ARG NVIM_VERSION=v0.11.4
RUN curl -fsSL --retry 5 "https://github.com/neovim/neovim/releases/download/${NVIM_VERSION}/nvim-linux-x86_64.tar.gz" \
        | tar -xz -C /opt \
    && ln -s /opt/nvim-linux-x86_64/bin/nvim /usr/local/bin/nvim

ARG PLEMOLJP_VERSION=v3.0.0
RUN curl -fsSL --retry 5 -o /tmp/plemoljp.zip \
        "https://github.com/yuru7/PlemolJP/releases/download/${PLEMOLJP_VERSION}/PlemolJP_NF_${PLEMOLJP_VERSION}.zip" \
    && mkdir -p /usr/share/fonts/truetype/plemoljp \
    && unzip -j /tmp/plemoljp.zip '*.ttf' -d /usr/share/fonts/truetype/plemoljp \
    && fc-cache -f && rm /tmp/plemoljp.zip \
    && fc-match -f '%{family}\n' 'PlemolJP Console NF' | grep -F 'PlemolJP Console NF'

ARG DEVICONS_REV=1058ecdb7f3b6395dd464b02581ee0e4b1ff44d9
RUN mkdir /opt/nvim-web-devicons \
    && curl -fsSL --retry 5 "https://github.com/nvim-tree/nvim-web-devicons/archive/${DEVICONS_REV}.tar.gz" \
        | tar -xz -C /opt/nvim-web-devicons --strip-components=1

ARG FUTAE_VERSION=v0.9.0
RUN curl -fsSL --retry 5 "https://github.com/yukimemi/futae/releases/download/${FUTAE_VERSION}/futae-x86_64-unknown-linux-gnu.tar.gz" \
        | tar -xz -C /usr/local/bin futae \
    && futae --version

WORKDIR /out
