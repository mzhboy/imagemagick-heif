FROM alpine:3.22

ARG TARGETARCH=x86_64
ENV BUILD_ARCH=x86_64 \
    TARGET_ARCH=${TARGETARCH} \
    TARGET_OS=linux \
    TARGET_LIBC=musl \
    TARGET_TRIPLE=x86_64-linux-musl

RUN apk add --no-cache \
    bash \
    autoconf \
    automake \
    binutils \
    build-base \
    cmake \
    curl \
    file \
    git \
    libjpeg-turbo-dev \
    libjpeg-turbo-static \
    libpng-dev \
    libpng-static \
    libtool \
    libwebp-dev \
    libwebp-static \
    linux-headers \
    make \
    pkgconf \
    python3 \
    tar \
    tiff-dev \
    zlib-dev \
    zlib-static \
    xz

WORKDIR /src
