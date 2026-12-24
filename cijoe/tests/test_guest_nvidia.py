import tomllib
from pathlib import Path

import guest_nvidia
import guest_reuse

ROOT = Path(__file__).resolve().parents[2]
LOCK = tomllib.loads((ROOT / "lock.toml").read_text())


# NVIDIA's licenses do not allow publishing the driver's libraries and CUDA in
# an image, so nothing of the NVIDIA guest is an input of the guest a release
# publishes
def test_the_published_guest_is_not_made_from_the_nvidia_stack():
    assert "nvidia" not in str(guest_reuse.guest_lock(LOCK)).lower()
    assert not [i for i in guest_reuse.INPUTS if "nvidia" in i]


def test_packages_are_the_locks_versions():
    lock = {"driver": "1.2.3", "cuda": "13-5", "cuda_version": "13.5.1-1"}

    assert guest_nvidia.packages(lock) == [
        "nvidia-driver-pinning-1.2.3",
        "nvidia-headless-open",
        "cuda-toolkit-13-5=13.5.1-1",
    ]


def test_the_locks_cuda_version_is_of_its_cuda():
    lock = LOCK["lock"]["nvidia"]

    assert lock["cuda_version"].startswith(lock["cuda"].replace("-", ".") + ".")


# A patch is for one driver version; a bump leaves it behind, to be dropped or
# moved to the new version once checked against it
def test_patches_are_for_the_locks_driver():
    driver = LOCK["lock"]["nvidia"]["driver"]

    assert [d.name for d in guest_nvidia.PATCHES.glob("*")] in ([], [driver])


def test_patches_apply_in_the_order_of_their_names():
    lock = LOCK["lock"]["nvidia"]

    assert [p.name for p in guest_nvidia.patches(lock)] == sorted(
        p.name for p in (guest_nvidia.PATCHES / lock["driver"]).glob("*.patch")
    )
    assert not guest_nvidia.patches({"driver": "0.0.0"})


# The tasks run only where a GPU is, so a name they take from
# configs/nvidia.toml is checked here
def test_the_tasks_name_what_the_nvidia_config_has():
    config = tomllib.loads((ROOT / "cijoe" / "configs" / "nvidia.toml").read_text())
    image = "systems-devenv-guest-nvidia-x86_64"
    derive = (ROOT / "cijoe" / "tasks" / "derive-nvidia.yaml").read_text()
    qualify = (ROOT / "cijoe" / "tasks" / "qualify-nvidia.yaml").read_text()

    assert "path" in config["qemu"]["guests"]["nvidia"]
    assert "path" in config["system-imaging"]["images"][image]["disk"]
    assert "disk_size" in config["derive_nvidia"]
    assert f'images["{image}"].disk.path' in derive
    assert "config.derive_nvidia.disk_size" in derive
    assert f"system_image_name: {image}" in qualify
    assert "guest_name: nvidia" in qualify
