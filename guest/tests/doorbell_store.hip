// SPDX-License-Identifier: BSD-3-Clause
//
// A HIP kernel stores 0x2a to the SQ 31 tail doorbell of the NVMe controller,
// through the doorbell page registered as bar_register.hip registers it. The
// guest's driver creates fewer queues, so the controller has no SQ 31; QEMU's
// NVMe model traces the write as one to a nonexistent queue and, when an
// Asynchronous Event Request is outstanding, completes it with the error
// Invalid Doorbell Register; the write changes no queue. The test passes when
// the kernel completes; whether the store reached the controller is in QEMU's
// trace, which qualify-compute reads on the host.
//
//   hipcc --offload-arch=gfx1250 -o doorbell_store doorbell_store.hip
//   ./doorbell_store 0000:03:00.0
#include <hip/hip_runtime.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <sys/mman.h>
#include <unistd.h>

#define PAGE 0x1000
#define QID 31

__global__ void ring(volatile uint32_t *doorbell, uint32_t value)
{
	*doorbell = value;
}

static int fail(const char *what, hipError_t err)
{
	fprintf(stderr, "doorbell_store: %s: %s\n", what, hipGetErrorString(err));
	return 1;
}

int main(int argc, char **argv)
{
	uint32_t *dev = NULL;
	char path[128];
	hipError_t err;
	char *bar;
	int fd;

	if (argc != 2) {
		fprintf(stderr, "usage: doorbell_store <pci-bdf>\n");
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
	err = hipHostGetDevicePointer((void **)&dev, bar + PAGE, 0);
	if (err != hipSuccess)
		return fail("hipHostGetDevicePointer", err);

	// CAP.DSTRD is 0 on QEMU's controller: the SQ y tail doorbell is at
	// 0x1000 + 8 * y in BAR 0.
	ring<<<1, 1>>>(dev + 2 * QID, 0x2a);
	err = hipDeviceSynchronize();
	if (err != hipSuccess)
		return fail("ring", err);
	err = hipHostUnregister(bar + PAGE);
	if (err != hipSuccess)
		return fail("hipHostUnregister", err);

	printf("doorbell_store: stored 0x2a to the SQ %d tail doorbell of %s, BAR 0 offset 0x%x\n",
	       QID, argv[1], PAGE + 8 * QID);
	munmap(bar, 2 * PAGE);
	close(fd);
	return 0;
}
