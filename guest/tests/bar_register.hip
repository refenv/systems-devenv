// SPDX-License-Identifier: BSD-3-Clause
//
// Registers the doorbell page of an NVMe controller, the second page of its
// BAR 0 mmapped from sysfs, with hipHostRegisterIoMemory, as a HIP kernel that
// submits NVMe commands does to write the controller's doorbells. Mainline
// KFD returns -EFAULT for a userptr on the BAR's VM_IO VMA; the guest's amdgpu
// allocates it as a doorbell BO. The test passes when HIP registers the page
// and gives it a device address. It does not write the doorbells.
//
//   hipcc --offload-arch=gfx1250 -o bar_register bar_register.hip
//   ./bar_register 0000:03:00.0
#include <hip/hip_runtime.h>
#include <fcntl.h>
#include <stdio.h>
#include <sys/mman.h>
#include <unistd.h>

#define PAGE 0x1000

static int fail(const char *what, hipError_t err)
{
	fprintf(stderr, "bar_register: %s: %s\n", what, hipGetErrorString(err));
	return 1;
}

int main(int argc, char **argv)
{
	char path[128];
	void *dev = NULL;
	hipError_t err;
	char *bar;
	int fd;

	if (argc != 2) {
		fprintf(stderr, "usage: bar_register <pci-bdf>\n");
		return 2;
	}
	snprintf(path, sizeof(path), "/sys/bus/pci/devices/%s/resource0", argv[1]);
	fd = open(path, O_RDWR | O_SYNC);
	if (fd < 0) {
		perror(path);
		return 1;
	}
	bar = (char *)mmap(NULL, 2 * PAGE, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
	if (bar == MAP_FAILED) {
		perror("mmap");
		return 1;
	}

	err = hipHostRegister(bar + PAGE, PAGE, hipHostRegisterMapped | hipHostRegisterIoMemory);
	if (err != hipSuccess)
		return fail("hipHostRegister", err);
	err = hipHostGetDevicePointer(&dev, bar + PAGE, 0);
	if (err != hipSuccess)
		return fail("hipHostGetDevicePointer", err);
	if (!dev) {
		fprintf(stderr, "bar_register: hipHostGetDevicePointer gave NULL\n");
		return 1;
	}
	err = hipHostUnregister(bar + PAGE);
	if (err != hipSuccess)
		return fail("hipHostUnregister", err);

	printf("bar_register: doorbell page of %s at device address %p: PASS\n", argv[1], dev);
	munmap(bar, 2 * PAGE);
	close(fd);
	return 0;
}
