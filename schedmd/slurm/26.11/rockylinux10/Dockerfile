# syntax=docker/dockerfile:1
# SPDX-FileCopyrightText: Copyright (C) SchedMD LLC.
# SPDX-License-Identifier: Apache-2.0

################################################################################

ARG SLURM_VERSION=26.11.0
ARG SLURM_VERSION_ARCHIVE=slurm-26-11-0-1
ARG SLURM_DIR=slurm
ARG PARENT_IMAGE=rockylinux/rockylinux:10

################################################################################
FROM alpine:latest AS slurm-src

ARG SLURM_VERSION_ARCHIVE
ARG SLURM_DIR
ARG SLURM_TAR="${SLURM_VERSION_ARCHIVE}.tar.gz"

WORKDIR /workspace/

RUN apk add -q --no-cache tar

ADD https://github.com/SchedMD/slurm/archive/${SLURM_TAR} ${SLURM_TAR}

RUN \
  mkdir -p ${SLURM_DIR} && \
  tar --strip-components=1 -zxvf ${SLURM_TAR} -C ${SLURM_DIR} && \
  rm ${SLURM_TAR}

################################################################################
FROM ${PARENT_IMAGE} AS build

SHELL ["bash", "-c"]

ARG SLURM_VERSION
ENV SLURM_VERSION=${SLURM_VERSION}
ARG SLURM_DIR

USER root
WORKDIR /tmp/

RUN --mount=type=cache,target=/var/cache/dnf,sharing=locked <<EOR
# Pre-Build Slurm
set -xeuo pipefail
dnf -q -y install --setopt='install_weak_deps=False' \
  '@Development' dnf-utils rpm-build 'dnf-command(builddep)' 'dnf-command(config-manager)' epel-release
dnf -q config-manager --enable crb
dnf -q -y upgrade
EOR

COPY --from=slurm-src /workspace/${SLURM_DIR} ${SLURM_DIR}

# Ref: https://slurm.schedmd.com/quickstart_admin.html#rpmbuild
RUN --mount=type=cache,target=/var/cache/dnf,sharing=locked <<EOR
# Build Slurm
set -xeuo pipefail
SLURM_RPM_DIR="$(rpmspec -q ${SLURM_DIR}/slurm.spec 2> /dev/null | grep -Eo "slurm-[[:digit:]]+\.[[:digit:]]+\.[[:digit:]]+(-[[:alnum:]]+)?" | head -n1 | sed -E 's/-[[:digit:]]+$//g')"
if [ "${SLURM_DIR}" != "$SLURM_RPM_DIR" ]; then
  mv ${SLURM_DIR} $SLURM_RPM_DIR
fi
rm -f ${SLURM_RPM_DIR}.tar.bz2
tar -caf ${SLURM_RPM_DIR}.tar.bz2 $SLURM_RPM_DIR
dnf -y builddep \
  -D '_with_cgroupv2 1' \
  -D '_with_slurmrestd 1' \
  -D '_with_jwt 1' \
  -D '_with_yaml 1' \
  -D '_with_hwloc --with-hwloc' \
  -D '_with_numa 1' \
  -D '_with_pmix --with-pmix' \
  -D '_with_ucx --with-ucx' \
  -D '_with_lua yes' \
  -D '_with_freeipmi 1' \
  -D '_with_hdf5 yes' \
  -D '_with_libcurl yes' \
  -D '_enable_debug 1' \
  ${SLURM_RPM_DIR}/slurm.spec >/dev/null
## FIXME: remove package installations after RPM spec makes them dependencies: --with-hdf5
dnf -q -y install --setopt='install_weak_deps=False' \
  hdf5-devel
rpmbuild -ta --with slurmrestd --with jwt ${SLURM_RPM_DIR}.tar.bz2 >/dev/null
EOR

################################################################################
FROM ${PARENT_IMAGE} AS base

ARG TARGETARCH

SHELL ["bash", "-c"]

ARG SLURM_VERSION
ENV SLURM_VERSION=${SLURM_VERSION}

USER root
WORKDIR /tmp/

ARG SLURM_USER=slurm
ARG SLURM_USER_UID=401
ARG SLURM_USER_GID=401

RUN <<EOR
# Create SlurmUser
set -xeuo pipefail
groupadd --system --non-unique --gid=${SLURM_USER_GID} ${SLURM_USER}
useradd --system --no-log-init --uid=${SLURM_USER_UID} --gid=${SLURM_USER_GID} --shell=/usr/sbin/nologin ${SLURM_USER}
EOR

RUN <<EOR
# Remove Users
set -xeuo pipefail
for user in $(ls /home/); do
  userdel --remove $user
done
EOR

ADD --chmod=0755 https://github.com/krallin/tini/releases/latest/download/tini-static-${TARGETARCH} /usr/local/bin/tini

