#!/usr/bin/env python3
"""
Install NVIDIA's open driver and CUDA into a running systems-devenv guest
=========================================================================

NVIDIA's licenses do not allow publishing the driver's libraries and CUDA in
an image, so this runs on the machine that boots the NVIDIA guest, on a copy
of the derived guest. Installs NVIDIA's apt keyring, checked against the
lock's digest, then, from the repository the lock names, the pinning package
of the lock's driver version, the headless open driver, whose DKMS package
builds its modules for our kernel here, and the lock's CUDA toolkit. The
patches in guest-nvidia/patches/<driver> are applied to the DKMS package's
source before DKMS builds it, for a kernel newer than the driver. Checks
that modinfo gives the DKMS build of every NVIDIA module for our kernel,
puts nvcc on the PATH of every login, and installs the guest checks,
nvidia-guest-check and its sources, from guest-nvidia/tests.

Retargetable: false
-------------------
"""

import errno
import logging as log
from argparse import ArgumentParser
from pathlib import Path

TESTS = Path(__file__).resolve().parents[2] / "guest-nvidia" / "tests"
PATCHES = Path(__file__).resolve().parents[2] / "guest-nvidia" / "patches"
REMOTE = "/tmp/systems-devenv-nvidia"
MODULES = ["nvidia", "nvidia_uvm", "nvidia_modeset", "nvidia_drm", "nvidia_peermem"]
CUDA_BIN = "/usr/local/cuda/bin"


def add_args(parser: ArgumentParser):
    pass


def packages(lock: dict):
    """The apt packages, with versions, that make the NVIDIA stack of 'lock',
    the lock's '[lock.nvidia]'"""

    return [
        f"nvidia-driver-pinning-{lock['driver']}",
        "nvidia-headless-open",
        f"cuda-toolkit-{lock['cuda']}={lock['cuda_version']}",
    ]


def patches(lock: dict):
    """The patches to the DKMS source of the lock's driver, in the order to
    apply them"""

    return sorted((PATCHES / lock["driver"]).glob("*.patch"))


def main(args, cijoe):
    """Install the NVIDIA stack and the checks, and verify the modules"""

    lock = cijoe.getconf("lock.nvidia", None)
    kernel = cijoe.getconf("lock.kernel.release", "")
    if not lock or not kernel:
        log.error("the config has no lock.nvidia or lock.kernel.release")
        return errno.EINVAL

    err, _ = cijoe.run(f"mkdir -p {REMOTE}")
    if err:
        return err
    for path in [*sorted(TESTS.iterdir()), *patches(lock)]:
        if not cijoe.put(str(path), f"{REMOTE}/{path.name}"):
            return errno.EIO

    keyring = f"{REMOTE}/{lock['keyring']}"
    err, _ = cijoe.run(
        f"curl -fsSL -o {keyring} {lock['repo']}/{lock['keyring']} && "
        f"echo '{lock['keyring_sha256']}  {keyring}' | sha256sum -c - && "
        f"dpkg -i {keyring}"
    )
    if err:
        log.error("NVIDIA's keyring is missing or not the one the lock names")
        return err

    err, _ = cijoe.run(
        "export DEBIAN_FRONTEND=noninteractive && apt-get -qy update && "
        f"apt-get -qy install --no-install-recommends {packages(lock)[0]} nvidia-kernel-common"
    )
    if err:
        return err

    # Unpacked, not configured, so DKMS builds the patched source; what it
    # depends on is installed above, so apt configures it below
    if patches(lock):
        err, _ = cijoe.run(
            f"cd {REMOTE} && apt-get -qy download nvidia-dkms-open && "
            "dpkg --unpack nvidia-dkms-open_*.deb && "
            f"for p in {' '.join(f'{REMOTE}/{p.name}' for p in patches(lock))}; do "
            f'patch -d /usr/src/nvidia-{lock["driver"]} -p1 --forward < "$p" || exit 1; done'
        )
        if err:
            log.error(f"a patch in {PATCHES / lock['driver']} does not apply")
            return err

    err, _ = cijoe.run(
        "export DEBIAN_FRONTEND=noninteractive && "
        f"apt-get -qy install --no-install-recommends {' '.join(packages(lock))}"
    )
    if err:
        return err

    # Every NVIDIA module must be the DKMS build for our kernel
    err, _ = cijoe.run(
        f"dkms status; for m in {' '.join(MODULES)}; do "
        f'p=$(modinfo -k {kernel} -n "$m") || exit 1; echo "$m: $p"; '
        'case "$p" in */updates/dkms/*) ;; *) echo "$m is not the DKMS build"; exit 1 ;; esac; '
        "done"
    )
    if err:
        log.error(f"an NVIDIA module is not the DKMS build for {kernel}")
        return err

    # SSH logins read /etc/environment, cijoe's included
    err, _ = cijoe.run(
        f"grep -q '{CUDA_BIN}' /etc/environment || "
        f"sed -i 's|^PATH=\"|PATH=\"{CUDA_BIN}:|' /etc/environment && "
        f"grep -q '{CUDA_BIN}' /etc/environment && {CUDA_BIN}/nvcc --version"
    )
    if err:
        log.error(f"no nvcc in {CUDA_BIN}, or the PATH in /etc/environment lacks it")
        return err

    err, _ = cijoe.run(
        f"install -D -m 0755 {REMOTE}/nvidia-guest-check /usr/local/bin/nvidia-guest-check && "
        f"install -D -m 0644 -t /usr/share/nvidia-guest-tests {REMOTE}/*.cu"
    )
    if err:
        return err

    return cijoe.run(f"rm -rf {REMOTE} && apt-get clean")[0]
