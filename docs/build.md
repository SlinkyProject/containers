# Build

## Table of Contents

<!-- mdformat-toc start --slug=github --no-anchors --maxlevel=6 --minlevel=1 -->

- [Build](#build)
  - [Table of Contents](#table-of-contents)
  - [Overview](#overview)
    - [Compatibility](#compatibility)
  - [Slurm](#slurm)
    - [With Custom Registry](#with-custom-registry)
    - [With Custom Slurm UID and GID](#with-custom-slurm-uid-and-gid)
  - [Development](#development)
  - [Multiple Architectures](#multiple-architectures)
    - [Emulation (QEMU)](#emulation-qemu)
    - [Multiple Native Nodes](#multiple-native-nodes)
  - [Extending the images with additional software](#extending-the-images-with-additional-software)

<!-- mdformat-toc end -->

## Overview

Instructions for building images via [docker bake].

### Compatibility

| Software      |                      Minimum Version                       |
| ------------- | :--------------------------------------------------------: |
| Docker Engine | [28.1.0](https://docs.docker.com/engine/release-notes/28/) |

## Slurm

Build Slurm from the selected Slurm version and Linux flavor.

```sh
cd ./schedmd/slurm/
export BAKE_IMPORTS="--file ./docker-bake.hcl --file ./$VERSION.hcl"
FLAVOR=$FLAVOR docker bake $BAKE_IMPORTS --print
FLAVOR=$FLAVOR docker bake $BAKE_IMPORTS
```

For example, the following will build Slurm 26.05 on Rocky Linux 9.

```sh
cd ./schedmd/slurm/
export BAKE_IMPORTS="--file ./docker-bake.hcl --file ./26.05.hcl"
FLAVOR=rockylinux9 docker bake $BAKE_IMPORTS --print
FLAVOR=rockylinux9 docker bake $BAKE_IMPORTS
```

Environment variables can be set to modify the build behavior or artifacts:

| Environment Variable | Build Type | Description                                                   |
| -------------------- | :--------: | ------------------------------------------------------------- |
| FLAVOR               |    Any     | Specify the Linux flavor to build (default: `rockylinux9`).   |
| REGISTRY             |    Any     | Specify the registry to tag the images with.                  |
| SUFFIX               |    Any     | Specify a suffix to append to the image tags.                 |
| SLURM_USER_UID       |    Any     | UID of the `slurm` account (default: `401`, must be nonzero). |
| SLURM_USER_GID       |    Any     | GID of the `slurm` account (default: `401`, may be `0`).      |
| GIT_REPO             |    Dev     | Specify the git repository to clone Slurm from.               |
| GIT_BRANCH           |    Dev     | Specify the git branch to switch to after cloning Slurm.      |

### With Custom Registry

Build Slurm from the selected Slurm version and Linux flavor.

```sh
export REGISTRY="my/registry"
cd ./schedmd/slurm/
export BAKE_IMPORTS="--file ./docker-bake.hcl --file ./$VERSION.hcl"
FLAVOR=$FLAVOR docker bake $BAKE_IMPORTS --print
FLAVOR=$FLAVOR docker bake $BAKE_IMPORTS
```

### With Custom Slurm UID and GID

Build all Slurm images with the same account IDs so daemons and authentication
agree on the identity of `slurm`. These are build-time settings; changing a
container's runtime UID/GID does not change its `/etc/passwd` or `/etc/group`.

```sh
cd ./schedmd/slurm/
FLAVOR=ubuntu26.04 SLURM_USER_UID=1234 SLURM_USER_GID=5678 SUFFIX=custom-user \
  docker buildx bake --file docker-bake.hcl \
  --file 26.05.hcl --load core
```

When deploying with the Slurm Operator Helm chart, set `slurmUser.uid=1234` and
`slurmUser.gid=5678` and use these custom images for the controller, accounting,
REST API, workers, login containers, and the controller reconfigure sidecar. The
chart's `slurmUser` values must match the IDs baked into the images; they do not
remap the account at startup. Use a distinct image tag for each identity.

## Development

Build Slurm from the selected repository and branch for a Slurm version and
Linux flavor.

Build Slurm from the selected Slurm version and Linux flavor.

```sh
export GIT_REPO=git@github.com:SchedMD/slurm.git
export GIT_BRANCH=master
cd ./schedmd/slurm/
export BAKE_IMPORTS="--file ./docker-bake.hcl --file ./$VERSION.hcl"
FLAVOR=$FLAVOR docker bake $BAKE_IMPORTS dev --print
FLAVOR=$FLAVOR docker bake $BAKE_IMPORTS dev --allow=ssh --set "*.ssh=default=$HOME/.ssh/id_ed25519"
```

## Multiple Architectures

Build Slurm images with the `multiarch` target:

```sh
cd ./schedmd/slurm/
export BAKE_IMPORTS="--file ./docker-bake.hcl --file ./$VERSION.hcl"
FLAVOR=$FLAVOR docker bake $BAKE_IMPORTS multiarch --print
FLAVOR=$FLAVOR docker bake $BAKE_IMPORTS multiarch
```

There are multiple ways to configure builders for multiple
[architectures/platforms][multi-platform].

### Emulation (QEMU)

A single machine can be configured to use QEMU to emulate different
architectures.

> [!NOTE]
> Emulation with QEMU can be much slower than native builds, especially for
> compute-heavy tasks like compilation and compression or decompression.

Install host dependencies.

```sh
# RPM (e.g. RHEL, CentOS, Rocky Linux, Alma Linux)
sudo dnf install -y qemu-user-binfmt qemu-user-static
# DEB (e.g. Debian, Ubuntu)
sudo apt-get install -y binfmt-support qemu-user-static
```

Configure QEMU with docker:

```sh
docker run --rm --privileged tonistiigi/binfmt --install all
docker run --rm --privileged multiarch/qemu-user-static --reset -p yes
```

Create a docker builder for QEMU to use:

```sh
docker buildx create --name multiarch --bootstrap
docker buildx inspect multiarch
```

Build Slurm images:

```sh
cd ./schedmd/slurm/
export BAKE_IMPORTS="--file ./docker-bake.hcl --file ./$VERSION.hcl"
FLAVOR=$FLAVOR docker bake $BAKE_IMPORTS --builder multiarch multiarch --print
FLAVOR=$FLAVOR docker bake $BAKE_IMPORTS --builder multiarch multiarch
```

> [!WARNING]
> Compiling Slurm with QEMU can take more than 1 hour instead of a few minutes
> on a native architecture.

### Multiple Native Nodes

The following command creates a multi-node builder from Docker contexts named
node-amd64 and node-arm64. This example assumes that you've already added those
contexts.

```sh
docker buildx ls
docker buildx create --name multiarch node-amd64
docker buildx create --name multiarch --append node-arm64
```

Build Slurm images:

```sh
cd ./schedmd/slurm/
export BAKE_IMPORTS="--file ./docker-bake.hcl --file ./$VERSION.hcl"
FLAVOR=$FLAVOR docker bake $BAKE_IMPORTS --builder multiarch multiarch --print
FLAVOR=$FLAVOR docker bake $BAKE_IMPORTS --builder multiarch multiarch
```

## Extending the images with additional software

Image build stages may also be added or modified to manage custom software
present in images. It is generally advisable to keep the size and complexity of
each stage minimal, in order to reduce image build time and improve the number
of stages that can be reused between builds. Furthermore, changes should be made
in the most specific stage possible. For example, installing JupyterLab for
users should be done in a layer that is specific to the `slurmd` or `login`
targets, so that it is not installed unnecessarily in `slurmctld` or `slurmdbd`
images, increasing image size.

The following is an example of how the `base-extra` stage could be modified for
the installation of additional software, specifically PyTorch and JupyterLab:

```dockerfile
FROM base AS base-extra

SHELL ["bash", "-c"]

RUN  --mount=type=cache,target=/var/cache/dnf,sharing=locked <<EOR
# Install Extra Packages
set -xeuo pipefail
dnf -q -y install \
    python3 \
    python3-pip
pip3 install torch torchvision --index-url https://download.pytorch.org/whl/cu126
EOR
```

After modifying the `base-extra` layer, build the `slurmd` and `login` images:

```bash
cd ./schedmd/slurm/
export BAKE_IMPORTS="--file ./docker-bake.hcl --file ./26.05.hcl"
FLAVOR=rockylinux9 docker bake $BAKE_IMPORTS slurmd login --print
FLAVOR=rockylinux9 docker bake $BAKE_IMPORTS slurmd login
```

<!-- Links -->

[docker bake]: https://docs.docker.com/build/bake/introduction/
[multi-platform]: https://docs.docker.com/build/building/multi-platform/
