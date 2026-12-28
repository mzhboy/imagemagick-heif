FROM alpine:3.22

ARG TARGETARCH=arm64
ENV BUILD_ARCH=arm64 \
    TARGET_ARCH=${TARGETARCH} \
    TARGET_OS=linux \
    TARGET_LIBC=musl \
    TARGET_TRIPLE=aarch64-linux-musl

RUN apk add --no-cache \
    autoconf \
    automake \
    bash \
    binutils \
    build-base \
    ca-certificates \
    cmake \
    curl \
    file \
    git \
    libstdc++-dev \
    libtool \
    make \
    perl \
    pkgconf \
    python3 \
    tar \
    xz

WORKDIR /src