RUN --mount=type=cache,target=/var/cache/dnf,sharing=locked <<EOR
# Install Dependencies
set -xeuo pipefail
# For: Slurm RPM Dependencies
dnf -q -y install --setopt='install_weak_deps=False' \
  'dnf-command(config-manager)' epel-release
dnf config-manager --enable crb
dnf -q -y upgrade
# Init System
dnf -q -y install --setopt='install_weak_deps=False' \
  supervisor util-linux
# Debug
dnf -q -y install --setopt='install_weak_deps=False' \
  procps-ng iputils ncurses
EOR

COPY --from=build /root/rpmbuild/RPMS/**/*.rpm /tmp/

################################################################################
FROM base AS base-extra

SHELL ["bash", "-c"]

RUN --mount=type=cache,target=/var/cache/dnf,sharing=locked <<EOR
# Install Extra Packages
set -xeuo pipefail
sed -i '/^tsflags=nodocs/d' /etc/dnf/dnf.conf
dnf -q -y install --setopt='install_weak_deps=False' \
  man-db openmpi
EOR

################################################################################
FROM base AS slurmctld

SHELL ["bash", "-c"]

USER root
WORKDIR /tmp/

# Ref: https://slurm.schedmd.com/quickstart_admin.html#pkg_install
RUN --mount=type=cache,target=/var/cache/dnf,sharing=locked <<EOR
# Install Slurm Packages
set -xeuo pipefail
dnf -q -y install --setopt='install_weak_deps=False' \
  socat \
  authselect sssd sssd-ad sssd-idp sssd-ipa sssd-krb5 sssd-ldap \
  krb5-pkinit \
  ./slurm-slurmctld-[0-9]*.rpm \
  ./slurm-[0-9]*.rpm
rm *.rpm
# Configure
mkdir -p /etc/authselect
authselect create-profile slinky -b sssd
authselect select custom/slinky --force
EOR

COPY files/etc/supervisord.conf /etc/
COPY \
  files/etc/supervisord.d/slurmctld.ini \
  files/etc/supervisord.d/fakesystemd.ini \
  files/etc/supervisord.d/sssd.ini \
  /etc/supervisord.d/
COPY files/usr/local/bin/fakesystemd.sh /usr/local/bin/
COPY files/usr/local/bin/slurmctld-entrypoint.sh /usr/local/bin/entrypoint.sh

EXPOSE 6817/tcp
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]

################################################################################
FROM base-extra AS slurmd

SHELL ["bash", "-c"]

USER root
WORKDIR /tmp/

# Ref: https://slurm.schedmd.com/quickstart_admin.html#pkg_install
RUN --mount=type=cache,target=/var/cache/dnf,sharing=locked <<EOR
# Install Slurm Packages
set -xeuo pipefail
dnf -q -y install --setopt='install_weak_deps=False' \
  gawk socat \
  openssh-server \
  authselect sssd sssd-ad sssd-idp sssd-ipa sssd-krb5 sssd-ldap \
  krb5-pkinit \
  ./slurm-devel-[0-9]*.rpm \
  ./slurm-libpmi-[0-9]*.rpm \
  ./slurm-pam_slurm-[0-9]*.rpm \
  ./slurm-slurmd-[0-9]*.rpm \
  ./slurm-[0-9]*.rpm
rm *.rpm
# Configure
mkdir -p /var/spool/slurmd/
mkdir -p /etc/authselect
authselect create-profile slinky -b sssd
sed -i -E '/^(passwd|group):/ { /slurm/! s/(files)/\1 slurm/g }' /etc/authselect/custom/slinky/nsswitch.conf
authselect select custom/slinky with-mkhomedir --force
rm -f /etc/ssh/ssh_host_*
mkdir -p /usr/local/entrypoint.d/
EOR

COPY files/etc/supervisord.conf /etc/
COPY \
  files/etc/supervisord.d/fakesystemd.ini \
  files/etc/supervisord.d/slurmd.ini \
  files/etc/supervisord.d/sshd.ini \
  files/etc/supervisord.d/sssd.ini \
  /etc/supervisord.d/
COPY files/usr/local/bin/fakesystemd.sh /usr/local/bin/
COPY files/usr/local/bin/slurmd-entrypoint.sh /usr/local/bin/entrypoint.sh

EXPOSE 6818/tcp 22/tcp
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]

################################################################################
FROM base AS slurmdbd

SHELL ["bash", "-c"]

USER root
WORKDIR /tmp/

# Ref: https://slurm.schedmd.com/quickstart_admin.html#pkg_install
RUN --mount=type=cache,target=/var/cache/dnf,sharing=locked <<EOR
# Install Slurm Packages
set -xeuo pipefail
dnf -q -y install --setopt='install_weak_deps=False' \
  ./slurm-slurmdbd-[0-9]*.rpm \
  ./slurm-[0-9]*.rpm
