# systems-devenv

[![ci](https://github.com/refenv/systems-devenv/actions/workflows/ci.yml/badge.svg)](https://github.com/refenv/systems-devenv/actions/workflows/ci.yml)
[![version](https://img.shields.io/github/v/tag/refenv/systems-devenv?label=version&sort=semver)](https://github.com/refenv/systems-devenv/tags)
[![host](https://img.shields.io/badge/ghcr.io-host-blue?logo=docker)](https://github.com/orgs/refenv/packages/container/package/systems-devenv%2Fhost)
[![guest](https://img.shields.io/badge/ghcr.io-guest--ubuntu--2610-blue?logo=docker)](https://github.com/orgs/refenv/packages/container/package/systems-devenv%2Fguest-ubuntu-2610)
[![license](https://img.shields.io/badge/license-BSD--3--Clause-blue.svg)](LICENSE)
[![REUSE](https://img.shields.io/badge/REUSE-compliant-green.svg)](REUSE.toml)

> *This is my env. There are many like it, but this one is mine.*

systems-devenv is two images, a host container and a guest disk image, that
boot a guest with an emulated GPU, an emulated RDMA NIC and up to eleven
emulated NVMe controllers. On the compute rig, a store by the GPU reaches
the doorbells of an NVMe controller, which [device-initiated
I/O](https://refenv.github.io/upstreaming.html) needs. The images run the
same way on your own machine and in CI, and need no GPU, RDMA NIC or KV
drive in the machine.

systems-devenv continues [xnvme-devenv](https://github.com/xnvme/xnvme-devenv)
from its v0.16.0. Images up to that version stay at
`ghcr.io/xnvme/xnvme-devenv`; later ones are published here.

## ✨ What you get

The two images are released together. The **host** container emulates the
hardware. The **guest** is the OS your code runs on, booted inside it with
that hardware plugged in.

### 🏗️ The host: what is emulated, and how it gets in

The host is nosi's `ubuntu-2604-docker`, Ubuntu 26.04 LTS as an OCI image,
carrying stock [QEMU](https://www.qemu.org/), OVMF and cijoe, plus QEMU
11.2 with our vfio-user patches, which runs the guests, and the device
servers below. It runs on your own machine or as a GitHub Actions job
container.

🚀 **An AMD Pensando ionic NIC.**
[rocm-ernic](https://github.com/refenv/rocm-ernic) emulates it over
vfio-user, and its server runs an NVMe/RDMA target that the NIC connects to.

🎮 **An AMD Instinct MI455X.** rocjitsu, from
[rocm-systems](https://github.com/refenv/rocm-systems), emulates the gfx1250
GPU, including its VRAM, over vfio-user.

💾 **NVMe across the command sets.** Eleven controllers, each at a fixed BDF:

* 📦 NVM, also with a large MDTS
* 🧱 ZNS, with zone random write areas
* 🎯 FDP, in a subsystem with eight reclaim unit handles
* 🔑 KV, served by vfu_kvssd from
  [vfio-user-kvssd](https://github.com/safl/vfio-user-kvssd), as QEMU has
  no KV
* 🛡️ end-to-end protection: PI types 1, 2 and 3, extended LBA, 64b guard

🔐 **UEFI Secure Boot and TPM 2.0.** OVMF with Microsoft's keys and a TPM
backed by swtpm, for Windows 11 guests.

🔌 **Three ways a device gets in:**

* 🖥️ **emulated** by QEMU: NVMe controllers, PCIe switches, the TPM
* 🧩 **served over vfio-user** by a server in the host container: rocjitsu,
  rocm-ernic, vfu_kvssd
* 🔧 **passed through with vfio-pci**: the machine's own NVMe drive, in the
  same guest as the emulated rigs, checked by its serial, and not passed
  through when the host has it mounted, and on `compute-node-passthru` the
  machine's own GPU

### 🐧 The guest: the OS your code runs on

The guest this repository ships is derived from nosi's `ubuntu-2610-rocm`,
booting a kernel built for these devices. It is the guest for Linux
development against the emulated GPU and NIC. It is not the only guest the
rigs boot; see [Your guest, our rig](#-your-guest-our-rig).

🐧 **Linux 7.4**, from [refenv/linux](https://github.com/refenv/linux)
(`refenv/v7.4-1`), whose io_uring reads and writes directly into GPU memory.
The kernel is configured with iommufd and the vfio-pci device cdev, PCI
P2PDMA, dma-buf heaps and udmabuf, and the NVMe/TCP and NVMe/RDMA initiators
and targets. What it carries is in [The guest kernel](#the-guest-kernel).

🧩 **Drivers built by DKMS for that kernel:**

* 🧠 amdgpu, with the GC 12.1 fixes
* 📡 `ionic-ernic`, the RDMA NIC's driver
* 🧪 [uPCIe](https://github.com/safl/upcie) v0.13.0's experimental modules,
  `dmabuf_import` and `iommu_map_pa`

🎛️ **ROCm 10 and the RDMA userspace**, from the Ubuntu archive: `rocm-dev`,
`rocminfo` and `amd-smi`, rdma-core with the ionic provider, and perftest.

🛠️ **nosi's curated toolset.** [nosi](https://github.com/refenv/nosi), the
**N**iche **O**perating **S**ystem **I**mages, builds both images with its
headless base: gcc, clang, rustc and zig, meson, ninja, cmake and cargo, gdb
with gdb-dashboard and lldb, perf, strace and valgrind, nvme-cli and
smartmontools, and the vfio, hugepages and IOMMU setup for user-space PCI
drivers. See the [catalog](https://refenv.github.io/nosi).

### 🔗 Together: data paths you can test without the hardware

* ⚡ **NVMe to VRAM.** io_uring moves data between an NVMe drive and the GPU's
  VRAM through dma-buf.
* 🌊 **RDMA into VRAM.** The NIC does RDMA WRITE, READ and SEND into and out
  of VRAM, and its server confirms the bytes went through VRAM, not system
  memory.
* 🧮 **Compute.** A GEMM runs on the emulated GPU through HIP.
* 🚀 **NVMe/RDMA.** The guest's kernel initiator discovers the NIC's target.
* 🌐 **NVMe/TCP.** The guest exports a controller through `nvmet-tcp`,
  connects to it, and reads back through PCIe what it wrote through TCP. It is
  also ready for xNVMe's SPDK tests: hugepages, vfio-pci binding and
  `uio_pci_generic`.

### 🪟 Your guest, our rig

The rigs are not tied to the guest shipped here. A rig adds topology and
devices to whatever guest a consumer boots, and the host container runs it
the same way:

* 🐧 **Linux**: the shipped guest, or any other, such as the Debian 13 guest
  xNVMe verifies its transports on with a stock kernel
* 😈 **FreeBSD**: xNVMe's FreeBSD 14 guest boots on the same NVMe rigs
* 🪟 **Windows**: xNVMe's Windows 11 guest boots on `uefi-secureboot-tpm`,
  layered on a storage rig, for its Secure Boot firmware and TPM 2.0

xNVMe's CI uses all three, so one host container covers its Linux, FreeBSD
and Windows jobs. For Linux development on the emulated GPU and NIC, the
shipped guest is the one to use, and the one the sections above
describe.

✅ **Qualified before it ships.** Every release boots the guest under the
host container and passes the checks on the emulated rigs before either
image is published.

## The images

`lock.toml` pins the two nosi base images and the debs that the images
install from their producers' releases. How the images are made from those
inputs, and how the projects that produce them depend on each other, is in
the refenv documentation: [systems-devenv: how a release is
made](https://refenv.github.io/systems-devenv-release.html).

| Image | What |
| ----- | ---- |
| guest | nosi's `ubuntu-2610-rocm` booting our kernel, 7.4, and the guest drivers built for it by DKMS: `ionic-ernic`, the amdgpu GC 12.1 fixes and upcie's modules, plus the rocjitsu firmware stubs and options |
| host  | nosi's `ubuntu-2604-docker`, which has stock QEMU and cijoe, with QEMU 11.2 from the deb `qemu-refenv`, whose `qemu-system-x86_64` is linked from `/usr/local/bin`, ahead of Ubuntu's on PATH, and the vfio-user servers: rocm-ernic, rocjitsu, vfu_kvssd |

The two are released together under one tag, because a mismatch between them
does not always fail a build: the rocm-ernic server and its guest driver,
rocjitsu and its firmware, our kernel and the modules built for it. xNVMe
pins one tag for both.

The guest runs only as a virtual machine and is never flashed onto a
physical machine, so it may carry emulation settings that nosi must not. A
physical machine installs the producers' debs instead: refenv/linux's kernel
debs, or, when it already runs a 7.4 kernel, the DKMS debs alone.

How xNVMe uses these environments, in CI and to reproduce a CI job on your
own machine, is in xNVMe's documentation:
[Continuous Integration](https://xnvme.io/contributing/ci/index.html).

## Patches

The images carry patches to other people's projects, released from a fork
or bundled in a release of our own. The table lists each patch, what it
enables in the images, and whether upstream has it. The kernel's patches are
listed in [The guest kernel](#the-guest-kernel).

| Project and release | Patch | What it enables | Upstream |
| ------------------- | ----- | --------------- | -------- |
| rocm-ernic, [refenv/rocm-ernic](https://github.com/refenv/rocm-ernic) `refenv/v0.2.0+git20261023.cddb171f54-2` | server: serve DMA into another vfio-user device's BAR | The NIC's server maps rocjitsu's VRAM BAR from the memfd that `--peer-memory` names, so the NIC does RDMA into and out of VRAM. QEMU shares that BAR without a file descriptor, which the server cannot map. | not proposed |
| rocm-ernic | ionic: stage the DKMS tree without building it, for one series only | The guest driver as the deb `ionic-ernic-7.4-dkms`, which DKMS builds for the guest's kernel | not proposed |
| rocm-ernic | five CI and packaging commits | The server and guest driver debs that `lock.toml` pins | not proposed; upstream's nightly release has the server deb and no guest driver deb |
| rocjitsu, [refenv/rocm-systems](https://github.com/refenv/rocm-systems) `refenv/v0.3.0+git20261218.a726c4dc6a-2` | fix(rocjitsu): report a guest memory access that faults, and three commits that build on it | rocjitsu's log names the address of a GPU access that no DMA window covers, and names the GPU when one server serves several | under review |
| rocjitsu | fix(rocjitsu): resume an AQL queue from its write pointer on ADD_QUEUE | A GPU program that submits a packet while KFD evicts its process does not hang | under review |
| rocjitsu | build(rocjitsu): take the VFIO guest firmware builder from 730bc62d60 | The firmware fixtures that amdgpu needs to bring up GC 12.1 under rocjitsu, in the deb `rocjitsu-guest-firmware` | on an upstream branch that is not merged |
| rocjitsu | build(rocjitsu): fetch libvfio-user from refenv/libvfio-user | rocjitsu links the libvfio-user below, with `VFU_SGL_POSTED` and the DMA unmap fix | not proposed |
| rocjitsu | feat(rocjitsu): send a store to an unmapped writable window as a posted DMA write | rocjitsu sends a GPU store into a window that x-peer-mmio shares, such as an NVMe doorbell, to QEMU as a posted DMA write | not proposed |
| rocjitsu | fix(rocjitsu): give the GC 12.1 MEC fixture the name Linux 7.4 requests | amdgpu on Linux 7.4 finds the MEC firmware | not proposed |
| rocjitsu | fix(rocjitsu): give gfx1250 a GPU clock counter | amdgpu reads a GPU clock counter that advances, so `hipEventElapsedTime()` measures a GPU program | not proposed |
| rocjitsu | ten CI commits | The host and firmware debs, a guest VRAM limit equal to rocjitsu's 2 GiB VRAM BAR, so that every VRAM buffer stays reachable through the BAR, and an amdgpu IP block mask that enables MES on Linux 7.4 | not proposed |
| QEMU 11.2.0, [refenv/qemu](https://github.com/refenv/qemu) `refenv/v11.2.0-3`, as the deb `qemu-refenv` | vfio-user: support twin-socket mode | A server's DMA requests and the client's replies to them travel on a second socket, so a server that waits for a reply does not read a client command in its place. A server needs this when it calls `vfu_sgl_read()` or `vfu_sgl_write()` without `VFU_SGL_POSTED`. | not proposed |
| QEMU | vfio-user: send no reply to a failed request that asked for none | QEMU logs a posted DMA write that fails as a guest error, instead of sending the server a reply that the server does not read | not proposed |
| QEMU | vfio-user: add x-peer-mmio to map other PCI devices' BARs for DMA | A vfio-user server can write to another PCI device's BAR, so a GPU store to the doorbell of an NVMe controller that QEMU emulates reaches the controller. | not proposed |
| QEMU | vfio-user: map peer BARs that a vIOMMU maps for the device | The GPU store reaches the controller when the guest's vIOMMU translates the GPU's DMA | not proposed |
| QEMU | refenv: build the x86_64 system emulator as the qemu-refenv deb | The deb `qemu-refenv`, which installs QEMU under `/opt/qemu-refenv` beside Ubuntu's QEMU | not proposed |
| libvfio-user, [refenv/libvfio-user](https://github.com/refenv/libvfio-user) `refenv/v0.0.1-1`, built into rocjitsu | dma: remove every region inside the range of a DMA unmap | rocjitsu removes every region inside the range of a DMA_UNMAP, which QEMU sends behind the intel-iommu with `caching-mode=on` | not proposed |
| libvfio-user | dma: add VFU_SGL_POSTED for a write that waits for no reply | rocjitsu sends a store to another device's BAR as a posted write, and does not deadlock when QEMU waits on rocjitsu | not proposed |
| [safl/vfio-user-kvssd](https://github.com/safl/vfio-user-kvssd) v0.1.12 | `patches/0001-libvfio-user-dma-range-unmap.patch`, applied to its libvfio-user submodule: a DMA_UNMAP removes every region it overlaps | The KV device in a guest behind the intel-iommu with `caching-mode=on`, where QEMU maps 4 KiB pages one at a time and unmaps many of them with one DMA_UNMAP. vfio-user-kvssd can drop the patch once it builds against refenv/libvfio-user. | not proposed |

## The guest kernel

The guest boots Linux 7.4.0-refenv1, released by
[refenv/linux](https://github.com/refenv/linux) from its `refenv/artifacts`
branch as the tag `refenv/v7.4-1`. Its config starts from the config of
Ubuntu 26.10's kernel `7.3.0-9-generic`. The refenv documentation lists how
its config differs from Ubuntu's: [The kernel config of
refenv/linux](https://refenv.github.io/forks.html#the-kernel-config-of-refenv-linux).
The io_uring dma-buf series, which io_uring needs to read and write between
an NVMe drive and GPU memory, is in mainline from v7.4-rc1.

| Patches on v7.4 | Why the guest needs them | In mainline |
| --------------- | ------------------------ | ----------- |
| drm/amdgpu: set up the register remap on SOC v1.0 | KFD returns -ENOMEM for ROCr's allocation of the MMIO remap page on GC 12.1 | no |
| drm/amdkfd: fall back to the dummy cache info on GC 12.1 | rocjitsu's IP discovery table has no cache sizes, and ROCr aborts without them | no |
| drm/amdgpu: set up GC 12.1 memory partitions in the in-tree build | gfx_v12_1 hw_init finds no compute partition mode | no |
| drm/amdkfd: allocate a userptr on a VM_IO VMA as a doorbell BO, ported from AMD's amdgpu-dkms 7.1.3 | KFD returns -EFAULT when HIP registers a PCIe BAR page with `hipHostRegisterIoMemory`, which a HIP kernel needs to write an NVMe controller's doorbells | no |
| drm/amdgpu: report no memory ECC when there is no VBIOS | amdgpu dereferences a NULL pointer at init, since Linux 7.4 queries RAS on GC 12.1 and the guest has no VBIOS | no |
| drm/amdkfd: DMA-map a doorbell BO outside the GPU's doorbell BAR | behind an IOMMU that translates for the GPU, the GPU's store to the registered page does not reach the controller | no |

Device-initiated I/O, in which a device drives another device with no part
of a command on the CPU, needs a store by one device to reach another
device's BAR, such as a GPU's store to an NVMe controller's doorbell,
whatever the device and its runtime. `make qualify-compute` checks such a
store with a HIP kernel on rocjitsu's GPU. The guests boot with iommu=pt, so
`make qualify-compute` runs its checks twice: as `qualify-compute-pt` with
the GPU in the identity domain, and as `qualify-compute-dma` with the GPU's
IOMMU group switched to a DMA domain before amdgpu binds the GPU. In each
run, the HIP kernel stores to a doorbell of the NVMe controller at
0000:03:00.0, and the run finds the store in QEMU's trace. The store reaches
the controller because the compute rig sets x-peer-mmio on the GPU.
`cluster-node-emulated` does not set x-peer-mmio, so on that rig the store
does not reach the controller and the HIP kernel does not complete;
rocjitsu's log, which `make logs` prints, reports the store as an access
that no DMA window covers.

amdgpu gets into the guest as the deb `amdgpu-refenv-7.4-dkms`, released from
the same tag. DKMS builds it from the branch's `drivers/gpu/drm/amd` and
installs it under `updates/dkms`, where it takes precedence over the
kernel's own amdgpu. The deb builds for any 7.4 kernel. Ubuntu 26.10's
stock kernel is 7.3, so a machine on it gets the amdgpu changes only by
booting ours.

## Rigs

A rig is what a guest boots with: its PCIe topology and the devices on it.
Each rig is a cijoe config under `rigs/`, shipped in the host container at
`/opt/systems-devenv/rigs`. `cijoe/scripts/rig.py` describes the format. A rig
is named for the machine it stands in for and where its devices come from.

| Rig | PCIe topology | Devices, and how each gets in | Qualified by |
| --- | ------------- | ----------------------------- | ------------ |
| `cluster-node-emulated` | a switch on one root port, three downstream ports | RDMA NIC (rocm-ernic, vfio-user), GPU (rocjitsu, vfio-user, plugged after boot), NVMe (QEMU) | `make qualify-cluster` |
| `compute-node-emulated` | a switch on one root port, two downstream ports | NVMe at 0000:03:00.0 (QEMU), GPU (rocjitsu, vfio-user, plugged after boot) | `make qualify-compute` |
| `storage-node-emulated` | eleven root ports, one per controller, at 0000:01:00.0 to 0000:0b:00.0 | ten NVMe controllers, one per command set and format (QEMU), and a KV one (vfu_kvssd, vfio-user) | `make qualify-pcie`, `make qualify-tcp` |
| `rdma-node-emulated` | one root port | RDMA NIC whose far end is an NVMe/RDMA target (rocm-ernic, vfio-user) | `make qualify-rdma` |
| `rdma-pair-emulated` | two guests, one root port each | an RDMA NIC in each guest (rocm-ernic, vfio-user), the NICs connected by rocm-ernic's TCP mesh and their Ethernet on one host bridge | `make qualify-rdma-pair` |
| `storage-node-passthru` | one root port | the machine's own NVMe drive (vfio-pci) | `make qualify-passthru` |
| `compute-node-passthru` | a switch on one root port, two downstream ports | NVMe at 0000:03:00.0 and NVIDIA GPU at 0000:04:00.0, both the machine's own (vfio-pci) | `make qualify-nvidia` |
| `uefi-secureboot-tpm` | none; layered on another rig | UEFI firmware with Microsoft's Secure Boot keys, and TPM 2.0 (OVMF and swtpm) | |

### Topologies

The diagram shows how the two images fit together on every rig:

```mermaid
flowchart LR
  subgraph host["🏗️ host container: nosi ubuntu-2604-docker"]
    qemu["🖥️ QEMU<br/>NVMe controllers, PCIe switches"]
    vfu["🧩 vfio-user servers<br/>rocjitsu GPU, rocm-ernic NIC, vfu_kvssd KV"]
    pci["🔧 vfio-pci<br/>the machine's own NVMe drive"]
  end
  subgraph guest["🐧 guest: nosi ubuntu-2610-rocm"]
    kernel["Linux 7.4<br/>amdgpu, ionic-ernic, uPCIe via DKMS"]
    user["ROCm 10, rdma-core, your code"]
  end
  qemu --> kernel
  vfu --> kernel
  pci --> kernel
  kernel --> user
```

The diagrams below are drawn from the rig files. Each switch and each
device without a `port` sits on a root port of its own, named as `rig.py`
names it. Green is emulated by QEMU, blue is served over vfio-user, orange
is passed through with vfio-pci. A dashed arrow from a port is a device
plugged after boot.

<details>
<summary><code>cluster-node-emulated</code></summary>

```mermaid
flowchart TD
  rc["root complex"] --> p2p_rp["p2p_rp<br/>root port"]
  p2p_rp --> p2p_up["p2p_up<br/>switch upstream port"]
  p2p_up --> p2p_dn0["p2p_dn0"]
  p2p_up --> p2p_dn1["p2p_dn1"]
  p2p_up --> p2p_dn2["p2p_dn2"]
  p2p_dn0 --> nic0["nic0: RDMA NIC<br/>rocm-ernic, loopback backend"]:::vfiouser
  p2p_dn1 -.-> gpu0["gpu0: GPU<br/>rocjitsu, gfx1250 MI455X config"]:::vfiouser
  p2p_dn2 --> nvme0["nvme0: NVMe, NVM<br/>serial beef00ff"]:::qemu
  nic0 -. "peer memory: first 2G of VRAM" .-> gpu0
  classDef qemu fill:#d4f4dd,stroke:#2e7d32,color:#000
  classDef vfiouser fill:#d6e6ff,stroke:#1565c0,color:#000
```

</details>

<details>
<summary><code>compute-node-emulated</code></summary>

```mermaid
flowchart TD
  rc["root complex"] --> p2p_rp["p2p_rp<br/>root port"]
  p2p_rp --> p2p_up["p2p_up<br/>switch upstream port"]
  p2p_up --> p2p_dn0["p2p_dn0"]
  p2p_up --> p2p_dn1["p2p_dn1"]
  p2p_dn0 --> nvme0["nvme0: NVMe, NVM<br/>serial beef00ff, 0000:03:00.0"]:::qemu
  p2p_dn1 -.-> gpu0["gpu0: GPU<br/>rocjitsu, gfx1250 MI455X config"]:::vfiouser
  classDef qemu fill:#d4f4dd,stroke:#2e7d32,color:#000
  classDef vfiouser fill:#d6e6ff,stroke:#1565c0,color:#000
```

</details>

<details>
<summary><code>storage-node-emulated</code></summary>

The controllers are at 0000:01:00.0 to 0000:0b:00.0, in the order shown.

```mermaid
flowchart TD
  rc["root complex"]
  rc --> nvme0_rp["nvme0_rp"] --> nvme0["nvme0: NVMe, NVM<br/>beef0000"]:::qemu
  rc --> nvme1_rp["nvme1_rp"] --> nvme1["nvme1: NVMe, ZNS with ZRWA<br/>beef0001"]:::qemu
  rc --> nvme2_rp["nvme2_rp"] --> nvme2["nvme2: NVMe, KV<br/>vfu_kvssd"]:::vfiouser
  rc --> nvme3_rp["nvme3_rp"] --> nvme3["nvme3: NVMe, NVM, for NVMe/TCP<br/>beef0003"]:::qemu
  rc --> nvme4_rp["nvme4_rp"] --> nvme4["nvme4: NVMe, NVM, large MDTS<br/>beef0004"]:::qemu
  rc --> nvme5_rp["nvme5_rp"] --> nvme5["nvme5: NVMe, FDP<br/>beef0005"]:::qemu
  rc --> nvme6_rp["nvme6_rp"] --> nvme6["nvme6: NVMe, NVM, PI type 1<br/>beef0006"]:::qemu
  rc --> nvme7_rp["nvme7_rp"] --> nvme7["nvme7: NVMe, NVM, PI type 2<br/>beef0007"]:::qemu
  rc --> nvme8_rp["nvme8_rp"] --> nvme8["nvme8: NVMe, NVM, PI type 3<br/>beef0008"]:::qemu
  rc --> nvme9_rp["nvme9_rp"] --> nvme9["nvme9: NVMe, NVM, PI type 1, extended LBA<br/>beef0009"]:::qemu
  rc --> nvme10_rp["nvme10_rp"] --> nvme10["nvme10: NVMe, NVM, PI type 1, 64b guard<br/>beef0010"]:::qemu
  nvme5_subsys["nvme5_subsys: nvme-subsys, FDP on<br/>on no bus"]:::qemu -.- nvme5
  classDef qemu fill:#d4f4dd,stroke:#2e7d32,color:#000
  classDef vfiouser fill:#d6e6ff,stroke:#1565c0,color:#000
```

</details>

<details>
<summary><code>rdma-node-emulated</code></summary>

```mermaid
flowchart TD
  rc["root complex"] --> nic0_rp["nic0_rp<br/>root port"]
  nic0_rp --> nic0["nic0: RDMA NIC<br/>rocm-ernic, nvmeof backend"]:::vfiouser
  nic0 -- "emulated RDMA wire" --> target["NVMe/RDMA target in the server<br/>nvmet-test at 192.168.200.1:4420"]
  classDef vfiouser fill:#d6e6ff,stroke:#1565c0,color:#000
```

</details>

<details>
<summary><code>rdma-pair-emulated</code></summary>

```mermaid
flowchart TD
  subgraph qualify["guest qualify"]
    nic0["nic0: RDMA NIC<br/>192.168.200.10"]:::vfiouser
  end
  subgraph peer["guest peer"]
    nic1["nic1: RDMA NIC<br/>192.168.200.20"]:::vfiouser
  end
  nic0 -- "RDMA: rocm-ernic TCP mesh<br/>nic0's server the manager" --- nic1
  nic0 -- "Ethernet: ernictap0" --> br["host bridge ernicbr0"]
  nic1 -- "Ethernet: ernictap1" --> br
  classDef vfiouser fill:#d6e6ff,stroke:#1565c0,color:#000
```

</details>

<details>
<summary><code>storage-node-passthru</code></summary>

```mermaid
flowchart TD
  rc["root complex"] --> nvme0_rp["nvme0_rp<br/>root port"]
  nvme0_rp --> nvme0["nvme0: NVMe, NVM<br/>the machine's own drive, host BDF given"]:::vfiopci
  classDef vfiopci fill:#ffe0b2,stroke:#e65100,color:#000
```

</details>

<details>
<summary><code>compute-node-passthru</code></summary>

```mermaid
flowchart TD
  rc["root complex"] --> p2p_rp["p2p_rp<br/>root port"]
  p2p_rp --> p2p_up["p2p_up<br/>switch upstream port"]
  p2p_up --> p2p_dn0["p2p_dn0"] & p2p_dn1["p2p_dn1"]
  p2p_dn0 --> nvme0["nvme0: NVMe, NVM, 0000:03:00.0<br/>the machine's own controller, host BDF given"]:::vfiopci
  p2p_dn1 --> gpu0["gpu0: NVIDIA GPU, 0000:04:00.0<br/>the machine's own, host BDF given"]:::vfiopci
  classDef vfiopci fill:#ffe0b2,stroke:#e65100,color:#000
```

</details>

<details>
<summary><code>uefi-secureboot-tpm</code></summary>

`uefi-secureboot-tpm` adds no PCIe device. It is layered on another rig.

```mermaid
flowchart LR
  rig["the rig it is layered on"] --- firmware["firmware: OVMF with Microsoft's keys<br/>pflash drives, on no bus"]:::qemu
  rig --- tpm0["tpm0: tpm-tis, TPM 2.0<br/>on no PCIe bus"]:::qemu
  tpm0 --- swtpm["swtpm<br/>server in the host container"]
  classDef qemu fill:#d4f4dd,stroke:#2e7d32,color:#000
```

</details>

The `rig_*` scripts in `cijoe/scripts` start a guest with a rig, plug and
unplug its devices, and kill it with its servers. They install as the cijoe
package `systems_devenv`, with the devbind and iommu they pass devices through
with. A consumer adds them to its cijoe with
`pipx inject <venv> /opt/systems-devenv/cijoe` in the host container, or from
a checkout on any other host, and uses them as
`systems_devenv.rig_guest_start` and so on. `compute-node-emulated` gives
its GPU `x-peer-mmio` as an optional property, which `rig_device_plug` sets
only when the running QEMU has it. Only the QEMU from the `qemu-refenv` deb
has it, and in the host container `/usr/local/bin/qemu-system-x86_64` links to
that QEMU, so it is the `qemu-system-x86_64` on PATH. With any other QEMU the
rig runs, and the GPU's doorbell store does not reach the controller.

Once the guest is up, cijoe's `core.facts_gather` records its NVMe
controllers, GPUs and NICs as facts under the guest's target name. The
consumer's steps read them as `{{ target.nvme }}`, `{{ target.gpu }}` and
`{{ target.nic }}`, and a later run with `--facts <output>/facts.toml`. A
consumer finds a device by what the rig fixes, an NVMe controller's serial
or a function's BDF, and pairs it with the device's labels from the rig. Its
device list then does not depend on how the guest numbers its devices.

`storage-node-passthru` needs the drive's BDF, from `PASSTHRU=<bdf>` or from
a config of the machine's, which may also give the serial to check. The host
container needs `--privileged --ulimit memlock=-1`. CI has no drive to pass
through, so `make qualify-passthru PASSTHRU=<bdf>` qualifies the rig on a
machine that has one.

`compute-node-passthru` boots the NVIDIA guest, which no release carries,
because NVIDIA's licenses do not allow publishing the driver's libraries and
CUDA in an image. `make derive-nvidia`, after `make derive`, installs
NVIDIA's open driver and CUDA, as `lock.toml` pins them, into a copy of the
guest on the machine that boots it. `make derive-nvidia` needs no GPU.
`make qualify-nvidia MACHINE=<config>` boots the NVIDIA guest with the
machine's GPU and one of its NVMe controllers, whose host BDFs the config
gives. The two must be in different IOMMU groups on the host, as the guest's
vIOMMU gives each device an address space of its own. The host container
needs `--privileged --ulimit memlock=-1`. CI has no GPU to pass through, so
`qualify-nvidia` does not run in CI, and `derive-nvidia`, whose guest only
`qualify-nvidia` boots, does not either.

`uefi-secureboot-tpm` stands in for no machine. It is layered on another rig,
as in `RIG="storage-node-passthru uefi-secureboot-tpm"`. The Windows image is
the machine's own. Windows is not ours to publish, so no release carries one,
and CI, which has none, does not qualify the rig.

`make qualify-cluster RIG=...` takes rig names or paths to rig files. Each is
one more config, and later ones win, so a file of your own can change one
detail of a rig without copying it.

## Qualifying

Each target writes a cijoe report of its own. `make qualify-pcie` runs
`qualify-pcie-iommu` and `qualify-pcie-noiommu`, and `make qualify-compute`
runs `qualify-compute-pt` and `qualify-compute-dma`, with a report each. All
but `qualify-passthru` and `qualify-nvidia` run in CI.

| Target | Checks |
| ------ | ------ |
| `make qualify-cluster` | our kernel, GEMM, NVMe to dma-buf and VRAM over io_uring, RDMA into and out of VRAM |
| `make qualify-compute` | the GPU comes up, the NVMe controller at its BDF, NVMe to dma-buf and VRAM, GEMM, HIP registers the controller's doorbell page, a GPU store to a doorbell reaches the controller, with the GPU's DMA untranslated and translated |
| `make qualify-pcie` | the storage rig's controllers over PCIe, with the guest's vIOMMU and without |
| `make qualify-tcp` | one controller through the kernel's NVMe/TCP target and back, and what xNVMe's tcp-spdk tests need of the guest |
| `make qualify-rdma` | the guest's NVMe/RDMA initiator discovers the RDMA rig's target |
| `make qualify-rdma-pair` | the two guests reach each other over IP, and move data between them over RDMA with SEND and RECV and with RDMA WRITE |
| `make qualify-passthru` | the machine's own drive, passed through |
| `make qualify-nvidia` | the machine's GPU with the DKMS build of NVIDIA's open driver, one of its NVMe controllers, CUDA exports device memory as a dma-buf and registers the controller's doorbell page |

## Running CI locally

`make host ci WORKDIR=<dir>` builds the host container, then derives and
qualifies the guest inside it. `.github/workflows/ci.yml` runs `pipx run
reuse lint`, `make test` and then the same two targets on every push to main
and on every pull request, so a CI failure reproduces locally with those
commands. `make host` needs cijoe installed (`pipx install ./cijoe
--include-deps`), and `<dir>` needs some 45G free. `make logs WORKDIR=<dir>`
prints the ends of the guests' consoles and the servers' logs afterwards.
`make derive` stages a published guest made from the same inputs instead of
deriving it again. `make derive REUSE=0`, run inside the host container,
derives regardless; `make ci` does not pass `REUSE` to `make derive`.

## Pinning a release

A consumer pins the host and the guest by the same version tag:
`ghcr.io/refenv/systems-devenv/host:vX.Y.Z` for the host, and
`oras://ghcr.io/refenv/systems-devenv/guest-ubuntu-2610:vX.Y.Z` for the
guest, which cijoe stages once. The release names the guest's layer digest
too, for pinning the bytes themselves.

## Licensing

BSD-3-Clause (`LICENSE`), except where a file says otherwise:
`guest/tests/rdma_p2p.hip` is GPL-2.0-or-later, following rocm-ernic's tests.
The patches in `guest-nvidia/patches` are NVIDIA's changes to its open kernel
modules and are MIT.
