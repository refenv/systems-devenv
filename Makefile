# Assemble and qualify a release from lock.toml. Every step is a cijoe
# task taking lock.toml as config; derive and qualify run inside the host
# container, which has QEMU, cijoe and the servers. 'make host ci' is the whole
# of what CI runs, so a failure there reproduces with the same line.

DOCKER ?= docker
HOST_IMAGE ?= systems-devenv-host:local
CIJOE_OUTPUT ?= cijoe-output
# Images, guests and server sockets: some 45G, on a disk that has it
WORKDIR ?= $(CURDIR)/.work
# The container writes as root; reading what it left may need sudo
SUDO ?=
CIJOE_CONFIGS = --config ../lock.toml --config configs/images.toml --config configs/host-tools.toml
# The rig qualify-cluster boots: rig names, from rigs/, or paths to rig files,
# each one more config, later ones taking precedence, so a file can change one
# detail
RIG ?= cluster-node-emulated
RIG_CONFIGS = $(foreach r,$(RIG),--config $(if $(findstring /,$(r)),$(abspath $(r)),../rigs/$(r).toml))

.PHONY: host ci logs derive qualify-cluster qualify-pcie qualify-pcie-iommu qualify-pcie-noiommu qualify-tcp qualify-rdma qualify-rdma-pair qualify-compute qualify-compute-pt qualify-compute-dma qualify-passthru derive-nvidia qualify-nvidia test clean

host:
	cd cijoe && DOCKER="$(DOCKER)" HOST_IMAGE="$(HOST_IMAGE)" cijoe tasks/host.yaml --monitor \
		--config ../lock.toml --output $(CIJOE_OUTPUT)-host

ci:
	mkdir -p $(WORKDIR)
	$(DOCKER) run --rm --privileged -v $(WORKDIR):$(WORKDIR) -v $(CURDIR):/src -w /src \
		-e HOME=$(WORKDIR)/home $(HOST_IMAGE) bash -euxo pipefail -c '\
			mkdir -p "$$HOME/run"; \
			export PATH=$$HOME/.local/bin:$$PATH; \
			pipx install ./cijoe --include-deps --force >/dev/null; \
			make derive qualify-cluster qualify-pcie qualify-tcp qualify-rdma qualify-rdma-pair qualify-compute RIG="$(RIG)"'