rm *.rpm
EOR

EXPOSE 6819/tcp
ENTRYPOINT ["/usr/local/bin/tini", "-g", "--", "/usr/sbin/slurmdbd", "-D"]

################################################################################
FROM base AS slurmrestd

SHELL ["bash", "-c"]

USER root
WORKDIR /tmp/

# Ref: https://slurm.schedmd.com/quickstart_admin.html#pkg_install
RUN --mount=type=cache,target=/var/cache/dnf,sharing=locked <<EOR
# Install Slurm Packages
set -xeuo pipefail
dnf -q -y install --setopt='install_weak_deps=False' \
  ./slurm-slurmrestd-[0-9]*.rpm \
  ./slurm-[0-9]*.rpm
rm *.rpm
EOR

EXPOSE 6820/tcp
ENTRYPOINT ["/usr/local/bin/tini", "-g", "--", "/usr/sbin/slurmrestd"]
CMD ["0.0.0.0:6820"]

################################################################################
FROM ${PARENT_IMAGE} AS kubectl

SHELL ["bash", "-c"]

USER root
WORKDIR /tmp/

ADD https://dl.k8s.io/release/stable.txt kubernetes_stable.txt

# Ref: https://kubernetes.io/docs/tasks/tools/install-kubectl-linux/#install-using-native-package-management
RUN --mount=type=cache,target=/var/cache/dnf,sharing=locked <<EOR
# Install kubectl
set -xeuo pipefail
VERSION="$(cat kubernetes_stable.txt | grep -Eo '^v[0-9]+\.[0-9]+')"
cat <<EOF | tee /etc/yum.repos.d/kubernetes.repo
[kubernetes]
name=Kubernetes
baseurl=https://pkgs.k8s.io/core:/stable:/${VERSION}/rpm/
enabled=1
gpgcheck=1
gpgkey=https://pkgs.k8s.io/core:/stable:/${VERSION}/rpm/repodata/repomd.xml.key
EOF
dnf -q -y install --setopt='install_weak_deps=False' kubectl
rm *.txt
EOR

################################################################################
FROM base AS sackd

SHELL ["bash", "-c"]

USER root
WORKDIR /tmp/

COPY --from=kubectl /usr/bin/kubectl /usr/bin/

# Ref: https://slurm.schedmd.com/quickstart_admin.html#pkg_install
RUN --mount=type=cache,target=/var/cache/dnf,sharing=locked <<EOR
# Install Slurm Packages
set -xeuo pipefail
dnf -q -y install --setopt='install_weak_deps=False' \
  socat \
  ./slurm-sackd-[0-9]*.rpm \
  ./slurm-[0-9]*.rpm
rm *.rpm
# Prepare Directories
mkdir -p /run/slurm/
EOR

COPY files/etc/supervisord.conf /etc/
COPY \
  files/etc/supervisord.d/sackd.ini \
  files/etc/supervisord.d/fakesystemd.ini \
  /etc/supervisord.d/
COPY files/usr/local/bin/fakesystemd.sh /usr/local/bin/
COPY files/usr/local/bin/sackd-entrypoint.sh /usr/local/bin/entrypoint.sh

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]

################################################################################
FROM base-extra AS login

SHELL ["bash", "-c"]

USER root
WORKDIR /tmp/

COPY --from=kubectl /usr/bin/kubectl /usr/bin/

# Ref: https://slurm.schedmd.com/quickstart_admin.html#pkg_install
RUN --mount=type=cache,target=/var/cache/dnf,sharing=locked <<EOR
# Install Packages
set -xeuo pipefail
dnf -q -y install --setopt='install_weak_deps=False' \
  socat \
  openssh-server \
  authselect sssd sssd-ad sssd-idp sssd-ipa sssd-krb5 sssd-ldap \
  krb5-pkinit \
  ./slurm-sackd-[0-9]*.rpm \
  ./slurm-[0-9]*.rpm
rm *.rpm
# Configure
mkdir -p /run/slurm/
mkdir -p /etc/authselect
authselect create-profile slinky -b sssd
authselect select custom/slinky with-mkhomedir --force
rm -f /etc/ssh/ssh_host_*
mkdir -p /usr/local/entrypoint.d/
EOR

COPY files/etc/supervisord.conf /etc/
COPY \
  files/etc/supervisord.d/fakesystemd.ini \
  files/etc/supervisord.d/sackd.ini \
  files/etc/supervisord.d/sshd.ini \
  files/etc/supervisord.d/sssd.ini \
  /etc/supervisord.d/
COPY files/usr/local/bin/fakesystemd.sh /usr/local/bin/
COPY files/usr/local/bin/login-entrypoint.sh /usr/local/bin/entrypoint.sh

EXPOSE 22/tcp
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
