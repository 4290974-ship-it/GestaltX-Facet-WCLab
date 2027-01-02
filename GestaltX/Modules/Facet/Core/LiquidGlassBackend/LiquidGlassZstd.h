// SPDX-License-Identifier: BSD-3-Clause
// Minimal zstd decoder declarations used by the TikTok config adapter.
// The single-file decoder is zstddeclib.c (BSD-3-Clause, Facebook, Inc.).

#import <stddef.h>

size_t ZSTD_decompress(void *dst, size_t dstCapacity, const void *src, size_t compressedSize);
unsigned long long ZSTD_getFrameContentSize(const void *src, size_t srcSize);
unsigned ZSTD_isError(size_t code);
