# Copyright (c) 2022 kalaksi@users.noreply.github.com.
# This work is licensed under the terms of the MIT license. For a copy, see <https://opensource.org/licenses/MIT>.

FROM debian:trixie AS base

LABEL maintainer="kalaksi@users.noreply.github.com"
# Use a custom UID/GID instead of the default system UID which has a greater possibility
# for collisions with the host and other containers.
ENV QUASSEL_UID="62643"
ENV QUASSEL_GID="62643"

RUN groupadd --gid "${QUASSEL_GID}" quassel && \
    useradd --uid "${QUASSEL_UID}" --gid quassel --create-home --home-dir /opt/quassel --shell /usr/sbin/nologin quassel

# You probably will want to configure some of these variables.
# See: https://manpages.ubuntu.com/manpages/questing/man1/quassel.1.html#environment
ENV QUASSEL_USE_TLS "false"
ENV DB_BACKEND="SQLite"
ENV AUTH_AUTHENTICATOR="Database"
ENV AUTH_LDAP_HOSTNAME="ldap://localhost"
ENV AUTH_LDAP_PORT="389"
ENV AUTH_LDAP_BIND_DN=""
ENV AUTH_LDAP_BIND_PASSWORD=""
ENV AUTH_LDAP_BASE_DN=""
ENV AUTH_LDAP_FILTER=""
ENV AUTH_LDAP_UID_ATTRIBUTE="uid"

FROM base AS builder
ARG QUASSEL_VERSION="0.14.0"
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
      ca-certificates \
      git \
      gcc \
      g++ \
      qtbase5-dev \
      qtscript5-dev \
      qttools5-dev \
      qttools5-dev-tools \
      libqt5sql5-sqlite \
      libboost-dev \
      cmake \
      make \
      libldap2-dev \
      libsasl2-dev \
      libssl-dev \
      zlib1g-dev && \
    rm -rf /var/lib/apt/lists/*

# For extra security, not running as root in the building phase either!
USER ${QUASSEL_UID}:${QUASSEL_GID}
RUN cd /tmp && \
    git clone https://github.com/quassel/quassel && \
    cd quassel && \
    git checkout "$QUASSEL_VERSION" && \
    mkdir build && \
    mkdir config sqlite-data && \
    cd build && \
    # Thanks goes out to JustJanne for providing an example of hardening the build.
    CXXFLAGS="-D_FORTIFY_SOURCE=3 -Wp,-D_GLIBCXX_ASSERTIONS -fstack-protector-strong -fstack-clash-protection -fcf-protection=full -fPIE -pie -Wl,-z,noexecstack -Wl,-z,separate-code -Wl,-z,now -Wl,-z,relro" \
      cmake .. \
      -DCMAKE_INSTALL_PREFIX=/opt/quassel \
      -DWANT_CORE=ON \
      -DWANT_QTCLIENT=OFF \
      -DWANT_MONO=OFF \
      -DUSE_QT5=ON \
      -DWITH_KDE=OFF \
      -DWITH_BUNDLED_ICONS=OFF \
      -DWITH_WEBKIT=OFF \
      -DEMBED_DATA=OFF \
      -DCMAKE_BUILD_TYPE=Release && \
    make -j2 && \
    make install

# Leverage multi-stage building to remove the building layers and make the final image smaller.
FROM base
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
      ca-certificates \
      libboost-system1.83.0 \
      libldap2 \
      libqt5core5t64 \
      libqt5network5t64 \
      libqt5sql5t64 \
      libqt5sql5-sqlite \
      libqt5script5 \
      libqt5xml5t64 \
      libssl3t64 && \
    rm -rf /var/lib/apt/lists/*

COPY --from=builder /opt/ /opt/
WORKDIR /opt/quassel
# 10113 is the identd port, you probably want to redirect it to port 113
EXPOSE 4242/tcp 10113/tcp

USER ${QUASSEL_UID}:${QUASSEL_GID}
VOLUME ["/opt/quassel/config", "/opt/quassel/sqlite-data"]
ENTRYPOINT ["/opt/quassel/bin/quasselcore", "--configdir=/opt/quassel/config", "--port=4242"]
CMD ["--config-from-environment", "--strict-ident"]
