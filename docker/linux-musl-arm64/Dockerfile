FROM alpine:3.22

ARG TARGETARCH=arm64
ENV BUILD_ARCH=arm64 \
    TARGET_ARCH=${TARGETARCH} \
    TARGET_OS=linux \
    TARGET_LIBC=musl \
    TARGET_TRIPLE=aarch64-linux-musl

RUN apk add --no-cache \
    bash \
    build-base \
    cmake \
    curl \
    file \
    git \
    libtool \
    linux-headers \
    make \
    ninja \
    python3 \
    tar \
    xz

WORKDIR /src
