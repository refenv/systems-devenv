// SPDX-License-Identifier: BSD-3-Clause
//
// Registers the doorbell page of an NVMe controller, the second page of its
// BAR 0 mmapped from sysfs, with cudaHostRegisterIoMemory, as a CUDA kernel
// that submits NVMe commands does to write the controller's doorbells. The
// test passes when CUDA registers the page and gives it a device address. It
// does not write the doorbells.
//
//   nvcc -o bar_register bar_register.cu
//   ./bar_register 0000:03:00.0
#include <cuda_runtime.h>
#include <fcntl.h>
#include <stdio.h>
#include <sys/mman.h>
#include <unistd.h>

#define PAGE 0x1000

static int fail(const char *what, cudaError_t err)
{
	fprintf(stderr, "bar_register: %s: %s\n", what, cudaGetErrorString(err));
	return 1;
}

int main(int argc, char **argv)
{
	char path[128];
	void *dev = NULL;
	cudaError_t err;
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

	err = cudaHostRegister(bar + PAGE, PAGE, cudaHostRegisterMapped | cudaHostRegisterIoMemory);
	if (err != cudaSuccess)
		return fail("cudaHostRegister", err);
	err = cudaHostGetDevicePointer(&dev, bar + PAGE, 0);
	if (err != cudaSuccess)
		return fail("cudaHostGetDevicePointer", err);
	if (!dev) {
		fprintf(stderr, "bar_register: cudaHostGetDevicePointer gave NULL\n");
		return 1;
	}
	err = cudaHostUnregister(bar + PAGE);
	if (err != cudaSuccess)
		return fail("cudaHostUnregister", err);

	printf("bar_register: doorbell page of %s at device address %p: PASS\n", argv[1], dev);
	munmap(bar, 2 * PAGE);
	close(fd);
	return 0;
}
