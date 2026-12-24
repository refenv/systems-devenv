// SPDX-License-Identifier: BSD-3-Clause
//
// Exports 2 MiB of device memory as a dma-buf with
// cuMemGetHandleForAddressRange, as xNVMe's upcie-cuda backend does to have
// an NVMe controller DMA into the GPU's memory. The test passes when the GPU
// reports dma-buf support and the exported dma-buf is the size of the
// allocation.
//
//   nvcc -o dmabuf_export dmabuf_export.cu -lcuda
//   ./dmabuf_export
#include <cuda.h>
#include <stdio.h>
#include <unistd.h>

#define SIZE (2u << 20)

static int fail(const char *what, CUresult res)
{
	const char *msg = NULL;

	cuGetErrorString(res, &msg);
	fprintf(stderr, "dmabuf_export: %s: %s\n", what, msg ? msg : "unknown error");
	return 1;
}

int main(void)
{
	CUdeviceptr dptr;
	CUcontext ctx;
	CUresult res;
	CUdevice dev;
	off_t size;
	int fd = -1;
	int dmabuf;

	res = cuInit(0);
	if (res != CUDA_SUCCESS)
		return fail("cuInit", res);
	res = cuDeviceGet(&dev, 0);
	if (res != CUDA_SUCCESS)
		return fail("cuDeviceGet", res);
	res = cuDeviceGetAttribute(&dmabuf, CU_DEVICE_ATTRIBUTE_DMA_BUF_SUPPORTED, dev);
	if (res != CUDA_SUCCESS)
		return fail("cuDeviceGetAttribute", res);
	if (!dmabuf) {
		fprintf(stderr, "dmabuf_export: the GPU does not support dma-buf\n");
		return 1;
	}
	res = cuDevicePrimaryCtxRetain(&ctx, dev);
	if (res != CUDA_SUCCESS)
		return fail("cuDevicePrimaryCtxRetain", res);
	res = cuCtxSetCurrent(ctx);
	if (res != CUDA_SUCCESS)
		return fail("cuCtxSetCurrent", res);
	res = cuMemAlloc(&dptr, SIZE);
	if (res != CUDA_SUCCESS)
		return fail("cuMemAlloc", res);
	res = cuMemGetHandleForAddressRange(&fd, dptr, SIZE, CU_MEM_RANGE_HANDLE_TYPE_DMA_BUF_FD, 0);
	if (res != CUDA_SUCCESS)
		return fail("cuMemGetHandleForAddressRange", res);

	size = lseek(fd, 0, SEEK_END);
	if (size != SIZE) {
		fprintf(stderr, "dmabuf_export: the dma-buf is %lld bytes, not %u\n", (long long)size, SIZE);
		return 1;
	}

	printf("dmabuf_export: %u bytes of device memory as dma-buf fd %d: PASS\n", SIZE, fd);
	close(fd);
	cuMemFree(dptr);
	cuDevicePrimaryCtxRelease(dev);
	return 0;
}
