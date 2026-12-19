# What Retroglow's Linux window is built in: Debian 12, whose Qt (6.4) and C library are no
# newer than those of the distributions the packages are for.
FROM debian:12
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates cmake g++ make ninja-build qt6-base-dev libgl-dev \
    && rm -rf /var/lib/apt/lists/*
