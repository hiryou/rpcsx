FROM ubuntu:24.04

ARG DEBIAN_FRONTEND=noninteractive
ARG UID=1000
ARG GID=1000
ARG USERNAME=builder

RUN apt-get update && \
    apt-get install -y --no-install-recommends \
      software-properties-common \
      ca-certificates && \
    add-apt-repository -y ppa:ubuntu-toolchain-r/test && \
    apt-get update && \
    apt-get install -y --no-install-recommends \
      build-essential \
      cmake \
      libunwind-dev \
      libsox-dev \
      git \
      libasound2-dev \
      nasm \
      g++-14 \
      pkg-config \
      ninja-build \
      ccache \
      curl \
      file \
      gdb \
      python3 && \
    rm -rf /var/lib/apt/lists/*

RUN groupadd -g ${GID} ${USERNAME} && \
    useradd -m -u ${UID} -g ${GID} -s /bin/bash ${USERNAME}

USER ${USERNAME}
WORKDIR /workspace/rpcsx