# The ends of the guests' serial consoles and the servers' logs, after a ci run
logs:
	@for f in $(WORKDIR)/home/guests/systems-devenv-*/serial.output \
		$(WORKDIR)/home/run/*.log; do \
		echo "::group::$$f (tail)"; \
		$(SUDO) tail -c 20000 "$$f" 2>/dev/null || echo "missing"; \
		echo "::endgroup::"; \
	done

# A guest made from the same inputs is staged rather than derived again, unless
# REUSE=0, which leaves the guest without an inputs hash to be tagged with;
# DERIVE_REUSED and DERIVE_INPUTS are configs/images.toml's derive.reused_path
# and derive.inputs_path
REUSE ?= 1
DERIVE_REUSED = $(HOME)/system_imaging/disk/systems-devenv-guest-x86_64.reused
DERIVE_INPUTS = $(HOME)/system_imaging/disk/systems-devenv-guest-x86_64.inputs
derive:
ifeq ($(REUSE),1)
	cd cijoe && cijoe tasks/guest-reuse.yaml --monitor $(CIJOE_CONFIGS) --output $(CIJOE_OUTPUT)-guest-reuse
	test -s $(DERIVE_REUSED) || (cd cijoe && cijoe tasks/derive.yaml --monitor $(CIJOE_CONFIGS) --output $(CIJOE_OUTPUT)-derive)
else
	rm -f $(DERIVE_REUSED) $(DERIVE_INPUTS)
	cd cijoe && cijoe tasks/derive.yaml --monitor $(CIJOE_CONFIGS) --output $(CIJOE_OUTPUT)-derive
endif

# The unit tests of the cijoe scripts; they need cijoe and pytest, not the host
PYTEST ?= pytest
test:
	cd cijoe && $(PYTEST) -q tests --config configs/images.toml --output $(CIJOE_OUTPUT)-test

qualify-cluster:
	cd cijoe && cijoe tasks/qualify-cluster.yaml --monitor $(CIJOE_CONFIGS) $(RIG_CONFIGS) --output $(CIJOE_OUTPUT)-qualify-cluster

# The storage-node-emulated rig boots with its controllers where consumers expect,
# with the guest's vIOMMU and without, as xNVMe's matrix tests them
qualify-pcie: qualify-pcie-iommu qualify-pcie-noiommu

qualify-pcie-iommu:
	cd cijoe && cijoe tasks/qualify-pcie.yaml --monitor $(CIJOE_CONFIGS) --config ../rigs/storage-node-emulated.toml --output $(CIJOE_OUTPUT)-qualify-pcie-iommu

qualify-pcie-noiommu:
	cd cijoe && cijoe tasks/qualify-pcie.yaml --monitor $(CIJOE_CONFIGS) --config configs/no-iommu.toml --config ../rigs/storage-node-emulated.toml --output $(CIJOE_OUTPUT)-qualify-pcie-noiommu

# The storage-node-emulated rig's nvme3, exported over NVMe/TCP and read back
qualify-tcp:
	cd cijoe && cijoe tasks/qualify-tcp.yaml --monitor $(CIJOE_CONFIGS) --config ../rigs/storage-node-emulated.toml --output $(CIJOE_OUTPUT)-qualify-tcp

# The rdma-node-emulated rig's NVMe/RDMA target answers the guest's initiator
qualify-rdma:
	cd cijoe && cijoe tasks/qualify-rdma.yaml --monitor $(CIJOE_CONFIGS) --config ../rigs/rdma-node-emulated.toml --output $(CIJOE_OUTPUT)-qualify-rdma

# The rdma-pair-emulated rig's two guests move data between them over RDMA
qualify-rdma-pair:
	cd cijoe && cijoe tasks/qualify-rdma-pair.yaml --monitor $(CIJOE_CONFIGS) --config ../rigs/rdma-pair-emulated.toml --output $(CIJOE_OUTPUT)-qualify-rdma-pair

# The compute-node-emulated rig's GPU comes up and does I/O with its NVMe drive,
# with the GPU's DMA untranslated, as the guest's iommu=pt has it, and translated
qualify-compute: qualify-compute-pt qualify-compute-dma

qualify-compute-pt:
	cd cijoe && cijoe tasks/qualify-compute.yaml --monitor $(CIJOE_CONFIGS) --config ../rigs/compute-node-emulated.toml --output $(CIJOE_OUTPUT)-qualify-compute-pt

qualify-compute-dma:
	cd cijoe && cijoe tasks/qualify-compute.yaml --monitor $(CIJOE_CONFIGS) --config configs/gpu-dma.toml --config ../rigs/compute-node-emulated.toml --output $(CIJOE_OUTPUT)-qualify-compute-dma

# The storage-node-passthru rig drives the machine's own NVMe: PASSTHRU is its
# host BDF, or MACHINE the machine's config, giving the BDF and more. Run where
# the host container has /dev/vfio and unlimited memlock: '--privileged --ulimit memlock=-1'.
define PASSTHRU_CONFIG
[rig.devices.nvme0]
host = "$(PASSTHRU)"
endef
qualify-passthru:
	$(if $(MACHINE)$(PASSTHRU),,$(error PASSTHRU must give the drive's BDF, or MACHINE the machine's config))
	$(if $(PASSTHRU),$(file >cijoe/$(CIJOE_OUTPUT)-passthru.toml,$(PASSTHRU_CONFIG)))
	cd cijoe && cijoe tasks/qualify-passthru.yaml --monitor $(CIJOE_CONFIGS) --config ../rigs/storage-node-passthru.toml $(if $(PASSTHRU),--config $(CIJOE_OUTPUT)-passthru.toml) $(if $(MACHINE),--config $(abspath $(MACHINE))) --output $(CIJOE_OUTPUT)-qualify-passthru

# The NVIDIA guest: derive-nvidia installs NVIDIA's open driver and CUDA into
# a copy of the derived guest, on the machine that boots it, as NVIDIA's
# licenses do not allow publishing them in an image; qualify-nvidia boots it
# with the machine's GPU and an NVMe controller, whose host BDFs MACHINE's
# config gives, see rigs/compute-node-passthru.toml. derive-nvidia follows
# 'make derive', and qualify-nvidia follows derive-nvidia; qualify-nvidia runs
# where the host container has /dev/vfio and unlimited memlock.
NVIDIA_CONFIGS = $(CIJOE_CONFIGS) --config configs/nvidia.toml
derive-nvidia:
	cd cijoe && cijoe tasks/derive-nvidia.yaml --monitor $(NVIDIA_CONFIGS) --output $(CIJOE_OUTPUT)-derive-nvidia

qualify-nvidia:
	$(if $(MACHINE),,$(error MACHINE must give the machine's config, with the GPU's and the controller's BDFs))
	cd cijoe && cijoe tasks/qualify-nvidia.yaml --monitor $(NVIDIA_CONFIGS) --config ../rigs/compute-node-passthru.toml --config $(abspath $(MACHINE)) --output $(CIJOE_OUTPUT)-qualify-nvidia

clean:
	rm -rf host/debs cijoe/$(CIJOE_OUTPUT)-* .work
